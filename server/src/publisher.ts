import fs from 'node:fs';
import path from 'node:path';
import type { ServerConfig } from './config.ts';
import type { MessageDb, StoredMessage } from './db.ts';
import {
  buildFcmMessage,
  createFirebaseFcmSender,
  PermanentMessageError,
  type FcmPayload,
  type FcmSender,
} from './fcm.ts';
import { extractPlainSummary, extractTitle } from './markdown.ts';

export interface PublishInput {
  id?: string;
  title?: string;
  body: string;
  fallbackName?: string;
  topic?: string;
  token?: string;
  dryRun?: boolean;
  sentAt?: number;
}

export interface PublishResult {
  message: StoredMessage;
  fcmPayload: FcmPayload;
  fcmMessageId?: string;
  dryRun: boolean;
  pushed: boolean;
}

export interface PublishDeps {
  db: MessageDb;
  config: ServerConfig;
  sendFcm?: FcmSender;
}

export type QueueProcessResult =
  | { status: 'empty' }
  | { status: 'dry-run'; fileName: string; result: PublishResult }
  | { status: 'sent'; fileName: string; movedTo: string; result: PublishResult }
  | { status: 'failed'; fileName: string; movedTo: string; error: string };

const LOCK_FILE_NAME = '.queue.lock';
const STALE_LOCK_MS = 10 * 60 * 1000;

export async function publishMessage(input: PublishInput, deps: PublishDeps): Promise<PublishResult> {
  if (!input.body || !input.body.trim()) {
    throw new PermanentMessageError('Message body cannot be empty.');
  }

  const id = input.id?.trim() || crypto.randomUUID();
  const title = input.title?.trim() || extractTitle(input.body, input.fallbackName);
  const summary = extractPlainSummary(input.body, 120);
  const sentAt = input.sentAt ?? Date.now();

  const message: StoredMessage = {
    id,
    title,
    summary,
    body: input.body,
    sentAt,
  };

  const targetToken = input.token?.trim() || undefined;
  const targetTopic = targetToken ? undefined : input.topic?.trim() || deps.config.fcmTopic;

  const fcmPayload = buildFcmMessage(message, {
    topic: targetTopic,
    token: targetToken,
    hideSummary: deps.config.notificationHideSummary,
  });

  if (input.dryRun) {
    return {
      message,
      fcmPayload,
      dryRun: true,
      pushed: false,
    };
  }

  const sendFcm = deps.sendFcm ?? createFirebaseFcmSender(deps.config.firebaseCredentials);

  // Persist first so notification recipients can immediately fetch detail via HTTP API.
  const inserted = deps.db.insertMessage(message);
  try {
    const fcmMessageId = await sendFcm(fcmPayload);
    return {
      message,
      fcmPayload,
      fcmMessageId,
      dryRun: false,
      pushed: true,
    };
  } catch (err) {
    // Roll back newly inserted record so transient failures retried later do not create duplicates.
    if (inserted) {
      deps.db.deleteMessage(message.id);
    }
    throw err;
  }
}

function isProcessAlive(pid: number): boolean {
  if (!Number.isInteger(pid) || pid <= 0) return false;
  try {
    process.kill(pid, 0);
    return true;
  } catch (err) {
    const code = (err as NodeJS.ErrnoException).code;
    return code === 'EPERM';
  }
}

function acquireQueueLock(lockPath: string): () => void {
  const tryCreate = (): number => {
    const fd = fs.openSync(lockPath, 'wx');
    fs.writeFileSync(fd, `${process.pid}\n`, 'utf8');
    return fd;
  };

  let fd: number;
  try {
    fd = tryCreate();
  } catch (err) {
    const code = (err as NodeJS.ErrnoException).code;
    if (code !== 'EEXIST') throw err;

    // Inspect existing lock for stale PID / expired lock
    let shouldBreakStale = false;
    try {
      const stat = fs.statSync(lockPath);
      const rawPid = fs.readFileSync(lockPath, 'utf8').trim();
      const pid = Number.parseInt(rawPid, 10);
      const expired = Date.now() - stat.mtimeMs > STALE_LOCK_MS;
      if (expired && !isProcessAlive(pid)) {
        shouldBreakStale = true;
      }
    } catch {
      // Lock disappeared or unreadable
    }

    if (shouldBreakStale) {
      fs.rmSync(lockPath, { force: true });
      fd = tryCreate();
    } else {
      throw new Error(`Queue lock already held (${lockPath}); skipping concurrent run.`);
    }
  }

  return () => {
    try {
      fs.closeSync(fd);
    } catch {
      // ignore
    }
    fs.rmSync(lockPath, { force: true });
  };
}

function moveFileSafely(srcPath: string, targetDir: string, fileName: string): string {
  fs.mkdirSync(targetDir, { recursive: true });
  let destPath = path.join(targetDir, fileName);
  if (fs.existsSync(destPath)) {
    const stamp = new Date().toISOString().replace(/[:.]/g, '-');
    destPath = path.join(targetDir, `${stamp}_${fileName}`);
  }
  try {
    fs.renameSync(srcPath, destPath);
  } catch (err) {
    const code = (err as NodeJS.ErrnoException).code;
    if (code !== 'EXDEV') throw err;
    fs.copyFileSync(srcPath, destPath);
    fs.unlinkSync(srcPath);
  }
  return destPath;
}

function decodeUtf8Strict(buffer: Buffer): string {
  try {
    return new TextDecoder('utf-8', { fatal: true }).decode(buffer);
  } catch {
    throw new PermanentMessageError('File is not valid UTF-8 text.');
  }
}

export async function processNextQueuedFile(
  options: { dryRun?: boolean; topic?: string; token?: string; title?: string },
  deps: PublishDeps,
): Promise<QueueProcessResult> {
  const { pendingDir, sentDir, failedDir } = deps.config;
  fs.mkdirSync(pendingDir, { recursive: true });
  fs.mkdirSync(sentDir, { recursive: true });
  fs.mkdirSync(failedDir, { recursive: true });

  const lockPath = path.join(pendingDir, LOCK_FILE_NAME);
  const releaseLock = acquireQueueLock(lockPath);

  try {
    const entries = fs
      .readdirSync(pendingDir, { withFileTypes: true })
      .filter(
        (entry) =>
          entry.isFile() &&
          !entry.name.startsWith('.') &&
          entry.name.toLowerCase().endsWith('.md'),
      )
      .map((entry) => entry.name)
      .sort((a, b) => a.localeCompare(b, undefined, { numeric: true, sensitivity: 'base' }));

    if (entries.length === 0) {
      return { status: 'empty' };
    }

    const fileName = entries[0]!;
    const srcPath = path.join(pendingDir, fileName);

    let body: string;
    try {
      const rawBuffer = fs.readFileSync(srcPath);
      body = decodeUtf8Strict(rawBuffer);
      const result = await publishMessage(
        {
          title: options.title,
          body,
          fallbackName: fileName,
          topic: options.topic,
          token: options.token,
          dryRun: options.dryRun,
        },
        deps,
      );

      if (options.dryRun) {
        return { status: 'dry-run', fileName, result };
      }

      const movedTo = moveFileSafely(srcPath, sentDir, fileName);
      return { status: 'sent', fileName, movedTo, result };
    } catch (err) {
      if (err instanceof PermanentMessageError && !options.dryRun) {
        const movedTo = moveFileSafely(srcPath, failedDir, fileName);
        return {
          status: 'failed',
          fileName,
          movedTo,
          error: err.message,
        };
      }
      throw err;
    }
  } finally {
    releaseLock();
  }
}
