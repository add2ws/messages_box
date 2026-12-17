import { createApp } from './app.ts';
import { loadConfig, warnIfInsecureConfig } from './config.ts';
import { MessageDb } from './db.ts';

const config = loadConfig();
warnIfInsecureConfig(config);

const db = new MessageDb(config.dbPath);
const app = createApp({ db, config });

const server = Bun.serve({
  hostname: config.host,
  port: config.port,
  fetch: app.fetch,
});

console.log(`[server] listening on http://${server.hostname}:${server.port}`);

function shutdown(signal: string): void {
  console.log(`[server] received ${signal}, shutting down...`);
  server.stop(true);
  db.close();
  process.exit(0);
}

process.on('SIGINT', () => shutdown('SIGINT'));
process.on('SIGTERM', () => shutdown('SIGTERM'));
