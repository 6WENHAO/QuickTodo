# QuickTodo 同步服务端

返回 [项目总览](../README.md)。Python 标准库实现，桌面版和网页版共用。

## 运行

    cd server
    python3 sync_server.py --port 8787

- 默认监听 `0.0.0.0:8787`，可用 `--host`、`--port` 调整。
- 数据目录默认是 `server/data/`，可用 `--data` 指定。每个用户名一个 JSON 文件：`data/<URL 编码用户名>.json`，内容为 `{"user":"用户名","revision":N,"tasks":[...]}`。分享快照在 `data/shares/<token>.json`。
- 从旧版合并的 `sync-server.json` 首次启动时，会自动拆成按用户文件并把旧文件改名为 `sync-server.json.migrated` 备份。
- 根 `/` 是产品首页 [apps/web/index.html](../apps/web/index.html)；网页版在 `/app`，读取 [apps/web/app.html](../apps/web/app.html)；`/assets/` 提供首页截图。单独复制 `sync_server.py` 到服务器部署时会回退到脚本内嵌的 PAGE。
- 线上目前部署在 `/opt/quicktodo-sync/sync_server.py`，服务名 `quicktodo-sync`，数据在 `/opt/quicktodo-sync/data/`。

## 网页版

根地址 `/` 是产品首页；打开 `http://服务器地址:8787/app` 进入在线版，可用 `?user=用户名` 预填用户名。功能：新增/编辑/完成/归档/恢复任务，管理 `#` 标签、进度清单，按状态筛选排序，修改自动同步到桌面版。

## 接口

- `GET /health` → `{"ok":true,"users":N,"tasks":N}`
- `GET /api/tasks?user=用户名` → `{"tasks":[...],"revision":N}`
- `POST /api/sync`，请求/响应均为 JSON：`{"user":"用户名","tasks":[...]}` → `{"tasks":[...],"revision":N}`
- `POST /api/share`：`{"task":{...},"expiresInDays":7}` → `{"ok":true,"token":"...","path":"/share/<token>","expiresAt":...}`
- `GET /share/<token>`：只读分享页（含「导入到 QuickTodo」按钮）；无效或过期返回 404
- `GET /api/share/<token>`：读取分享快照 JSON：`{"ok":true,"task":{...},"expiresAt":...}`，供客户端导入
- `GET /api/update`：读取同目录 `update.json` 的更新清单；`GET /download/<name>`：下载 `releases/<name>`

服务端按用户名分区，同名用户共享同一份待办，不需要令牌。**用户名不是密码，不要在公网使用敏感口令。**

- 每个任务保存 `updatedAt`，同一任务修改时间较新的版本优先；有变化时 `revision` 加 1。
- 客户端自动同步默认 60 秒，任何界面操作也会触发同步。

## 分享链接

Mac 客户端每条待办行的「更多操作（⋯）」菜单里有「分享链接」，点击后会调用 `POST /api/share`，生成随机 token 的只读链接并复制到剪贴板；默认 7 天有效，`expiresInDays` 可为 1–365 天。链接只包含任务快照（标题、优先级、截止/完成时间、标签、进度），不包含同步用户名；分享页无编辑入口。过期或无效 token 返回 404，过期文件会被清理。

分享页上的「导入到 QuickTodo」按钮调用 `quicktodo://import?link=<分享页 URL>`；页面按浏览器 UA 识别平台并提示对应客户端，macOS、Windows 与鸿蒙版客户端都注册了 `quicktodo://`，由各自 App 读取 `GET /api/share/<token>` 并新建本地待办（可重复导入）。Windows 需至少启动过一次以写入协议注册表。

## 更新源

更新源与 `data/` 同级：

- `update.json`：`{"version":"1.1.0","url":"/download/QuickTodo-1.1.0.zip","sha256":"...","notes":"更新说明"}`
- `releases/QuickTodo-1.1.0.zip`：压缩包内顶层是 `QuickTodo.app`（`ditto -c -k --sequesterRsrc --keepParent QuickTodo.app QuickTodo-1.1.0.zip`）
- `sha256` 用 `shasum -a 256` 计算

macOS 客户端启动后和每 6 小时请求 `GET /api/update`。下载后校验 SHA-256、Bundle ID、版本号与代码签名，再在退出后替换 App 并重启。

## HTTPS / 部署

软件内「设置 → 同步 → 部署指南…」有完整的服务器部署说明和可复制的 `sync_server.py` 脚本。项目也支持 IP、域名及 HTTPS 反向代理地址，HTTP/HTTPS 均已允许。

## 数据备份

复制整个 `data/` 目录即可；每个用户名一个 JSON 文件。客户端本地数据在 `~/Library/Application Support/QuickTodo/tasks.json`。