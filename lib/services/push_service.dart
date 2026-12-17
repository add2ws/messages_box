import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../data/message_dao.dart';
import '../data/settings_store.dart';
import '../models/message.dart';
import 'notification_service.dart';

typedef FirebaseInitializer = Future<void> Function();

class PushService extends ChangeNotifier {
  PushService({
    required this.dao,
    required this.settingsStore,
    required this.notificationService,
    required this.refreshNotifier,
    this.onOpenMessage,
  });

  static const String broadcastTopic = 'broadcast';

  final MessageDao dao;
  final SettingsStore settingsStore;
  final NotificationService notificationService;
  final ValueNotifier<int> refreshNotifier;
  void Function(String messageId)? onOpenMessage;

  bool _firebaseReady = false;
  String _fcmToken = '';
  bool? _notificationPermissionGranted;
  String? _pendingInitialMessageId;

  StreamSubscription<RemoteMessage>? _onMessageSub;
  StreamSubscription<RemoteMessage>? _onOpenedSub;
  StreamSubscription<String>? _onTokenRefreshSub;

  bool get firebaseReady => _firebaseReady;
  String get fcmToken => _fcmToken;
  bool? get notificationPermissionGranted => _notificationPermissionGranted;

  static String? extractMessageId(Map<String, dynamic> data) {
    final raw = data['messageId'] ?? data['id'];
    if (raw is String && raw.trim().isNotEmpty) {
      return raw.trim();
    }
    return null;
  }

  static Message? messageFromFcmPayload({
    required Map<String, dynamic> data,
    String? notificationTitle,
    String? notificationBody,
    DateTime? receivedAt,
  }) {
    final messageId = extractMessageId(data);
    if (messageId == null) return null;

    final rawTitle = data['title'] ?? notificationTitle;
    final title = (rawTitle is String && rawTitle.trim().isNotEmpty)
        ? rawTitle.trim()
        : '新消息';

    final rawSummary = data['summary'] ?? notificationBody;
    final summary = rawSummary is String ? rawSummary.trim() : '';

    return Message(
      id: messageId,
      title: title,
      summary: summary,
      body: null,
      sentAt: Message.parseTimestamp(data['sentAt']),
      receivedAt: receivedAt ?? DateTime.now(),
      read: false,
    );
  }

  String? takePendingInitialMessageId() {
    final id = _pendingInitialMessageId;
    _pendingInitialMessageId = null;
    return id;
  }

  Future<void> init({FirebaseInitializer? firebaseInitializer}) async {
    await notificationService.init(onTapMessage: _dispatchOpenMessage);
    _notificationPermissionGranted = await notificationService.areNotificationsEnabled();
    _pendingInitialMessageId = await notificationService.getInitialNotificationMessageId();

    try {
      await (firebaseInitializer ?? () => Firebase.initializeApp())();
      _firebaseReady = true;
    } catch (e) {
      _firebaseReady = false;
      debugPrint('[PushService] Firebase not configured, entering degraded mode: $e');
      notifyListeners();
      return;
    }

    final messaging = FirebaseMessaging.instance;
    try {
      final settings = await messaging.requestPermission();
      final grantedByFcm =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
      final grantedByAndroid = await notificationService.requestPermission();
      _notificationPermissionGranted = grantedByAndroid ?? grantedByFcm;
    } catch (e) {
      debugPrint('[PushService] requestPermission error: $e');
    }

    try {
      // Standard FCM registration token is required for firebase-admin --token direct sends.
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        _fcmToken = token;
        await settingsStore.setFcmToken(token);
      }
    } catch (e) {
      debugPrint('[PushService] getToken error: $e');
    }

    // ignore: deprecated_member_use
    _onTokenRefreshSub = messaging.onTokenRefresh.listen((newToken) async {
      _fcmToken = newToken;
      await settingsStore.setFcmToken(newToken);
      notifyListeners();
    });

    await _syncTopicSubscription();

    _onMessageSub = FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
    _onOpenedSub = FirebaseMessaging.onMessageOpenedApp.listen((remoteMessage) {
      final id = extractMessageId(remoteMessage.data);
      if (id != null) {
        _dispatchOpenMessage(id);
      }
    });

    try {
      final initialRemote = await messaging.getInitialMessage();
      if (initialRemote != null) {
        final id = extractMessageId(initialRemote.data);
        if (id != null) {
          _pendingInitialMessageId = id;
        }
      }
    } catch (e) {
      debugPrint('[PushService] getInitialMessage error: $e');
    }

    notifyListeners();
  }

  Future<bool> _syncTopicSubscription() async {
    if (!_firebaseReady) return false;
    try {
      if (settingsStore.broadcastSubscribed) {
        await FirebaseMessaging.instance.subscribeToTopic(broadcastTopic);
      } else {
        await FirebaseMessaging.instance.unsubscribeFromTopic(broadcastTopic);
      }
      return true;
    } catch (e) {
      debugPrint('[PushService] topic sync skipped (will retry next start): $e');
      return false;
    }
  }

  Future<bool> setBroadcastSubscribed(bool subscribed) async {
    await settingsStore.setBroadcastSubscribed(subscribed);
    return _syncTopicSubscription();
  }

  Future<bool?> requestNotificationPermission() async {
    final granted = await notificationService.requestPermission();
    if (granted != null) {
      _notificationPermissionGranted = granted;
      notifyListeners();
    }
    return granted;
  }

  Future<void> openNotificationSettings() async {
    await notificationService.openNotificationSettings();
  }

  Future<void> _handleForegroundMessage(RemoteMessage remoteMessage) async {
    final parsed = messageFromFcmPayload(
      data: remoteMessage.data,
      notificationTitle: remoteMessage.notification?.title,
      notificationBody: remoteMessage.notification?.body,
    );

    if (parsed != null) {
      await dao.upsertMetadataList([parsed]);
      refreshNotifier.value++;
      await notificationService.showMessageNotification(
        messageId: parsed.id,
        title: parsed.title,
        body: parsed.summary,
      );
      return;
    }

    final fallbackTitle = remoteMessage.notification?.title ?? '新消息';
    final fallbackBody = remoteMessage.notification?.body ?? '请下拉刷新查看最新消息';
    refreshNotifier.value++;
    await notificationService.showMessageNotification(
      messageId: remoteMessage.messageId ?? DateTime.now().millisecondsSinceEpoch.toString(),
      title: fallbackTitle,
      body: fallbackBody,
    );
  }

  void _dispatchOpenMessage(String messageId) {
    final handler = onOpenMessage;
    if (handler != null) {
      handler(messageId);
    } else {
      _pendingInitialMessageId = messageId;
    }
  }

  @override
  void dispose() {
    _onMessageSub?.cancel();
    _onOpenedSub?.cancel();
    _onTokenRefreshSub?.cancel();
    super.dispose();
  }
}
