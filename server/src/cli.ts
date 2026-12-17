import fs from 'node:fs';
import { parseArgs } from 'node:util';
import { loadConfig } from './config.ts';
import { MessageDb } from './db.ts';
import { processNextQueuedFile, publishMessage } from './publisher.ts';

function printUsage(): void {
  console.log(`Usage:
  bun run src/cli.ts --queue [--dry-run] [--topic <name>] [--token <fcm_token>]
  bun run src/cli.ts --body-file <path.md> [--title <text>] [--dry-run] [--topic <name>] [--token <fcm_token>]

Options:
  --queue              Process the next .md file from PENDING_DIR and move it to SENT_DIR
  --body-file <path>   Publish a specific Markdown file immediately
  --title <text>       Override title (defaults to first "# Heading" or filename)
  --topic <name>       Override FCM topic (default: FCM_TOPIC env or "broadcast")
  --token <fcm_token>  Send to a single FCM registration token instead of topic
  --dry-run            Validate and print payload without writing DB, moving files, or calling FCM
  -h, --help           Show help`);
}

async function main(): Promise<void> {
  const { values } = parseArgs({
    args: Bun.argv.slice(2),
    options: {
      queue: { type: 'boolean', default: false },
      'body-file': { type: 'string' },
      title: { type: 'string' },
      topic: { type: 'string' },
      token: { type: 'string' },
      'dry-run': { type: 'boolean', default: false },
      help: { type: 'boolean', short: 'h', default: false },
    },
    strict: true,
    allowPositionals: false,
  });

  if (values.help) {
    printUsage();
    return;
  }

  const queueMode = Boolean(values.queue);
  const bodyFile = values['body-file'];

  if (queueMode === Boolean(bodyFile)) {
    console.error('[cli] Specify exactly one of --queue or --body-file <path>.');
    printUsage();
    process.exitCode = 1;
    return;
  }

  const config = loadConfig();
  const dbPath = values['dry-run'] ? ':memory:' : config.dbPath;
  const db = new MessageDb(dbPath);

  try {
    if (queueMode) {
      const outcome = await processNextQueuedFile(
        {
          dryRun: values['dry-run'],
          topic: values.topic,
          token: values.token,
          title: values.title,
        },
        { db, config },
      );

      if (outcome.status === 'empty') {
        console.log('[cli] queue is empty; nothing to send.');
        return;
      }

      if (outcome.status === 'failed') {
        console.error(
          `[cli] permanent error processing ${outcome.fileName}; moved to ${outcome.movedTo}: ${outcome.error}`,
        );
        process.exitCode = 1;
        return;
      }

      if (outcome.status === 'dry-run') {
        console.log(`[cli] dry-run queued file: ${outcome.fileName}`);
        console.log(JSON.stringify(outcome.result, null, 2));
        return;
      }

      console.log(
        `[cli] sent queued file ${outcome.fileName} -> ${outcome.movedTo} (id=${outcome.result.message.id}, fcm=${outcome.result.fcmMessageId})`,
      );
      return;
    }

    if (!bodyFile || !fs.existsSync(bodyFile)) {
      console.error(`[cli] body file not found: ${bodyFile ?? ''}`);
      process.exitCode = 1;
      return;
    }

    const body = fs.readFileSync(bodyFile, 'utf8');
    const result = await publishMessage(
      {
        title: values.title,
        body,
        fallbackName: bodyFile,
        topic: values.topic,
        token: values.token,
        dryRun: values['dry-run'],
      },
      { db, config },
    );

    if (values['dry-run']) {
      console.log('[cli] dry-run result:');
      console.log(JSON.stringify(result, null, 2));
      return;
    }

    console.log(
      `[cli] published ${result.message.id} ("${result.message.title}"), fcm=${result.fcmMessageId}`,
    );
  } finally {
    db.close();
  }
}

main().catch((err) => {
  console.error('[cli] error:', err instanceof Error ? err.message : err);
  process.exit(1);
});
