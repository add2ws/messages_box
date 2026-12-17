import { afterEach, describe, expect, test } from 'bun:test';
import { MessageDb } from '../src/db.ts';

describe('MessageDb', () => {
  const dbs: MessageDb[] = [];

  function openMemDb(): MessageDb {
    const db = new MessageDb(':memory:');
    dbs.push(db);
    return db;
  }

  afterEach(() => {
    while (dbs.length > 0) {
      dbs.pop()?.close();
    }
  });

  test('inserts, deduplicates by id, lists ordered metadata, and reads detail', () => {
    const db = openMemDb();
    expect(
      db.insertMessage({
        id: 'm1',
        title: 'First',
        summary: 'Summary 1',
        body: '# First\n\nBody 1',
        sentAt: 1000,
      }),
    ).toBe(true);

    // Duplicate ID ignored
    expect(
      db.insertMessage({
        id: 'm1',
        title: 'Duplicate',
        summary: 'Dup',
        body: 'Dup body',
        sentAt: 9999,
      }),
    ).toBe(false);

    db.insertMessage({
      id: 'm2',
      title: 'Second',
      summary: 'Summary 2',
      body: '# Second\n\nBody 2',
      sentAt: 2000,
    });
    db.insertMessage({
      id: 'm3',
      title: 'Third',
      summary: 'Summary 3',
      body: '# Third\n\nBody 3',
      sentAt: 3000,
    });

    const all = db.listMessages();
    expect(all.map((m) => m.id)).toEqual(['m3', 'm2', 'm1']);
    expect((all[0] as unknown as Record<string, unknown>).body).toBeUndefined();

    const since = db.listMessages({ since: 1000 });
    expect(since.map((m) => m.id)).toEqual(['m3', 'm2']);

    const paged = db.listMessages({ before: 3000, limit: 1 });
    expect(paged.map((m) => m.id)).toEqual(['m2']);

    const detail = db.getMessageById('m1');
    expect(detail?.body).toBe('# First\n\nBody 1');
    expect(db.getMessageById('missing')).toBeNull();
  });
});
