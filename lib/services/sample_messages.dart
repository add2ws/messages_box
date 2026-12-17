import '../models/message.dart';

class SampleMessages {
  static Message buildSampleMessage() {
    final now = DateTime.now();
    const markdownBody = '''
# 欢迎使用消息盒 Markdown 渲染样例

这条样例消息用于验证离线/未配置 Firebase 状态下的 **Markdown** 完整渲染效果。

## 1. 常用格式与列表

- 支持 **粗体**、*斜体*、~~删除线~~ 与 `行内代码`
- 支持点击外部链接：[Flutter 官网](https://flutter.dev)
- 支持有序与任务列表：
  1. 第一步：接收轻量 FCM 通知
  2. 第二步：从后端拉取完整 Markdown 正文

- [x] 本地 SQLite WAL 离线缓存
- [x] 详情页代码块与表格横向滚动

> 提示：长按正文或代码块可以选择并复制内容。

## 2. 宽表格展示

| 模块 | 职责 | 存储策略 | 备注 |
| --- | --- | --- | --- |
| FCM 通道 | 推送标题、摘要与消息 ID | 系统通知栏 | 避开 4KB 体积限制 |
| 后端 API | 提供历史列表与完整正文 | SQLite (WAL) | Bearer Token 鉴权 |
| 客户端 | 拉取正文并本地渲染缓存 | 本地 sqflite | 断网重开仍可离线阅读 |

## 3. 代码块高亮与等宽字体

```dart
Future<void> syncInbox(MessageDao dao, ApiClient api) async {
  final latest = await dao.latestSentAt();
  final items = await api.fetchMessages(baseUrl: baseUrl, sinceMs: latest);
  await dao.upsertMetadataList(items);
}
```

## 4. 网络图片加载

![示例徽标](https://docs.flutter.dev/assets/images/shared/brand/flutter/logo/flutter-lockup.png)
''';

    return Message(
      id: 'sample-${now.millisecondsSinceEpoch}',
      title: '欢迎使用消息盒 Markdown 渲染样例',
      summary: '这条样例消息用于验证离线/未配置 Firebase 状态下的 Markdown 完整渲染效果，涵盖标题、列表、表格、代码块与链接。',
      body: markdownBody,
      sentAt: now,
      receivedAt: now,
      read: false,
    );
  }
}
