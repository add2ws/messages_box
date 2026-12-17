import fs from 'node:fs';
import path from 'node:path';
import { Database } from 'bun:sqlite';

export interface MessageMetadata {
  id: string;
  title: string;
  summary: string;
  sentAt: number;
}

export interface StoredMessage extends MessageMetadata {
  body: string;
}

export interface ListMessagesOptions {
  since?: number;
  before?: number;
  limit?: number;
}

interface MessageRow {
  id: string;
  title: string;
  summary: string;
  body?: string;
  sent_at: number;
}

export class MessageDb {
  private readonly db: Database;

  constructor(dbPath: string) {
    if (dbPath !== ':memory:') {
      fs.mkdirSync(path.dirname(dbPath), { recursive: true });
    }
    this.db = new Database(dbPath);
    this.db.exec('PRAGMA journal_mode=WAL;');
    this.db.exec('PRAGMA busy_timeout=5000;');
    this.db.exec(`
      CREATE TABLE IF NOT EXISTS messages (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        summary TEXT NOT NULL,
        body TEXT NOT NULL,
        sent_at INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idx_messages_sent_at ON messages(sent_at DESC);
    `);
  }

  insertMessage(msg: StoredMessage): boolean {
    const stmt = this.db.query(
      `INSERT OR IGNORE INTO messages (id, title, summary, body, sent_at)
       VALUES (?, ?, ?, ?, ?)`,
    );
    const result = stmt.run(msg.id, msg.title, msg.summary, msg.body, msg.sentAt);
    return result.changes > 0;
  }

  listMessages(options: ListMessagesOptions = {}): MessageMetadata[] {
    const conditions: string[] = [];
    const params: Array<number> = [];

    if (typeof options.since === 'number' && Number.isFinite(options.since)) {
      conditions.push('sent_at > ?');
      params.push(Math.trunc(options.since));
    }
    if (typeof options.before === 'number' && Number.isFinite(options.before)) {
      conditions.push('sent_at < ?');
      params.push(Math.trunc(options.before));
    }

    const rawLimit = options.limit ?? 50;
    const limit = Math.max(1, Math.min(100, Math.trunc(Number.isFinite(rawLimit) ? rawLimit : 50)));
    const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';

    const sql = `
      SELECT id, title, summary, sent_at
      FROM messages
      ${whereClause}
      ORDER BY sent_at DESC, id DESC
      LIMIT ?
    `;

    const rows = this.db.query<MessageRow, Array<number>>(sql).all(...params, limit);
    return rows.map((row) => ({
      id: row.id,
      title: row.title,
      summary: row.summary,
      sentAt: row.sent_at,
    }));
  }

  getMessageById(id: string): StoredMessage | null {
    const row = this.db
      .query<MessageRow, [string]>(
        `SELECT id, title, summary, body, sent_at
         FROM messages
         WHERE id = ?`,
      )
      .get(id);

    if (!row) return null;
    return {
      id: row.id,
      title: row.title,
      summary: row.summary,
      body: row.body ?? '',
      sentAt: row.sent_at,
    };
  }

  deleteMessage(id: string): boolean {
    const result = this.db.query(`DELETE FROM messages WHERE id = ?`).run(id);
    return result.changes > 0;
  }

  close(): void {
    this.db.close();
  }
}
