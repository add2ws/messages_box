import { afterEach, describe, expect, test } from 'bun:test';
import { createApp } from '../src/app.ts';
import { loadConfig } from '../src/config.ts';
import { MessageDb } from '../src/db.ts';
import type { FcmPayload } from '../src/fcm.ts';

describe('HTTP API', () => {
  const dbs: MessageDb[] = [];

  function setup(overrides: Record<string, string> = {}) {
    const db = new MessageDb(':memory:');
    dbs.push(db);
    const config = loadConfig({
      API_TOKEN: 'secret-read-token',
      ADMIN_TOKEN: 'secret-admin-token',
      ...overrides,
    });
    const pushedPayloads: FcmPayload[] = [];
    const app = createApp({
      db,
      config,
      sendFcm: async (payload) => {
        pushedPayloads.push(payload);
        return 'fcm-msg-1';
      },
    });
    return { db, app, pushedPayloads };
  }

  afterEach(() => {
    while (dbs.length > 0) {
      dbs.pop()?.close();
    }
  });

  test('GET /health is public and returns ok', async () => {
    const { app } = setup();
    const res = await app.request('/health');
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ ok: true });
  });

  test('GET /api/messages enforces API_TOKEN bearer auth and returns metadata', async () => {
    const { app, db } = setup();
    db.insertMessage({
      id: 'id-1',
      title: 'Hello',
      summary: 'World',
      body: '# Hello\n\nWorld',
      sentAt: 1700000000000,
    });

    const unauth = await app.request('/api/messages');
    expect(unauth.status).toBe(401);

    const badAuth = await app.request('/api/messages', {
      headers: { Authorization: 'Bearer wrong' },
    });
    expect(badAuth.status).toBe(401);

    const okList = await app.request('/api/messages', {
      headers: { Authorization: 'Bearer secret-read-token' },
    });
    expect(okList.status).toBe(200);
    expect(await okList.json()).toEqual({
      items: [
        {
          id: 'id-1',
          title: 'Hello',
          summary: 'World',
          sentAt: 1700000000000,
        },
      ],
    });

    const okDetail = await app.request('/api/messages/id-1', {
      headers: { Authorization: 'Bearer secret-read-token' },
    });
    expect(okDetail.status).toBe(200);
    expect(await okDetail.json()).toEqual({
      id: 'id-1',
      title: 'Hello',
      summary: 'World',
      body: '# Hello\n\nWorld',
      sentAt: 1700000000000,
    });

    const notFound = await app.request('/api/messages/non-existent', {
      headers: { Authorization: 'Bearer secret-read-token' },
    });
    expect(notFound.status).toBe(404);
  });

  test('POST /api/messages requires ADMIN_TOKEN, stores body, and sends lightweight FCM payload', async () => {
    const { app, db, pushedPayloads } = setup();

    const noToken = await app.request('/api/messages', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ body: '# Hi' }),
    });
    expect(noToken.status).toBe(401);

    const readTokenRejected = await app.request('/api/messages', {
      method: 'POST',
      headers: {
        Authorization: 'Bearer secret-read-token',
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ body: '# Hi' }),
    });
    expect(readTokenRejected.status).toBe(403);

    const created = await app.request('/api/messages', {
      method: 'POST',
      headers: {
        Authorization: 'Bearer secret-admin-token',
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ body: '# 新消息\n\n完整正文内容在这里。' }),
    });
    expect(created.status).toBe(201);
    const json = (await created.json()) as {
      message: { id: string; title: string };
      pushed: boolean;
    };
    expect(json.pushed).toBe(true);
    expect(json.message.title).toBe('新消息');

    const stored = db.getMessageById(json.message.id);
    expect(stored?.body).toContain('完整正文内容在这里');
    expect(pushedPayloads).toHaveLength(1);
    expect(pushedPayloads[0]?.topic).toBe('broadcast');
    expect((pushedPayloads[0]?.data as Record<string, unknown>).body).toBeUndefined();
  });
});
