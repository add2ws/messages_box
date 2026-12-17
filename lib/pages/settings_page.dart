import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/message_dao.dart';
import '../data/settings_store.dart';
import '../services/api_client.dart';
import '../services/sample_messages.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.settingsStore,
    required this.dao,
    required this.apiClient,
    required this.firebaseReady,
    required this.fcmToken,
    this.notificationPermissionGranted,
    this.onToggleBroadcast,
    this.onRequestNotificationPermission,
    this.onOpenNotificationSettings,
    this.onMessagesChanged,
  });

  final SettingsStore settingsStore;
  final MessageDao dao;
  final ApiClient apiClient;
  final bool firebaseReady;
  final String fcmToken;
  final bool? notificationPermissionGranted;
  final Future<bool> Function(bool subscribed)? onToggleBroadcast;
  final Future<bool?> Function()? onRequestNotificationPermission;
  final Future<void> Function()? onOpenNotificationSettings;
  final VoidCallback? onMessagesChanged;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _urlController;
  late final TextEditingController _tokenController;
  late bool _broadcastSubscribed;
  bool _obscureToken = true;
  bool _testingConnection = false;
  String? _connectionStatus;
  bool? _connectionOk;
  bool? _permissionGranted;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: widget.settingsStore.apiBaseUrl);
    _tokenController = TextEditingController(text: widget.settingsStore.apiToken);
    _broadcastSubscribed = widget.settingsStore.broadcastSubscribed;
    _permissionGranted = widget.notificationPermissionGranted;
  }

  @override
  void dispose() {
    _urlController.dispose();
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _saveSettings({bool showToast = true}) async {
    await widget.settingsStore.setApiBaseUrl(_urlController.text);
    await widget.settingsStore.setApiToken(_tokenController.text);
    widget.onMessagesChanged?.call();
    if (showToast && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已保存后端配置')),
      );
    }
  }

  Future<void> _testConnection() async {
    await _saveSettings(showToast: false);
    setState(() {
      _testingConnection = true;
      _connectionStatus = null;
      _connectionOk = null;
    });

    final baseUrl = widget.settingsStore.apiBaseUrl;
    final token = widget.settingsStore.apiToken;

    try {
      final healthy = await widget.apiClient.checkHealth(baseUrl);
      if (!healthy) {
        if (!mounted) return;
        setState(() {
          _testingConnection = false;
          _connectionOk = false;
          _connectionStatus = '健康检查未返回 ok=true';
        });
        return;
      }

      await widget.apiClient.fetchMessages(
        baseUrl: baseUrl,
        apiToken: token,
        limit: 1,
      );

      if (!mounted) return;
      setState(() {
        _testingConnection = false;
        _connectionOk = true;
        _connectionStatus = '连接成功：/health 与 /api/messages 鉴权均通过。';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _testingConnection = false;
        _connectionOk = false;
        _connectionStatus = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testingConnection = false;
        _connectionOk = false;
        _connectionStatus = '连接测试失败：$e';
      });
    }
  }

  Future<void> _handleBroadcastChanged(bool value) async {
    setState(() => _broadcastSubscribed = value);
    await widget.settingsStore.setBroadcastSubscribed(value);
    if (widget.onToggleBroadcast != null) {
      final ok = await widget.onToggleBroadcast!(value);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('主题状态已保存，将在网络及 Firebase 就绪后自动同步')),
        );
      }
    }
  }

  Future<void> _insertSampleMessage() async {
    final sample = SampleMessages.buildSampleMessage();
    await widget.dao.upsertFullMessage(sample);
    widget.onMessagesChanged?.call();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已插入一条 Markdown 样例消息')),
    );
  }

  Future<void> _confirmClearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空本地消息'),
        content: const Text('确定清空本地缓存的所有消息记录吗？此操作不影响后端服务器数据。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await widget.dao.deleteAll();
      widget.onMessagesChanged?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已清空本地消息')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokenText = widget.fcmToken.isNotEmpty
        ? widget.fcmToken
        : widget.settingsStore.fcmToken;

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('后端接口配置', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _urlController,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'API Base URL',
                      hintText: 'https://msgbox.example.com',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _tokenController,
                    obscureText: _obscureToken,
                    decoration: InputDecoration(
                      labelText: 'API Token',
                      hintText: 'Bearer Token（可留空）',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: _obscureToken ? '显示 Token' : '隐藏 Token',
                        icon: Icon(_obscureToken ? Icons.visibility : Icons.visibility_off),
                        onPressed: () => setState(() => _obscureToken = !_obscureToken),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _saveSettings,
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('保存配置'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _testingConnection ? null : _testConnection,
                        icon: _testingConnection
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.wifi_tethering),
                        label: const Text('测试连接'),
                      ),
                    ],
                  ),
                  if (_connectionStatus != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: _connectionOk == true
                            ? colors.primaryContainer
                            : colors.errorContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _connectionStatus!,
                        style: TextStyle(
                          color: _connectionOk == true
                              ? colors.onPrimaryContainer
                              : colors.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Text('推送与通知', style: theme.textTheme.titleMedium),
                ),
                ListTile(
                  leading: Icon(
                    widget.firebaseReady ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                  ),
                  title: const Text('Firebase 状态'),
                  subtitle: Text(
                    widget.firebaseReady ? '已初始化，可接收 FCM 推送' : '未配置 Firebase（降级模式）',
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.notifications_outlined),
                  title: const Text('系统通知权限'),
                  subtitle: Text(
                    _permissionGranted == null
                        ? '待检测'
                        : (_permissionGranted! ? '已允许' : '未授权（点击右侧按钮申请或前往设置）'),
                  ),
                  trailing: Wrap(
                    spacing: 4,
                    children: [
                      if (widget.onRequestNotificationPermission != null &&
                          _permissionGranted != true)
                        TextButton(
                          onPressed: () async {
                            final granted = await widget.onRequestNotificationPermission!();
                            if (mounted && granted != null) {
                              setState(() => _permissionGranted = granted);
                            }
                          },
                          child: const Text('授权'),
                        ),
                      if (widget.onOpenNotificationSettings != null)
                        TextButton(
                          onPressed: () => widget.onOpenNotificationSettings!(),
                          child: const Text('设置'),
                        ),
                    ],
                  ),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.campaign_outlined),
                  title: const Text('订阅 broadcast 主题'),
                  subtitle: const Text('接收广播推送通知'),
                  value: _broadcastSubscribed,
                  onChanged: _handleBroadcastChanged,
                ),
                ListTile(
                  leading: const Icon(Icons.key_outlined),
                  title: const Text('FCM 设备 Token'),
                  subtitle: SelectableText(
                    tokenText.isNotEmpty ? tokenText : '暂无 Token（需要真实 google-services.json）',
                    style: theme.textTheme.bodySmall,
                  ),
                  trailing: IconButton(
                    tooltip: '复制 Token',
                    icon: const Icon(Icons.copy),
                    onPressed: tokenText.isEmpty
                        ? null
                        : () async {
                            await Clipboard.setData(ClipboardData(text: tokenText));
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('已复制 FCM Token')),
                            );
                          },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Text('调试与数据维护', style: theme.textTheme.titleMedium),
                ),
                ListTile(
                  leading: const Icon(Icons.article_outlined),
                  title: const Text('插入样例 Markdown'),
                  subtitle: const Text('无后端或无 FCM 时用于验证渲染效果'),
                  onTap: _insertSampleMessage,
                ),
                ListTile(
                  leading: Icon(Icons.delete_sweep_outlined, color: colors.error),
                  title: Text('清空本地消息', style: TextStyle(color: colors.error)),
                  subtitle: const Text('仅清理本机离线缓存数据库'),
                  onTap: _confirmClearAll,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
