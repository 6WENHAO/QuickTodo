# QuickTodo · 快速待办

跨平台待办应用：macOS、Windows 与鸿蒙原生客户端、网页版工作台和共享的同步服务端已实现；网页版支持六种视图、搜索、进度清单、自动标签规则与只读分享，每条待办或整个标签都可生成 7 天有效的只读分享链接，也可直接发送给 QuickTodo 好友并按用户名收件箱接收。macOS 设置里的「关于」显示版本号，并支持自动检查更新与一键更新。

📖 **[完整文档站点](https://6wenhao.github.io/QuickTodo/)** · 源码在 [docs/](docs/index.html)

- 产品首页：https://quicktodo.askhow.top/
- 网页版：https://quicktodo.askhow.top/app

## 平台

| 平台 | 状态 | 入口 |
| --- | --- | --- |
| macOS | 已实现（AppKit / Swift） | [apps/macos/README.md](apps/macos/README.md) |
| 网页版 | 已实现（由同步服务提供） | [apps/web/README.md](apps/web/README.md) |
| Windows | 已实现（Avalonia / .NET 9） | [apps/windows/README.md](apps/windows/README.md) |
| iOS | 预留 | [apps/ios/README.md](apps/ios/README.md) |
| Android | 预留 | [apps/android/README.md](apps/android/README.md) |
| 鸿蒙 | 多端工程框架已搭建（API 26，手机/平板/PC/手表 + 桌面/手表卡片，已编译通过，待真机验证） | [apps/harmony/README.md](apps/harmony/README.md) |

各平台共用的同步服务端：[server/README.md](server/README.md)。

## 目录结构

```text
QuickTodo/
├── apps/
│   ├── macos/              # macOS 原生客户端
│   │   ├── Sources/        # Swift 源码
│   │   ├── Tests/          # 自检 harness
│   │   ├── Assets/         # 图标等资源
│   │   └── README.md
│   ├── web/                # 网页版
│   ├── windows/            # Windows 原生客户端（Avalonia / .NET 9）
│   ├── ios/                # iOS 版（预留）
│   ├── android/            # Android 版（预留）
│   └── harmony/            # 鸿蒙版（API 26 三层架构多端工程：common / features / products）
├── server/                 # 同步服务端（Python，共享）
└── README.md
```

`apps/<平台>/` 是各客户端的独立入口，`server/` 是共享后端。

## 快速开始

- macOS：见 [apps/macos/README.md](apps/macos/README.md)。本地构建产物 `QuickTodo.app` 与 `.build/` 不纳入 Git。
- 网页版：启动 `server/sync_server.py` 后打开服务地址；详见 [apps/web/README.md](apps/web/README.md)。
- Windows：当前 1.6.1，见 [apps/windows/README.md](apps/windows/README.md)；全量包：[QuickTodo-1.6.1-win-x64.zip](https://quicktodo.askhow.top/download/QuickTodo-1.6.1-win-x64.zip)。
- 鸿蒙：用 DevEco Studio（API 26 SDK）打开 `apps/harmony/`，配置自动签名后运行 `entry`（手机/平板/PC）或 `wearable`（手表），详见 [apps/harmony/README.md](apps/harmony/README.md)。
- 服务端：在服务器上运行 `cd server && python3 sync_server.py --port 8787`，详见 [server/README.md](server/README.md)。

## 同步与数据

客户端通过 `POST /api/sync` 与服务端同步，按用户名分区，无需令牌；服务端每个用户名一个 JSON 文件。

客户端 macOS 数据在 `~/Library/Application Support/QuickTodo/tasks.json`。服务端默认数据在 `server/data/`，线上当前部署在 `/opt/quicktodo-sync/data/`。