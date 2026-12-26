# QuickTodo Windows 版

返回 [项目总览](../../README.md)。本目录是 Windows 客户端：**Avalonia 原生 UI**（.NET 9，跨平台渲染，无 WebView）。

> 按 mac 版 1.6.0 的布局、配色、字号与交互逐项移植：同一套 420×540 的待办界面、左上角勾标与剩余计数、
> 圆角输入区（重要程度 / 截止日期分段）、分组列表、展开的进度清单、六种视图、设置 6 个标签页、
> 悬停收起 / 展开浮窗、菜单栏（Windows 为系统托盘）图标弹窗。不加载网页版工作台。

## 构建与发布

要求：Windows 10/11 x64、[.NET 9 SDK](https://dotnet.microsoft.com/download/dotnet/9.0)。
macOS 上可开发联调（`dotnet run`）与交叉发布，不需要 Windows。

~~~powershell
cd apps\windows
powershell -ExecutionPolicy Bypass -File build.ps1
~~~

产物：`apps\windows\dist\`（**文件夹式**自包含发布：QuickTodo.exe + 全部 dll + .NET 运行时，约 100MB）。
.NET 9 运行时不在 Windows 预装，所以全量包自带。

~~~powershell
# 全量包（自包含文件夹）→ zip
dotnet publish src/QuickTodo.Windows -c Release -r win-x64 --self-contained true -p:DebugType=none -o dist\full
# app 层文件清单（框架依赖发布，用来挑出「更新包」要带的文件）
dotnet publish src/QuickTodo.Windows -c Release -r win-x64 --self-contained false -p:DebugType=none -o dist\applist
~~~

发布 3 个产物：`QuickTodo-1.6.1-win-x64.zip`（全量，含 .NET 运行时，约 43MB）、
`QuickTodo-1.6.1-win-x64-update.zip`（更新包，只含 app 层 32 个文件，约 10MB）、
`update.json` 里 `windows` / `windowsSha256` / `windowsVersion` / `windowsUpdate` / `windowsUpdateSha256` / `windowsUpdateSize`。

### Windows 1.6.1 修复

- 修复托盘图标注册与显示（RegisterWindowMessageW、图标回退、TaskbarCreated 重建）。
- 设置页保持展开；关闭后同步悬停状态，切换模式立即生效。
- 改变窗口尺寸时不再跳动；弹窗锚定托盘图标；修正 DPI / 工作区定位。
- 移除折叠态滚动条和内容切换后的旧指针状态。
- 修复深色主题文字 / 输入可读性，以及关闭设置时焦点输入导致的崩溃。
- 开关圆钮居中；悬停加入防抖；折叠 / 展开改为单层淡入并同步背景透明度。

## Windows 分层更新（1.4.3 起）

- **全量包**（`windows`，~43MB，含 .NET 9 运行时）只在首次安装时下载。
- **更新包**（`windowsUpdate`，~10MB）只含 app 层文件：`QuickTodo.exe` / `QuickTodo.dll` / deps / runtimeconfig
  + Avalonia / Skia 等 NuGet 库（34 个文件），**不含 .NET 运行时**（184 个运行时文件留在安装目录里不动）。
- 流程（设置 → 关于 → 检查更新… → 一键更新）：下载 `windowsUpdate` → SHA-256 校验 → 解压到 %TEMP% →
  启动 PowerShell 脚本 → 等当前进程退出 → 用更新包覆盖安装目录 app 文件 → 重启 QuickTodo.exe。
- 失败时会在安装目录写 `update-error.log`；单文件安装（1.4.0 及更早）不支持分层更新，会提示去官网下全量包。
- 生成更新包：全量 publish（`--self-contained true`）与框架依赖 publish（`--self-contained false`）各跑一次，
  取后者 34 个文件名，从全量输出里按同名复制打包（内容用 self-contained 版本，其中 deps/runtimeconfig 是自包含格式）。
- 启动诊断：`%APPDATA%\QuickTodo\startup.log`（Diag.Log 逐段写 prefs → window → tray → startup complete）；
  未捕获异常会写日志并弹 Win32 MessageBox。

## 行为（对齐 mac 版）

- **浮窗**（默认）：右上角无边框圆角面板，420×540。鼠标移出后按设置收起 —— 只显示最近 N 条未完成待办的
  标题 + 进度（`收起条数` 默认 5），窗口会按内容缩成小浮窗；鼠标移入恢复完整界面。可在「设置 → 浮窗」关闭
  「移出后缩成小浮窗」「移出后只显示待办文字」「展开与收起动画」。
- **关闭浮窗后**：点托盘图标从图标下方弹出带尖角的待办窗口（12pt 箭头 + 由 10% 缩放/淡入的打开动画，
  再点或切走自动收起）——这就是 mac 版「点菜单栏图标弹窗」的对应行为。
- **托盘图标**：右键菜单 = 显示/隐藏浮窗、设置…、立即同步、总在最前、清除已完成、检查更新…、退出快速待办。
- **悬浮在输入区**：「我的待办」+ 剩余计数 + 图钉（总在最前）+ 齿轮（设置）。回车添加，标题里 `#标签` 自动归类。
- **六种视图**：截止（已逾期 / 今天 / 本周内 / 更晚 / 无截止）、重要程度（高/中/低）、时间、完成
  （按完成日期分组，今天完成默认展开，手风琴折叠；含已归档完成项）、标签（含未分类）、归档。
- **任务行**：圆形勾选、标题（点击展开进度）、重要程度色块、日期 / 完成时刻、标签、进度 `进度 2/3 · 67%`、
  ⋯ 菜单（编辑 / 分享链接 / 归档 | 恢复）。
- **进度清单**：展开后可勾选、添加（回车）、删除。
- **编辑**：⋯ → 编辑 → 输入框进入编辑态（标题带 #标签、重要程度、截止日期可改），回车保存、Esc 取消。
- **自动标签规则**：设置 → 标签：录入 标签 + 多个匹配词（逗号分隔，不区分大小写）+ 匹配字段（标题/进度步骤）。
  保存后应用到现有待办，之后新增/编辑/加步骤时自动补标签。规则走 `/api/settings` 随用户名同步（updatedAt 后写胜）。
- **分享**：⋯ → 分享链接 → `POST /api/share`（7 天只读，无用户名）→ 链接写入剪贴板并弹窗；
  弹窗可「发送给好友…」（已保存好友按钮或输入用户名 + 保存为好友）→ `POST /api/share/deliver`；
  顶栏「收件箱」可查看收到的分享、导入或忽略。
  分享页「导入到 QuickTodo」→ `quicktodo://import?link=…` → 读 `/api/share/<token>` 重建待办（保留标题、重要程度、
  截止、标签、进度、完成状态）。标签视图的每个标签组标题右侧有「分享」按钮，可把该标签下全部未完成待办打包成
  `{"kind":"tag","tag":"工作","tasks":[…]}` 分享；分享页可一次「导入整个标签到 QuickTodo」。
- **设置**（同一窗口内切换，顶部 6 标签 + 预览卡）：外观（主题/强调色/字号/加粗/紧凑）、待办默认值与显示、
  浮窗、同步（地址/用户名/自动同步/间隔/立即同步/部署指南）、标签规则、关于（版本/文档/GitHub/检查更新）。
- **同步**：`POST /api/sync` 全量合并（updatedAt 比较），`/api/settings` 拉取标签规则；启动后 30 秒开始
  6 小时一次静默更新检查（/api/update）；发现新版本 → 一键更新（下载 app 层更新包，覆盖后重启）。
- **数据**：`%APPDATA%\QuickTodo\tasks.json`（与 mac 的 Apple epoch 秒一致）、`preferences.json`（本机偏好）。
  时间字段仍是 Apple epoch 秒（2001-01-01 起算）。

## Windows 集成

- 单实例：命名管道 + Mutex；再次启动或快捷方式调用只把已有窗口唤到前面（或转发 `quicktodo://` 深链）。
- 协议注册：首次启动写 HKCU\Software\Classes\quicktodo（免管理员），分享页按钮可唤起。
- 托盘：Win32 `Shell_NotifyIcon`（隐藏窗口 + WndProc，无 WinForms 依赖）。
- DPI：Avalonia 按系统缩放自动处理。
- 启动日志：`%APPDATA%\QuickTodo\startup.log`；`QuickTodo.exe --diagnose` 会写 diagnose.txt 并弹出版本/路径信息。

## 开发（macOS 上）

~~~bash
cd apps/windows/src/QuickTodo.Windows
dotnet build -c Debug
dotnet run -c Debug            # 会在 macOS 打开同样的窗口（无托盘）
~~~

dev 隔离：非 Windows 上数据目录自动用 `QuickTodo-dev`，不会读写 mac 客户端的数据。
开发用环境变量：

- `QT_DEV_FORCE_CHROME=1` 强制展开界面（截图用）
- `QT_DEV_POS=center` 窗口居中（避开 mac 浮窗）
- `QT_DEV_USER=name` 预填同步用户名（**别用真实线上用户名**）
- `QT_DEV_OPEN=settings` 启动后直接打开设置；`QT_DEV_TAB=0..5` 直接选设置标签页

## 与 mac 版的差异

- Windows 的"总在最前"用窗口 Topmost；mac 用 NSPanel level。
- 任务行的 3 个按钮用矢量图形（SVG path）重画了 SF Symbols（勾、齿轮、图钉、+、⋯、×）。
- 「部署指南…」目前是简版弹窗（说明 + 文档链接），未把完整的 ServerGuide 页面迁过来。
- 自动更新只做「提示新版本 + 官网下载」，不做自替换（update.json 的 url 是 macOS 的 zip）。
- 无 macOS 专属的菜单栏样式与 Dock 隐藏逻辑（Windows 用托盘）。
