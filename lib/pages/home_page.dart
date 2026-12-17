import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/message_dao.dart';
import '../data/settings_store.dart';
import '../models/message.dart';
import '../services/api_client.dart';
import '../services/sample_messages.dart';
import 'detail_page.dart';
import 'settings_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.dao,
    required this.settingsStore,
    required this.apiClient,
    required this.firebaseReady,
    this.fcmToken = '',
    this.notificationPermissionGranted,
    this.onToggleBroadcast,
    this.onRequestNotificationPermission,
    this.onOpenNotificationSettings,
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
  final ValueNotifier<int>? refreshNotifier;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  List<Message> _messages = const [];
  bool _loadingLocal = true;
  bool _syncing = false;
  String? _syncError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.refreshNotifier?.addListener(_onExternalRefresh);
    _initLoad();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.refreshNotifier?.removeListener(_onExternalRefresh);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _reloadLocalAndSync(silent: true);
    }
  }

  void _onExternalRefresh() {
    _reloadLocal();
  }

  Future<void> _initLoad() async {
    await _reloadLocal();
    await _syncFromServer(silent: true);
  }

  Future<void> _reloadLocalAndSync({bool silent = false}) async {
    await _reloadLocal();
    await _syncFromServer(silent: silent);
  }

  Future<void> _reloadLocal() async {
    final rows = await widget.dao.queryAll();
    if (!mounted) return;
    setState(() {
      _messages = rows;
      _loadingLocal = false;
    });
  }

  Future<void> _syncFromServer({bool silent = false}) async {
    final baseUrl = widget.settingsStore.apiBaseUrl;
    if (baseUrl.isEmpty) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先在设置页填写后端 API 地址')),
        );
      }
      return;
    }

    if (_syncing) return;
    setState(() {
      _syncing = true;
      if (!silent) _syncError = null;
    });

    try {
      final latestSentAt = silent ? await widget.dao.latestSentAt() : null;
      final remoteItems = await widget.apiClient.fetchMessages(
        baseUrl: baseUrl,
        apiToken: widget.settingsStore.apiToken,
        sinceMs: latestSentAt,
      );
      await widget.dao.upsertMetadataList(remoteItems);
      final rows = await widget.dao.queryAll();
      if (!mounted) return;
      setState(() {
        _messages = rows;
        _syncing = false;
        _syncError = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _syncError = e.message;
      });
      if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _syncError = '同步失败：$e';
      });
      if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('同步失败：$e')));
      }
    }
  }

  Future<void> _openDetail(Message message) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DetailPage(
          messageId: message.id,
          dao: widget.dao,
          apiClient: widget.apiClient,
          settingsStore: widget.settingsStore,
          initialMessage: message,
        ),
      ),
    );
    await _reloadLocal();
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(
          settingsStore: widget.settingsStore,
          dao: widget.dao,
          apiClient: widget.apiClient,
          firebaseReady: widget.firebaseReady,
          fcmToken: widget.fcmToken,
          notificationPermissionGranted: widget.notificationPermissionGranted,
          onToggleBroadcast: widget.onToggleBroadcast,
          onRequestNotificationPermission: widget.onRequestNotificationPermission,
          onOpenNotificationSettings: widget.onOpenNotificationSettings,
          onMessagesChanged: () {
            _reloadLocal();
          },
        ),
      ),
    );
    await _reloadLocalAndSync(silent: true);
  }

  Future<void> _insertSampleAndOpen() async {
    final sample = SampleMessages.buildSampleMessage();
    await widget.dao.upsertFullMessage(sample);
    await _reloadLocal();
  }

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    if (local.year == now.year) {
      return DateFormat('MM-dd HH:mm').format(local);
    }
    return DateFormat('yyyy-MM-dd HH:mm').format(local);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasBaseUrl = widget.settingsStore.apiBaseUrl.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('消息盒'),
        actions: [
          IconButton(
            tooltip: '同步消息',
            onPressed: _syncing ? null : () => _syncFromServer(silent: false),
            icon: _syncing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync),
          ),
          IconButton(
            tooltip: '设置',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          if (!widget.firebaseReady)
            _StatusBanner(
              icon: Icons.info_outline,
              backgroundColor: colors.secondaryContainer,
              foregroundColor: colors.onSecondaryContainer,
              message: '未配置 Firebase（降级模式）：可同步后端消息或插入样例验证渲染',
            ),
          if (!hasBaseUrl)
            _StatusBanner(
              icon: Icons.link_off,
              backgroundColor: colors.tertiaryContainer,
              foregroundColor: colors.onTertiaryContainer,
              message: '尚未配置后端 API 地址',
              actionLabel: '去设置',
              onAction: _openSettings,
            )
          else if (_syncError != null)
            _StatusBanner(
              icon: Icons.warning_amber_rounded,
              backgroundColor: colors.errorContainer,
              foregroundColor: colors.onErrorContainer,
              message: _syncError!,
              actionLabel: '重试',
              onAction: () => _syncFromServer(silent: false),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _syncFromServer(silent: false),
              child: _buildListView(theme, colors),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildListView(ThemeData theme, ColorScheme colors) {
    if (_loadingLocal) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_messages.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 60),
          Icon(Icons.inbox_outlined, size: 64, color: colors.onSurfaceVariant),
          const SizedBox(height: 16),
          Text(
            '暂无消息',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            '下拉刷新从后端同步消息，或先插入样例消息测试 Markdown 渲染。',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _insertSampleAndOpen,
                icon: const Icon(Icons.article_outlined),
                label: const Text('插入样例消息'),
              ),
              OutlinedButton.icon(
                onPressed: _openSettings,
                icon: const Icon(Icons.settings_outlined),
                label: const Text('配置后端'),
              ),
            ],
          ),
        ],
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: _messages.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final msg = _messages[index];
        return Dismissible(
          key: ValueKey(msg.id),
          direction: DismissDirection.endToStart,
          background: Container(
            color: colors.error,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Icon(Icons.delete_outline, color: colors.onError),
          ),
          onDismissed: (_) async {
            await widget.dao.deleteById(msg.id);
            await _reloadLocal();
          },
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            leading: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Icon(
                msg.read ? Icons.mark_email_read_outlined : Icons.circle,
                size: msg.read ? 20 : 12,
                color: msg.read ? colors.onSurfaceVariant : colors.primary,
              ),
            ),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    msg.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: msg.read ? FontWeight.w500 : FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _formatDate(msg.sentAt),
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                msg.summary.isNotEmpty ? msg.summary : '点击查看详情',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
            onTap: () => _openDetail(msg),
          ),
        );
      },
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.icon,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final Color backgroundColor;
  final Color foregroundColor;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 18, color: foregroundColor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: TextStyle(fontSize: 12.5, color: foregroundColor),
              ),
            ),
            if (actionLabel != null && onAction != null)
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(
                  foregroundColor: foregroundColor,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 32),
                ),
                child: Text(actionLabel!),
              ),
          ],
        ),
      ),
    );
  }
}
