# 消息盒 (messages_box)

一款基于 **Flutter + FCM 轻量通知 + TypeScript 后端** 的 Android Markdown 推送阅读应用。

FCM 仅推送包含标题、纯文本摘要和 `messageId` 的轻量通知，不携带完整 Markdown 正文（彻底避开 FCM 4KB 负载限制）；完整 Markdown 正文与历史消息列表由 TypeScript 后端 HTTP API 提供，客户端拉取并缓存至本地 SQLite（WAL 模式）后渲染，断网重开仍可离线阅读。

---

## 功能特性

- **轻量通知 + 按需拉正文**：FCM 推送 `notification + data`（仅元数据），后台系统托盘原生高送达展示，前台通过 `flutter_local_notifications` 弹出本地通知。
- **离线缓存与增量同步**：本地 SQLite 开启 WAL 模式，列表接口仅增量更新元数据，不覆盖已缓存的正文与已读状态。
- **完整 Markdown 渲染**：基于 `flutter_markdown_plus`，支持标题、任务列表、宽表格横向滚动、等宽代码块（适配浅色/深色模式）、网络图片占位与外链系统浏览器打开。
- **无配置降级模式**：公开源码未包含 Firebase 凭据时仍可正常编译 Release APK，支持设置页面动态填写后端地址/Token 或插入内置样例消息调试 Markdown 渲染。
- **TypeScript 后端服务与队列调度**：基于 Bun + Hono + `bun:sqlite` + `firebase-admin`，提供只读客户端 API、文件锁防并发的 `.md` 队列发送器及 systemd 定时单元模板。

---

## 整体架构

```text
[服务端]
  pending/*.md (systemd timer / CLI / POST /api/messages)
     │
     ▼  提取标题与纯文本摘要 → 完整 Markdown 存入 SQLite (WAL)
  firebase-admin ──▶ FCM (topic: broadcast)
                     轻量通知: { title, body: summary, data: { messageId, sentAt, ... } }

[Android 客户端]
  ├── 点击通知 (后台 getInitialMessage / onMessageOpenedApp；前台本地通知响应)
  │      └─ 跳转详情页 → 若本地无正文则请求 GET /api/messages/:id 并缓存渲染
  └── 打开首页 / 切回前台 / 下拉刷新
         └─ 请求 GET /api/messages 增量同步元数据列表
```

---

## 截图占位

| 消息列表 | Markdown 详情 | 设置与调试 |
| --- | --- | --- |
| *(待补充)* | *(待补充)* | *(待补充)* |

---

## 快速开始

### 1. Firebase 凭据准备

1. 在 [Firebase Console](https://console.firebase.google.com/) 创建项目并添加 Android 应用：
   - **Android 包名**：`com.add2ws.messagesbox`（注意无下划线）
   - 下载客户端配置并保存为 `android/app/google-services.json`（参考 `android/app/google-services.json.example`）。
2. 在 **项目设置 → 服务账号** 中生成新的私钥：
   - 保存为 `server/serviceAccountKey.json`（参考 `server/serviceAccountKey.json.example`）。

> 以上两个凭据文件均已加入 `.gitignore`，切勿提交至版本库。

---

### 2. 部署 TypeScript 后端 (`server/`)

后端使用 [Bun](https://bun.sh/) 运行，自带 `bun:sqlite`。

#### 本地安装与测试

```bash
cd server
bun install
cp .env.example .env
# 编辑 .env，设置 API_TOKEN、ADMIN_TOKEN 等配置

bun run typecheck
bun test
```

#### CLI 手动与队列发布

```bash
# 使用 --dry-run 预览（不入库、不发送网络请求、不移动队列文件）
bun run src/cli.ts --body-file /path/to/note.md --dry-run
bun run src/cli.ts --queue --dry-run

# 正式发布
bun run src/cli.ts --body-file /path/to/note.md
bun run src/cli.ts --token <device_fcm_token> --body-file /path/to/note.md
bun run src/cli.ts --queue
```

- 队列扫描 `PENDING_DIR` 下按自然顺序排列的首个 `.md` 文件，发送成功后移入 `SENT_DIR`（同名自动带时间戳前缀防覆盖）；空文件或非法 UTF-8 等永久错误移入 `FAILED_DIR`；网络/5xx 临时错误保留在 `PENDING_DIR` 等待下次重试。

#### systemd 服务与 Nginx 反代

```bash
# 安装 systemd unit 并启动常驻 HTTP 服务（可选 --enable-timer 开启整点定时队列推送）
sudo ./server/systemd/install.sh --interval hourly --enable-server
# 如需同时启用定时队列发送：
# sudo ./server/systemd/install.sh --interval hourly --enable-server --enable-timer
```

环境变量读取 `/etc/messages-box-server.env`。如需调整定时周期，可通过 `install.sh --interval ...` 重新生成 `.timer` 或使用 `systemctl edit messages-box-sender.timer` 配置 drop-in。

公网建议通过 Nginx HTTPS 反向代理暴露只读客户端接口（参考脱敏模板 `server/nginx/messages-box.conf.example`），并在反代层屏蔽公网 `POST /api/messages`。

---

### 3. 构建 Android 客户端

#### 降级模式构建（无需 `google-services.json`）

```bash
flutter pub get
flutter analyze
flutter test

# 可通过 --dart-define 预置默认后端 API 地址
flutter build apk --release --dart-define=API_BASE_URL=https://msgbox.example.com
```

构建产物位于 `build/app/outputs/flutter-apk/app-release.apk`。

#### 正式签名与 Firebase 全功能构建

1. 将真实 `google-services.json` 放入 `android/app/google-services.json`（Gradle 检测到文件存在时自动应用 `com.google.gms.google-services` 插件）。
2. 如需长期覆盖升级保留本地数据库，可配置 `android/key.properties`（`storeFile`、`storePassword`、`keyAlias`、`keyPassword`）；未提供时自动回退 debug 签名。
3. 执行 `flutter build apk --release --dart-define=API_BASE_URL=https://your-api-domain`。

#### APK 安装与配置

1. 安装构建得到的 Release APK。
2. 打开 App 进入 **设置**：
   - 若构建时未注入 `API_BASE_URL`，填写后端 HTTPS 地址并填入服务端配置的 `API_TOKEN`。
   - 点击 **测试连接** 验证 `/health` 与 `/api/messages` 鉴权通过。
   - 若暂未配置 Firebase，可点击 **插入样例 Markdown** 验证离线渲染效果。

---

## 已知限制

- Android 系统下若用户手动对应用执行「强行停止」，在下次用户主动打开应用前，系统会拦截所有后台广播与 FCM 消息（Android 平台限制）；重新打开 App 后首页会自动从后端 API 补齐期间错过的所有消息。
- Android 13 及以上设备需要授予 `POST_NOTIFICATIONS` 通知权限才能在状态栏弹窗；拒绝授权仍可在应用内手动或自动下拉同步阅读消息。
- 详情页中的 Markdown 网络图片依赖设备网络连通性，加载失败时显示占位提示而不阻塞正文阅读。
