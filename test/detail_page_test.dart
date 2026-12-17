import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:messages_box/data/message_dao.dart';
import 'package:messages_box/data/settings_store.dart';
import 'package:messages_box/models/message.dart';
import 'package:messages_box/pages/detail_page.dart';
import 'package:messages_box/services/api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  Future<void> pumpWithRealAsync(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<(MessageDao, SettingsStore)> makeDeps(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'api_base_url': 'https://api.example.com'});
    final store = await SettingsStore.create();
    final dao = MessageDao(
      databaseFactory: databaseFactoryFfi,
      dbPath: inMemoryDatabasePath,
    );
    addTearDown(() => tester.runAsync(dao.close));
    await tester.runAsync(() => dao.queryAll());
    return (dao, store);
  }

  testWidgets('renders locally cached markdown directly and marks message read', (tester) async {
    final (dao, store) = await makeDeps(tester);
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    await tester.runAsync(
      () => dao.upsertFullMessage(
        Message(
          id: 'cached-1',
          title: '缓存消息',
          summary: '摘要',
          body: '# 一级标题\n\n- 列表项\n\n```dart\nprint(1);\n```',
          sentAt: now,
          receivedAt: now,
        ),
      ),
    );

    final client = ApiClient(
      httpClient: MockClient((_) async => throw StateError('should not fetch remotely')),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: DetailPage(
          messageId: 'cached-1',
          dao: dao,
          apiClient: client,
          settingsStore: store,
        ),
      ),
    );
    await pumpWithRealAsync(tester);

    expect(find.byType(MarkdownBody), findsOneWidget);
    expect(find.text('一级标题'), findsOneWidget);
    expect(find.text('列表项'), findsOneWidget);

    final stored = await tester.runAsync(() => dao.getById('cached-1'));
    expect(stored?.read, isTrue);
  });

  testWidgets('fetches remote body when missing, supports retry on failure, and caches result', (tester) async {
    final (dao, store) = await makeDeps(tester);
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    await tester.runAsync(
      () => dao.upsertMetadataList([
        Message(
          id: 'remote-1',
          title: '远端消息',
          summary: '待拉取',
          sentAt: now,
          receivedAt: now,
        ),
      ]),
    );

    var attempt = 0;
    final client = ApiClient(
      httpClient: MockClient((request) async {
        attempt++;
        if (attempt == 1) {
          throw const SocketException('offline');
        }
        return http.Response(
          jsonEncode({
            'id': 'remote-1',
            'title': '远端消息',
            'summary': '摘要',
            'body': '## 远程正文\n\n拉取成功。',
            'sentAt': 1700000000000,
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: DetailPage(
          messageId: 'remote-1',
          dao: dao,
          apiClient: client,
          settingsStore: store,
        ),
      ),
    );
    await pumpWithRealAsync(tester);

    expect(find.text('无法获取消息正文'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '重试'));
    await pumpWithRealAsync(tester);

    expect(find.text('远程正文'), findsOneWidget);
    expect(find.text('拉取成功。'), findsOneWidget);

    final cached = await tester.runAsync(() => dao.getById('remote-1'));
    expect(cached?.body, contains('拉取成功'));
    expect(cached?.read, isTrue);
  });

  testWidgets('shows friendly message when server returns 404', (tester) async {
    final (dao, store) = await makeDeps(tester);
    final client = ApiClient(
      httpClient: MockClient((_) async => http.Response('{"error":"Not Found"}', 404)),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: DetailPage(
          messageId: 'gone-1',
          dao: dao,
          apiClient: client,
          settingsStore: store,
        ),
      ),
    );
    await pumpWithRealAsync(tester);

    expect(find.text('消息已不存在'), findsOneWidget);
  });
}
