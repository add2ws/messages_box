import 'package:flutter/material.dart';

import 'data/message_dao.dart';
import 'data/settings_store.dart';
import 'pages/home_page.dart';
import 'services/api_client.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settingsStore = await SettingsStore.create();
  final dao = MessageDao();
  final apiClient = ApiClient();

  runApp(
    MessagesBoxApp(
      dao: dao,
      settingsStore: settingsStore,
      apiClient: apiClient,
      firebaseReady: false,
    ),
  );
}

class MessagesBoxApp extends StatelessWidget {
  const MessagesBoxApp({
    super.key,
    required this.dao,
    required this.settingsStore,
    required this.apiClient,
    this.firebaseReady = false,
    this.fcmToken = '',
    this.notificationPermissionGranted,
    this.onToggleBroadcast,
    this.onRequestNotificationPermission,
    this.onOpenNotificationSettings,
    this.navigatorKey,
    this.refreshNotifier,
  });

  final MessageDao dao;
  final SettingsStore settingsStore;
  final ApiClient apiClient;
  final bool firebaseReady;
  final String fcmToken;
  final bool? notificationPermissionGranted;
  final Future<bool> Function(bool subscribed)? onToggleBroadcast;
  final Future<bool?> Function()? onRequestNotificationPermission;
  final Future<void> Function()? onOpenNotificationSettings;
  final GlobalKey<NavigatorState>? navigatorKey;
  final ValueNotifier<int>? refreshNotifier;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '消息盒',
      navigatorKey: navigatorKey,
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
      home: HomePage(
        dao: dao,
        settingsStore: settingsStore,
        apiClient: apiClient,
        firebaseReady: firebaseReady,
        fcmToken: fcmToken,
        notificationPermissionGranted: notificationPermissionGranted,
        onToggleBroadcast: onToggleBroadcast,
        onRequestNotificationPermission: onRequestNotificationPermission,
        onOpenNotificationSettings: onOpenNotificationSettings,
        refreshNotifier: refreshNotifier,
      ),
    );
  }
}
