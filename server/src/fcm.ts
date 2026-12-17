import fs from 'node:fs';
import { cert, getApps, initializeApp, type App } from 'firebase-admin/app';
import { getMessaging, type Message } from 'firebase-admin/messaging';
import type { MessageMetadata } from './db.ts';

export interface FcmPayload {
  topic?: string;
  token?: string;
  notification: {
    title: string;
    body: string;
  };
  data: {
    messageId: string;
    title: string;
    summary: string;
    sentAt: string;
  };
  android: {
    priority: 'high';
    notification: {
      channelId: string;
    };
  };
}

export interface BuildFcmOptions {
  topic?: string;
  token?: string;
  hideSummary?: boolean;
}

export type FcmSender = (payload: FcmPayload) => Promise<string>;

/**
 * Error indicating malformed/empty message content that should not be retried indefinitely.
 */
export class PermanentMessageError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'PermanentMessageError';
  }
}

export function buildFcmMessage(msg: MessageMetadata, options: BuildFcmOptions): FcmPayload {
  const token = options.token?.trim();
  const topic = options.topic?.trim();

  if (!token && !topic) {
    throw new PermanentMessageError('Either topic or token must be specified for FCM message.');
  }

  const summaryText = options.hideSummary ? '' : msg.summary;
  const notificationBody = options.hideSummary
    ? '你有一条新消息'
    : msg.summary || '点击查看详情';

  const payload: FcmPayload = {
    notification: {
      title: msg.title,
      body: notificationBody,
    },
    data: {
      messageId: msg.id,
      title: msg.title,
      summary: summaryText,
      sentAt: String(msg.sentAt),
    },
    android: {
      priority: 'high',
      notification: {
        channelId: 'messages_channel',
      },
    },
  };

  if (token) {
    payload.token = token;
  } else if (topic) {
    payload.topic = topic;
  }

  return payload;
}

function getOrInitFirebaseApp(credentialsPath: string): App {
  if (!fs.existsSync(credentialsPath)) {
    throw new Error(`Firebase service account credentials not found at: ${credentialsPath}`);
  }
  const existing = getApps().find((app) => app.name === 'messages-box');
  if (existing) {
    return existing;
  }
  const raw = fs.readFileSync(credentialsPath, 'utf8');
  const serviceAccount = JSON.parse(raw);
  return initializeApp(
    {
      credential: cert(serviceAccount),
    },
    'messages-box',
  );
}

export function createFirebaseFcmSender(credentialsPath: string): FcmSender {
  return async (payload: FcmPayload): Promise<string> => {
    const app = getOrInitFirebaseApp(credentialsPath);
    const messaging = getMessaging(app);
    return messaging.send(payload as unknown as Message);
  };
}
