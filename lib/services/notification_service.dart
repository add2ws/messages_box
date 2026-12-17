import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationService {
  NotificationService({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const String channelId = 'messages_channel';
  static const String channelName = '消息推送';
  static const String channelDescription = '接收轻量 Markdown 推送通知';

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;

  Future<void> init({
    void Function(String messageId)? onTapMessage,
  }) async {
    if (_initialized) return;
    _initialized = true;

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidSettings);

    try {
      await _plugin.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload?.trim();
          if (payload != null && payload.isNotEmpty) {
            onTapMessage?.call(payload);
          }
        },
      );

      final androidPlugin = _androidPlugin();
      if (androidPlugin != null) {
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            channelId,
            channelName,
            description: channelDescription,
            importance: Importance.high,
          ),
        );
      }
    } catch (e) {
      debugPrint('[NotificationService] init skipped: $e');
    }
  }

  AndroidFlutterLocalNotificationsPlugin? _androidPlugin() {
    return _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  }

  Future<String?> getInitialNotificationMessageId() async {
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      if (details != null && details.didNotificationLaunchApp) {
        final payload = details.notificationResponse?.payload?.trim();
        if (payload != null && payload.isNotEmpty) {
          return payload;
        }
      }
    } catch (e) {
      debugPrint('[NotificationService] getInitialNotificationMessageId error: $e');
    }
    return null;
  }

  Future<bool?> areNotificationsEnabled() async {
    try {
      return await _androidPlugin()?.areNotificationsEnabled();
    } catch (_) {
      return null;
    }
  }

  Future<bool?> requestPermission() async {
    try {
      return await _androidPlugin()?.requestNotificationsPermission();
    } catch (_) {
      return null;
    }
  }

  Future<void> openNotificationSettings() async {
    try {
      await _androidPlugin()?.openAppNotificationSettings();
    } catch (e) {
      debugPrint('[NotificationService] openNotificationSettings error: $e');
    }
  }

  Future<void> showMessageNotification({
    required String messageId,
    required String title,
    required String body,
  }) async {
    final notificationId = messageId.hashCode & 0x7fffffff;
    const androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: Importance.high,
      priority: Priority.high,
    );
    const details = NotificationDetails(android: androidDetails);

    await _plugin.show(
      id: notificationId,
      title: title,
      body: body.isNotEmpty ? body : '点击查看详情',
      notificationDetails: details,
      payload: messageId,
    );
  }
}
