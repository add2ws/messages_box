import 'package:flutter_test/flutter_test.dart';
import 'package:messages_box/data/message_dao.dart';
import 'package:messages_box/models/message.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late MessageDao dao;

  setUp(() {
    dao = MessageDao(
      databaseFactory: databaseFactoryFfi,
      dbPath: inMemoryDatabasePath,
    );
  });

  tearDown(() async {
    await dao.close();
  });

  test('upsertMetadataList inserts, sorts descending, and preserves cached body and read state', () async {
    final t1 = DateTime.fromMillisecondsSinceEpoch(1000);
    final t2 = DateTime.fromMillisecondsSinceEpoch(2000);

    await dao.upsertFullMessage(
      Message(
        id: 'm1',
        title: 'Old Title',
        summary: 'Old Summary',
        body: '# Full Markdown Body',
        sentAt: t1,
        receivedAt: t1,
      ),
    );
    await dao.markRead('m1');

    // Syncing metadata from list endpoint must not overwrite cached body or read flag.
    await dao.upsertMetadataList([
      Message(
        id: 'm1',
        title: 'Updated Title',
        summary: 'Updated Summary',
        body: null,
        sentAt: t1,
        receivedAt: DateTime.fromMillisecondsSinceEpoch(5000),
      ),
      Message(
        id: 'm2',
        title: 'Second',
        summary: 'Summary 2',
        body: null,
        sentAt: t2,
        receivedAt: t2,
      ),
    ]);

    final all = await dao.queryAll();
    expect(all.map((m) => m.id).toList(), ['m2', 'm1']);

    final m1 = await dao.getById('m1');
    expect(m1, isNotNull);
    expect(m1!.title, 'Updated Title');
    expect(m1.body, '# Full Markdown Body');
    expect(m1.read, isTrue);

    final m2 = await dao.getById('m2');
    expect(m2?.body, isNull);
    expect(m2?.read, isFalse);

    expect(await dao.latestSentAt(), 2000);
  });

  test('deleteById and deleteAll remove records cleanly', () async {
    final now = DateTime.fromMillisecondsSinceEpoch(3000);
    await dao.upsertMetadataList([
      Message(id: 'a', title: 'A', summary: 'sa', sentAt: now, receivedAt: now),
      Message(id: 'b', title: 'B', summary: 'sb', sentAt: now, receivedAt: now),
    ]);

    await dao.deleteById('a');
    expect((await dao.queryAll()).map((m) => m.id).toList(), ['b']);

    await dao.deleteAll();
    expect(await dao.queryAll(), isEmpty);
  });
}
