import 'package:flutter/material.dart';

import 'data/message_dao.dart';
import 'data/settings_store.dart';
import 'pages/detail_page.dart';
import 'pages/home_page.dart';
import 'services/api_client.dart';
import 'services/notification_service.dart';
import 'services/push_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settingsStore = await SettingsStore.create();
  final dao = MessageDao();
  final apiClient = ApiClient();
  final notificationService = NotificationService();
  final refreshNotifier = ValueNotifier<int>(0);

  final pushService = PushService(
    dao: dao,
    settingsStore: settingsStore,
    notificationService: notificationService,
    refreshNotifier: refreshNotifier,
  );
  await pushService.init();

  runApp(
    MessagesBoxApp(
      dao: dao,
      settingsStore: settingsStore,
      apiClient: apiClient,
      pushService: pushService,
      refreshNotifier: refreshNotifier,
    ),
  );
}

class MessagesBoxApp extends StatefulWidget {
  const MessagesBoxApp({
    super.key,
    required this.dao,
    required this.settingsStore,
    required this.apiClient,
    this.pushService,
    this.firebaseReady = false,
    this.refreshNotifier,
  });

  final MessageDao dao;
  final SettingsStore settingsStore;
  final ApiClient apiClient;
  final PushService? pushService;
  final bool firebaseReady;
  final ValueNotifier<int>? refreshNotifier;

  @override
  State<MessagesBoxApp> createState() => _MessagesBoxAppState();
}

class _MessagesBoxAppState extends State<MessagesBoxApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  String? _activeDetailMessageId;

  @override
  void initState() {
    super.initState();
    widget.pushService?.onOpenMessage = _openMessageDetail;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final initialId = widget.pushService?.takePendingInitialMessageId();
      if (initialId != null && initialId.isNotEmpty) {
        _openMessageDetail(initialId);
      }
    });
  }

  @override
  void didUpdateWidget(covariant MessagesBoxApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pushService != widget.pushService) {
      oldWidget.pushService?.onOpenMessage = null;
      widget.pushService?.onOpenMessage = _openMessageDetail;
    }
  }

  void _openMessageDetail(String messageId) {
    final nav = _navigatorKey.currentState;
    if (nav == null || _activeDetailMessageId == messageId) return;

    _activeDetailMessageId = messageId;
    nav
        .push(
          MaterialPageRoute<void>(
            settings: RouteSettings(name: 'detail:$messageId'),
            builder: (_) => DetailPage(
              messageId: messageId,
              dao: widget.dao,
              apiClient: widget.apiClient,
              settingsStore: widget.settingsStore,
            ),
          ),
        )
        .whenComplete(() {
          if (_activeDetailMessageId == messageId) {
            _activeDetailMessageId = null;
          }
          widget.refreshNotifier?.value++;
        });
  }

  Widget _buildHome() {
    final push = widget.pushService;
    if (push == null) {
      return HomePage(
        dao: widget.dao,
        settingsStore: widget.settingsStore,
        apiClient: widget.apiClient,
        firebaseReady: widget.firebaseReady,
        refreshNotifier: widget.refreshNotifier,
      );
    }

    return ListenableBuilder(
      listenable: push,
      builder: (context, _) {
        return HomePage(
          dao: widget.dao,
          settingsStore: widget.settingsStore,
          apiClient: widget.apiClient,
          firebaseReady: push.firebaseReady,
          fcmToken: push.fcmToken,
          notificationPermissionGranted: push.notificationPermissionGranted,
          onToggleBroadcast: push.setBroadcastSubscribed,
          onRequestNotificationPermission: push.requestNotificationPermission,
          onOpenNotificationSettings: push.openNotificationSettings,
          refreshNotifier: widget.refreshNotifier,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '消息盒',
      navigatorKey: _navigatorKey,
      themeMode: ThemeMode.system,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.indigo,
          brightness: Brightness.light,
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.indigo,
          brightness: Brightness.dark,
        ),
      ),
      home: _buildHome(),
    );
  }
}
