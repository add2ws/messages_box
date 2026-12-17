import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/message_dao.dart';
import '../data/settings_store.dart';
import '../models/message.dart';
import '../services/api_client.dart';

class DetailPage extends StatefulWidget {
  const DetailPage({
    super.key,
    required this.messageId,
    required this.dao,
    required this.apiClient,
    required this.settingsStore,
    this.initialMessage,
  });

  final String messageId;
  final MessageDao dao;
  final ApiClient apiClient;
  final SettingsStore settingsStore;
  final Message? initialMessage;

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  Message? _message;
  bool _loading = true;
  String? _errorMessage;
  bool _notFoundOnServer = false;

  @override
  void initState() {
    super.initState();
    _message = widget.initialMessage;
    _loadMessage();
  }

  Future<void> _loadMessage() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
      _notFoundOnServer = false;
    });

    try {
      final local = await widget.dao.getById(widget.messageId) ?? widget.initialMessage;
      if (!mounted) return;
      if (local != null) {
        setState(() {
          _message = local;
        });
      }

      if (local != null && local.hasBody) {
        await widget.dao.markRead(local.id);
        if (!mounted) return;
        setState(() {
          _message = local.copyWith(read: true);
          _loading = false;
        });
        return;
      }

      final remote = await widget.apiClient.fetchMessageDetail(
        baseUrl: widget.settingsStore.apiBaseUrl,
        apiToken: widget.settingsStore.apiToken,
        id: widget.messageId,
      );
      final saved = remote.copyWith(read: true);
      await widget.dao.upsertFullMessage(saved);
      await widget.dao.markRead(saved.id);
      if (!mounted) return;
      setState(() {
        _message = saved;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _notFoundOnServer = e.kind == ApiErrorKind.notFound;
        _errorMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = '加载消息失败：$e';
      });
    }
  }

  Future<void> _openLink(String? href) async {
    if (href == null || href.trim().isEmpty) return;
    final uri = Uri.tryParse(href.trim());
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https' || uri.scheme == 'mailto')) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('不支持的链接协议')),
      );
      return;
    }

    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('无法打开链接：$href')),
      );
    }
  }

  MarkdownStyleSheet _buildStyleSheet(ThemeData theme) {
    final base = MarkdownStyleSheet.fromTheme(theme);
    final colors = theme.colorScheme;
    final bodyStyle = theme.textTheme.bodyMedium ?? const TextStyle(fontSize: 15);

    return base.copyWith(
      p: bodyStyle.copyWith(height: 1.6),
      h1: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, height: 1.35),
      h2: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, height: 1.35),
      h3: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.35),
      code: bodyStyle.copyWith(
        fontFamily: 'monospace',
        fontSize: (bodyStyle.fontSize ?? 14) * 0.88,
        color: colors.onSurface,
        backgroundColor: colors.surfaceContainerHighest,
      ),
      codeblockPadding: const EdgeInsets.all(12),
      codeblockDecoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      blockquotePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      blockquoteDecoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(6),
        border: Border(
          left: BorderSide(color: colors.primary, width: 4),
        ),
      ),
      tableColumnWidth: const IntrinsicColumnWidth(),
      tableBorder: TableBorder.all(color: colors.outlineVariant),
      tableHead: bodyStyle.copyWith(fontWeight: FontWeight.w600),
      tableBody: bodyStyle,
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      a: TextStyle(
        color: colors.primary,
        decoration: TextDecoration.underline,
      ),
    );
  }

  Widget _buildImage(Uri uri, String? title, String? alt) {
    final isHttp = uri.scheme == 'http' || uri.scheme == 'https';
    if (!isHttp) {
      return _ImagePlaceholder(label: alt ?? title ?? '不支持的图片地址');
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          uri.toString(),
          fit: BoxFit.contain,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return Container(
              height: 140,
              alignment: Alignment.center,
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: const CircularProgressIndicator(strokeWidth: 2),
            );
          },
          errorBuilder: (context, error, stackTrace) {
            return _ImagePlaceholder(
              label: (alt != null && alt.isNotEmpty) ? '图片加载失败：$alt' : '图片加载失败',
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final msg = _message;

    return Scaffold(
      appBar: AppBar(
        title: Text(msg?.title ?? '消息详情'),
        actions: [
          if (!_loading)
            IconButton(
              tooltip: '重新加载',
              icon: const Icon(Icons.refresh),
              onPressed: _loadMessage,
            ),
        ],
      ),
      body: _buildBody(theme, colors, msg),
    );
  }

  Widget _buildBody(ThemeData theme, ColorScheme colors, Message? msg) {
    if (_loading && (msg == null || !msg.hasBody)) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('正在获取消息正文…'),
          ],
        ),
      );
    }

    if (msg != null && msg.hasBody) {
      final timeText = DateFormat('yyyy-MM-dd HH:mm:ss').format(msg.sentAt.toLocal());
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        child: SelectionArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                msg.title,
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                '发送时间：$timeText',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
              const Divider(height: 24),
              MarkdownBody(
                data: msg.body!,
                selectable: false,
                styleSheet: _buildStyleSheet(theme),
                imageBuilder: _buildImage,
                onTapLink: (text, href, title) => _openLink(href),
              ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _notFoundOnServer ? Icons.delete_outline : Icons.cloud_off,
              size: 48,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              _notFoundOnServer ? '消息已不存在' : '无法获取消息正文',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              _errorMessage ?? '请检查网络连接与设置页中的后端配置。',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              children: [
                FilledButton.icon(
                  onPressed: _loadMessage,
                  icon: const Icon(Icons.refresh),
                  label: const Text('重试'),
                ),
                if (_notFoundOnServer && msg != null)
                  OutlinedButton.icon(
                    onPressed: () async {
                      await widget.dao.deleteById(msg.id);
                      if (mounted) Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('移除本地记录'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ImagePlaceholder extends StatelessWidget {
  const _ImagePlaceholder({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.broken_image_outlined, color: colors.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
