import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:messages_box/data/message_dao.dart';
import 'package:messages_box/data/settings_store.dart';
import 'package:messages_box/main.dart';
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

  testWidgets('App launches in degraded mode and can insert sample markdown message', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await SettingsStore.create();
    final dao = MessageDao(
      databaseFactory: databaseFactoryFfi,
      dbPath: inMemoryDatabasePath,
    );
    addTearDown(dao.close);
    await tester.runAsync(() => dao.queryAll());

    final apiClient = ApiClient(
      httpClient: MockClient((_) async => http.Response('{"items":[]}', 200)),
    );

    await tester.pumpWidget(
      MessagesBoxApp(
        dao: dao,
        settingsStore: store,
        apiClient: apiClient,
        firebaseReady: false,
      ),
    );
    await pumpWithRealAsync(tester);

    expect(find.textContaining('未配置 Firebase'), findsOneWidget);
    expect(find.text('暂无消息'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '插入样例消息'));
    await pumpWithRealAsync(tester);

    expect(find.text('欢迎使用消息盒 Markdown 渲染样例'), findsOneWidget);
  });
}
