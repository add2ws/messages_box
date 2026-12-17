import crypto from 'node:crypto';
import { Hono, type Context } from 'hono';
import type { ServerConfig } from './config.ts';
import type { MessageDb } from './db.ts';
import type { FcmSender } from './fcm.ts';
import { publishMessage } from './publisher.ts';

export interface AppDeps {
  db: MessageDb;
  config: ServerConfig;
  sendFcm?: FcmSender;
}

function timingSafeTokenEqual(provided: string, expected: string): boolean {
  const a = Buffer.from(provided, 'utf8');
  const b = Buffer.from(expected, 'utf8');
  if (a.length !== b.length) return false;
  return crypto.timingSafeEqual(a, b);
}

function extractBearerToken(c: Context): string | null {
  const header = c.req.header('authorization');
  if (!header) return null;
  const match = /^Bearer\s+(.+)$/i.exec(header.trim());
  return match?.[1]?.trim() ?? null;
}

function isLoopbackRequest(c: Context): boolean {
  const forwardedFor = c.req.header('x-forwarded-for');
  if (forwardedFor) return false;
  const host = (c.req.header('host') ?? '').split(':')[0]?.toLowerCase() ?? '';
  return host === 'localhost' || host === '127.0.0.1' || host === '::1';
}

function parseOptionalInt(raw: string | undefined): number | undefined {
  if (raw === undefined || raw === '') return undefined;
  const num = Number(raw);
  return Number.isFinite(num) ? Math.trunc(num) : undefined;
}

export function createApp(deps: AppDeps): Hono {
  const app = new Hono();

  app.get('/health', (c) => c.json({ ok: true }));

  // Read endpoint authentication
  app.use('/api/*', async (c, next) => {
    if (c.req.method === 'POST' && c.req.path === '/api/messages') {
      await next();
      return;
    }

    if (deps.config.apiToken) {
      const token = extractBearerToken(c);
      if (!token || !timingSafeTokenEqual(token, deps.config.apiToken)) {
        return c.json({ error: 'Unauthorized' }, 401);
      }
    }

    await next();
  });

  app.get('/api/messages', (c) => {
    const since = parseOptionalInt(c.req.query('since'));
    const before = parseOptionalInt(c.req.query('before'));
    const limit = parseOptionalInt(c.req.query('limit'));
    const items = deps.db.listMessages({ since, before, limit });
    return c.json({ items });
  });

  app.get('/api/messages/:id', (c) => {
    const id = c.req.param('id');
    const message = deps.db.getMessageById(id);
    if (!message) {
      return c.json({ error: 'Message not found' }, 404);
    }
    return c.json(message);
  });

  app.post('/api/messages', async (c) => {
    if (deps.config.adminToken) {
      const token = extractBearerToken(c);
      if (!token) {
        return c.json({ error: 'Unauthorized' }, 401);
      }
      if (!timingSafeTokenEqual(token, deps.config.adminToken)) {
        return c.json({ error: 'Forbidden' }, 403);
      }
    } else if (!isLoopbackRequest(c)) {
      return c.json({ error: 'Forbidden' }, 403);
    }

    let payload: Record<string, unknown>;
    try {
      payload = (await c.req.json()) as Record<string, unknown>;
    } catch {
      return c.json({ error: 'Invalid JSON body' }, 400);
    }

    const body = typeof payload.body === 'string' ? payload.body : '';
    const title = typeof payload.title === 'string' ? payload.title : undefined;
    const token = typeof payload.token === 'string' ? payload.token : undefined;
    const topic = typeof payload.topic === 'string' ? payload.topic : undefined;
    const dryRun = payload.dryRun === true;

    if (!body.trim()) {
      return c.json({ error: 'Field "body" must be a non-empty string' }, 400);
    }

    try {
      const result = await publishMessage(
        { title, body, token, topic, dryRun },
        { db: deps.db, config: deps.config, sendFcm: deps.sendFcm },
      );
      return c.json(result, 201);
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Failed to publish message';
      return c.json({ error: message }, 500);
    }
  });

  return app;
}
