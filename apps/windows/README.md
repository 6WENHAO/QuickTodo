# QuickTodo Windows 版

返回 [项目总览](../../README.md)。本目录是 Windows 客户端：WinForms 宿主 + WebView2 承载网页工作台（.NET 9）。

> 状态：**已实现（源码）**。构建请在 Windows 上进行（见文末）；macOS / Linux 上可用
> `dotnet build -p:EnableWindowsTargeting=true` 做编译自检。

## 实现思路

UI 完整复用网页工作台 [apps/web/app.html](../web/app.html)（单一来源，不维护第二套界面，六种视图、进度清单、
标签、分享、同步等能力与 mac 版/网页版天然一致）；C# 宿主负责网页版做不到的桌面能力：

- 系统托盘图标 + 待办弹窗（对齐 mac 版菜单栏弹窗）
- `quicktodo://` 协议注册与分享导入（对齐 mac 版 deep link）
- 本地反向代理：工作台的 `/api/*` 与 `/share/*` 先打到 127.0.0.1 本地服务，再转发到设置里配置的同步服务端
- 单实例、开机启动、更新检查、窗口位置记忆

`app.html` 里有一段带标记的「桌面客户端桥接」代码（`桌面客户端桥接（开始/结束）` 注释之间），
只响应宿主的 postMessage 与 `__qtShareBase` 注入；普通网页环境下完全不会触发，对网页版零影响。

## 任务栏 / 托盘行为（mac 式弹窗）

- **左键点托盘图标**：弹出 / 收起待办窗口，默认位置在任务栏通知区域上方；位置和大小会被记住。
- **右键托盘图标**：显示/隐藏待办、设置…、检查更新…、退出。
- **窗口点 ×**：不退出，收进托盘（对齐 mac 常驻菜单栏）；退出走托盘右键菜单。
- **窗口失去焦点自动收起**：默认开启，可在设置里关闭（对齐 mac「切到别的应用会自动收起」）。
- **窗口打开时任务栏有图标**：点击最小化 / 还原（Windows 标准行为）；收起后入口是托盘图标。
- **再次双击快捷方式或 exe**：把已有窗口唤到前面（单实例，命令经命名管道转发）。
- **分享页「导入到 QuickTodo」**：通过 `quicktodo://import?link=…` 唤起本客户端，弹出窗口并自动导入（同一链接可重复导入，与 mac 版一致）。
- Windows 11 若托盘图标被折叠，先点右下角「显示隐藏的图标」箭头。

## 功能对齐 mac 版清单

| 功能 | 状态 |
| --- | --- |
| 六种视图（截止 / 重要 / 时间 / 完成 / 标签 / 归档）及分组 | ✓ 复用网页工作台 |
| 新增、编辑（标题 / 标签 / 重要程度 / 截止日期）、完成 / 取消完成、归档 / 恢复、归档已完成 | ✓ |
| 进度清单（展开、勾选、添加、删除、进度预览） | ✓ |
| `#标签` 自动归类、未分类、标签筛选 | ✓ |
| 只读分享链接（7 天有效、不含用户名）与复制 | ✓ 链接使用真实服务端地址 |
| 分享页导入（`quicktodo://import?link=…`） | ✓ 首次启动自动注册协议 |
| 自动保存 `/api/sync`、20 秒轮询刷新 | ✓ |
| 同步服务端地址可配置（默认 https://quicktodo.askhow.top） | ✓ 设置窗口 |
| 检查更新（`/api/update`，启动后 + 每 6 小时） | ✓ 版本提示与气泡提醒 |
| 开机启动 | ✓ |
| 深色外观 / 桌面浮窗（macOS 专属形态） | 未实现 |
| 自动替换式自更新 | 未实现（Windows 安装包由官网手动下载） |

## 数据与同步

- 与 mac / 网页版同一同步服务端、同一用户名即同一份清单；用户名在窗口内登录一次即被记住
  （WebView2 用户数据目录持久化）。
- 时间字段为 **Apple epoch 秒**（2001-01-01 起算），与服务端 `updatedAt` 合并规则一致。
- 服务端没有删除任务 API，本客户端同样不提供删除（用「归档」代替）。

## 本地文件

- 设置：`%LOCALAPPDATA%\QuickTodo\settings.json`
- WebView2 用户数据（含用户名记忆）：`%LOCALAPPDATA%\QuickTodo\WebView2`
- 本地服务端口：18798–18807 自动选取可用端口，只绑定 127.0.0.1

## 构建（在 Windows 上）

要求：Windows 10/11、[.NET 9 SDK](https://dotnet.microsoft.com/download/dotnet/9.0)。
WebView2 Runtime 在 Win10/11 通常已预装；若缺失，客户端启动时会提示安装地址。

~~~powershell
cd apps\windows
powershell -ExecutionPolicy Bypass -File build.ps1
~~~

产物在 `apps\windows\dist\QuickTodo.exe`（默认自包含，目标机器无需安装 .NET）。

- 依赖框架构建（体积小，目标机器需 .NET 9 Desktop Runtime）：`build.ps1 -RuntimeFramework`
- ARM 设备：`build.ps1 -Runtime win-arm64`

## 编译自检（任意系统）

~~~bash
cd apps/windows/src/QuickTodo.Windows
dotnet build -p:EnableWindowsTargeting=true
~~~

本地服务的代理逻辑不依赖 WinForms，可在任意系统起临时控制台链接 `MiniHttpServer.cs` 做接口自测。

## 图标

`src/QuickTodo.Windows/Resources/AppIcon.ico` 由 `tools/make_windows_icon.py` 从 macOS 版同一张
1024px 母版（`apps/macos/Assets/QuickTodo-1024.png`）生成，保证双端图标一致（需要 Pillow）：

~~~bash
python3 apps/windows/tools/make_windows_icon.py
~~~
