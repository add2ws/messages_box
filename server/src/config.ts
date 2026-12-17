export interface ServerConfig {
  host: string;
  port: number;
  dbPath: string;
  apiToken: string;
  adminToken: string;
  firebaseCredentials: string;
  fcmTopic: string;
  notificationHideSummary: boolean;
  pendingDir: string;
  sentDir: string;
  failedDir: string;
}

function parsePort(raw: string | undefined, fallback: number): number {
  if (!raw) return fallback;
  const parsed = Number.parseInt(raw, 10);
  if (!Number.isInteger(parsed) || parsed < 1 || parsed > 65535) {
    throw new Error(`Invalid PORT value: ${raw}`);
  }
  return parsed;
}

export function loadConfig(env: Record<string, string | undefined> = process.env): ServerConfig {
  return {
    host: env.HOST?.trim() || '127.0.0.1',
    port: parsePort(env.PORT, 8790),
    dbPath: env.DB_PATH?.trim() || './data/messages.db',
    apiToken: env.API_TOKEN?.trim() || '',
    adminToken: env.ADMIN_TOKEN?.trim() || '',
    firebaseCredentials: env.FIREBASE_CREDENTIALS?.trim() || './serviceAccountKey.json',
    fcmTopic: env.FCM_TOPIC?.trim() || 'broadcast',
    notificationHideSummary: env.NOTIFICATION_HIDE_SUMMARY?.trim().toLowerCase() === 'true',
    pendingDir: env.PENDING_DIR?.trim() || './messages/pending',
    sentDir: env.SENT_DIR?.trim() || './messages/sent',
    failedDir: env.FAILED_DIR?.trim() || './messages/failed',
  };
}

export function warnIfInsecureConfig(config: ServerConfig): void {
  if (!config.apiToken) {
    console.warn('[warn] API_TOKEN is empty; /api/* read endpoints are running in public mode.');
  }
  if (!config.adminToken) {
    console.warn('[warn] ADMIN_TOKEN is empty; POST /api/messages is restricted to loopback only.');
  }
}
