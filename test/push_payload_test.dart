import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:messages_box/data/message_dao.dart';
import 'package:messages_box/data/settings_store.dart';
import 'package:messages_box/services/notification_service.dart';
import 'package:messages_box/services/push_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  test('extractMessageId and messageFromFcmPayload parse valid and fallback payloads', () {
    expect(PushService.extractMessageId({'messageId': ' abc-123 '}), 'abc-123');
    expect(PushService.extractMessageId({'id': 'legacy-1'}), 'legacy-1');
    expect(PushService.extractMessageId({'title': 'no id'}), isNull);

    final msg1 = PushService.messageFromFcmPayload(
      data: {
        'messageId': 'm-100',
        'title': '日报',
        'summary': '系统运行正常',
        'sentAt': '1700000000000',
      },
    );
    expect(msg1, isNotNull);
    expect(msg1!.id, 'm-100');
    expect(msg1.title, '日报');
    expect(msg1.summary, '系统运行正常');
    expect(msg1.body, isNull);
    expect(msg1.sentAt.millisecondsSinceEpoch, 1700000000000);

    final msgIso = PushService.messageFromFcmPayload(
      data: {
        'messageId': 'm-101',
        'sentAt': '2026-12-17T00:00:00Z',
      },
      notificationTitle: '来自通知栏标题',
      notificationBody: '来自通知栏摘要',
    );
    expect(msgIso, isNotNull);
    expect(msgIso!.title, '来自通知栏标题');
    expect(msgIso.summary, '来自通知栏摘要');
    expect(msgIso.sentAt.toUtc().year, 2026);
  });

  test('PushService enters degraded mode gracefully when Firebase initialization fails', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await SettingsStore.create();
    final dao = MessageDao(
      databaseFactory: databaseFactoryFfi,
      dbPath: inMemoryDatabasePath,
    );
    addTearDown(dao.close);
    final refreshNotifier = ValueNotifier<int>(0);
    final pushService = PushService(
      dao: dao,
      settingsStore: store,
      notificationService: NotificationService(),
      refreshNotifier: refreshNotifier,
    );
    addTearDown(pushService.dispose);

    await pushService.init(
      firebaseInitializer: () async {
        throw StateError('Missing google-services.json');
      },
    );

    expect(pushService.firebaseReady, isFalse);
    expect(pushService.fcmToken, isEmpty);
    expect(await pushService.setBroadcastSubscribed(false), isFalse);
    expect(store.broadcastSubscribed, isFalse);
  });
}
