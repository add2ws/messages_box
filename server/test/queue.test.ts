import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, describe, expect, test } from 'bun:test';
import { loadConfig, type ServerConfig } from '../src/config.ts';
import { MessageDb } from '../src/db.ts';
import type { FcmPayload } from '../src/fcm.ts';
import { processNextQueuedFile } from '../src/publisher.ts';

describe('queue publisher', () => {
  const tempRoots: string[] = [];
  const dbs: MessageDb[] = [];

  function makeEnv() {
    const root = fs.mkdtempSync(path.join(os.tmpdir(), 'msgbox-queue-'));
    tempRoots.push(root);
    const config: ServerConfig = loadConfig({
      DB_PATH: path.join(root, 'data', 'messages.db'),
      PENDING_DIR: path.join(root, 'messages', 'pending'),
      SENT_DIR: path.join(root, 'messages', 'sent'),
      FAILED_DIR: path.join(root, 'messages', 'failed'),
      FCM_TOPIC: 'broadcast',
      NOTIFICATION_HIDE_SUMMARY: 'false',
    });
    fs.mkdirSync(config.pendingDir, { recursive: true });
    fs.mkdirSync(config.sentDir, { recursive: true });
    fs.mkdirSync(config.failedDir, { recursive: true });
    const db = new MessageDb(config.dbPath);
    dbs.push(db);
    return { root, config, db };
  }

  afterEach(() => {
    while (dbs.length > 0) {
      dbs.pop()?.close();
    }
    while (tempRoots.length > 0) {
      const dir = tempRoots.pop();
      if (dir) fs.rmSync(dir, { recursive: true, force: true });
    }
  });

  test('returns empty status when queue has no markdown files', async () => {
    const { config, db } = makeEnv();
    const res = await processNextQueuedFile({}, { db, config, sendFcm: async () => 'ok' });
    expect(res.status).toBe('empty');
  });

  test('processes natural-sorted first file, sends FCM, stores DB, and avoids overwriting sent file', async () => {
    const { config, db } = makeEnv();
    fs.writeFileSync(path.join(config.pendingDir, '10-later.md'), '# Tenth\n\nLater');
    fs.writeFileSync(path.join(config.pendingDir, '2-first.md'), '# Second\n\nFirst body');
    // Pre-existing file with same name in sent/
    fs.writeFileSync(path.join(config.sentDir, '2-first.md'), 'old sent');

    const sentPayloads: FcmPayload[] = [];
    const res = await processNextQueuedFile(
      {},
      {
        db,
        config,
        sendFcm: async (payload) => {
          sentPayloads.push(payload);
          return 'fcm-1';
        },
      },
    );

    expect(res.status).toBe('sent');
    if (res.status !== 'sent') throw new Error('unexpected');
    expect(res.fileName).toBe('2-first.md');
    expect(path.basename(res.movedTo)).not.toBe('2-first.md');
    expect(path.basename(res.movedTo).endsWith('_2-first.md')).toBe(true);
    expect(fs.existsSync(path.join(config.pendingDir, '2-first.md'))).toBe(false);
    expect(fs.existsSync(path.join(config.pendingDir, '10-later.md'))).toBe(true);
    expect(sentPayloads[0]?.notification.title).toBe('Second');
    expect(db.getMessageById(res.result.message.id)?.body).toContain('First body');
  });

  test('dry-run inspects first file without writing DB or moving file', async () => {
    const { config, db } = makeEnv();
    fs.writeFileSync(path.join(config.pendingDir, 'a.md'), '# Dry\n\nPreview');

    let fcmCalled = false;
    const res = await processNextQueuedFile(
      { dryRun: true },
      {
        db,
        config,
        sendFcm: async () => {
          fcmCalled = true;
          return 'never';
        },
      },
    );

    expect(res.status).toBe('dry-run');
    expect(fcmCalled).toBe(false);
    expect(db.listMessages()).toHaveLength(0);
    expect(fs.existsSync(path.join(config.pendingDir, 'a.md'))).toBe(true);
  });

  test('moves empty or invalid UTF-8 file to failed/ so queue is not blocked', async () => {
    const { config, db } = makeEnv();
    fs.writeFileSync(path.join(config.pendingDir, '01-empty.md'), '   \n\n ');

    const res1 = await processNextQueuedFile({}, { db, config, sendFcm: async () => 'ok' });
    expect(res1.status).toBe('failed');
    expect(fs.existsSync(path.join(config.pendingDir, '01-empty.md'))).toBe(false);
    expect(fs.existsSync(path.join(config.failedDir, '01-empty.md'))).toBe(true);

    // Invalid UTF-8 bytes
    fs.writeFileSync(path.join(config.pendingDir, '02-bad.md'), Buffer.from([0xff, 0xfe, 0xfd]));
    const res2 = await processNextQueuedFile({}, { db, config, sendFcm: async () => 'ok' });
    expect(res2.status).toBe('failed');
    expect(fs.existsSync(path.join(config.failedDir, '02-bad.md'))).toBe(true);
  });

  test('keeps file in pending/ and rolls back DB row when transient FCM error occurs', async () => {
    const { config, db } = makeEnv();
    fs.writeFileSync(path.join(config.pendingDir, 'msg.md'), '# Retry\n\nBody');

    await expect(
      processNextQueuedFile(
        {},
        {
          db,
          config,
          sendFcm: async () => {
            throw new Error('503 Service Unavailable');
          },
        },
      ),
    ).rejects.toThrow('503 Service Unavailable');

    expect(fs.existsSync(path.join(config.pendingDir, 'msg.md'))).toBe(true);
    expect(fs.existsSync(path.join(config.failedDir, 'msg.md'))).toBe(false);
    expect(db.listMessages()).toHaveLength(0);
  });

  test('rejects concurrent execution when active lockfile exists', async () => {
    const { config, db } = makeEnv();
    fs.writeFileSync(path.join(config.pendingDir, '.queue.lock'), `${process.pid}\n`);

    await expect(
      processNextQueuedFile({}, { db, config, sendFcm: async () => 'ok' }),
    ).rejects.toThrow('Queue lock already held');
  });
});
