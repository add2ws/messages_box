import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite/sqflite.dart' as sqflite;

import '../models/message.dart';

class MessageDao {
  MessageDao({
    this.databaseFactory,
    this.dbPath,
  });

  final DatabaseFactory? databaseFactory;
  final String? dbPath;
  Database? _db;

  Future<Database> _open() async {
    if (_db != null && _db!.isOpen) {
      return _db!;
    }

    final factory = databaseFactory ?? sqflite.databaseFactory;
    final resolvedPath = dbPath ?? p.join(await factory.getDatabasesPath(), 'messages.db');

    _db = await factory.openDatabase(
      resolvedPath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (db) async {
          await db.rawQuery('PRAGMA journal_mode=WAL');
          await db.rawQuery('PRAGMA busy_timeout=5000');
        },
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS messages (
              id TEXT PRIMARY KEY,
              title TEXT NOT NULL,
              summary TEXT NOT NULL,
              body TEXT,
              sent_at INTEGER NOT NULL,
              received_at INTEGER NOT NULL,
              read INTEGER NOT NULL DEFAULT 0
            )
          ''');
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_messages_sent_at ON messages(sent_at DESC)',
          );
        },
      ),
    );
    return _db!;
  }

  /// Inserts or updates metadata rows without overwriting already cached [body] or [read].
  Future<void> upsertMetadataList(List<Message> items) async {
    if (items.isEmpty) return;
    final db = await _open();
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final item in items) {
        batch.rawInsert(
          '''
          INSERT INTO messages (id, title, summary, body, sent_at, received_at, read)
          VALUES (?, ?, ?, NULL, ?, ?, 0)
          ON CONFLICT(id) DO UPDATE SET
            title = excluded.title,
            summary = excluded.summary,
            sent_at = excluded.sent_at
          ''',
          [
            item.id,
            item.title,
            item.summary,
            item.sentAt.millisecondsSinceEpoch,
            item.receivedAt.millisecondsSinceEpoch,
          ],
        );
      }
      await batch.commit(noResult: true);
    });
  }

  /// Inserts or updates a full message including [body], preserving existing [read] state.
  Future<void> upsertFullMessage(Message message) async {
    final db = await _open();
    await db.rawInsert(
      '''
      INSERT INTO messages (id, title, summary, body, sent_at, received_at, read)
      VALUES (?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        title = excluded.title,
        summary = excluded.summary,
        body = COALESCE(excluded.body, messages.body),
        sent_at = excluded.sent_at
      ''',
      [
        message.id,
        message.title,
        message.summary,
        message.body,
        message.sentAt.millisecondsSinceEpoch,
        message.receivedAt.millisecondsSinceEpoch,
        message.read ? 1 : 0,
      ],
    );
  }

  Future<Message?> getById(String id) async {
    final db = await _open();
    final rows = await db.query(
      'messages',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Message.fromDbMap(rows.first);
  }

  Future<List<Message>> queryAll({int limit = 200}) async {
    final db = await _open();
    final rows = await db.query(
      'messages',
      orderBy: 'sent_at DESC, received_at DESC, id DESC',
      limit: limit,
    );
    return rows.map(Message.fromDbMap).toList(growable: false);
  }

  Future<int?> latestSentAt() async {
    final db = await _open();
    final rows = await db.rawQuery(
      "SELECT MAX(sent_at) AS max_sent_at FROM messages WHERE id NOT LIKE 'sample-%'",
    );
    if (rows.isEmpty) return null;
    final val = rows.first['max_sent_at'];
    return val is int ? val : null;
  }

  Future<void> markRead(String id) async {
    final db = await _open();
    await db.update(
      'messages',
      {'read': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteById(String id) async {
    final db = await _open();
    await db.delete(
      'messages',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteAll() async {
    final db = await _open();
    await db.delete('messages');
  }

  Future<void> close() async {
    if (_db != null && _db!.isOpen) {
      await _db!.close();
      _db = null;
    }
  }
}
