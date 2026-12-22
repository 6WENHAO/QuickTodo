# QuickTodo macOS 版

返回 [项目总览](../../README.md)。本目录是 AppKit / Swift 原生客户端。

> 本地构建产物 `QuickTodo.app` 与 `.build/` 不纳入 Git，克隆后请按文末步骤构建。

双击 `QuickTodo.app`。应用常驻菜单栏，不占 Dock。升级时先保存编辑内容、从菜单栏退出旧版，再打开新版。

## 操作

- 鼠标移开后透明收起态只显示最近创建的未完成待办（默认 5 条，只保留标题和进度），不再铺满整个列表。悬停移入后恢复完整列表和操作区，按住空白处可拖动窗口。可在「设置 → 浮窗 → 收起显示条数」调整 1–20 条。
- 「设置 → 浮窗 → 启用浮窗」可完全关闭桌面浮窗；关闭后主窗口不常驻，点击菜单栏图标会从图标下方弹出完整待办窗口。弹窗顶部中央有向图标弯顺衔接的小尖，打开/收起由 Core Animation 驱动，整体从 10% 缩放并淡入淡出（不改内容布局）；再点图标或切到别的应用会自动收起，右键图标仍可打开设置、同步、退出菜单。弹窗里进设置后点返回，会重新回到待办弹窗。
- 待办窗口、图标弹窗和设置页统一为 420×540。设置页内点右上角「返回」回到待办。浮窗页中可关闭「移出后缩成小浮窗」保留原尺寸，或关闭「移出后只显示待办文字」始终显示完整界面。「展开与收起动画」跟随 macOS 的减少动态效果设置。鼠标移入时待办文字先渐隐，消失后展开主界面；缩放时背景透明度和描边颜色同步渐变。
- 输入标题，选择重要程度和截止日期，再按回车或点加号添加。底部可按截止、重要、时间、完成、标签查看。
- 在标题中写 `#标签`（可多个，用空格隔开），会自动给任务打标签并在「标签」视图中按标签分栏；没有标签的归入「未分类」。
- 勾选完成后自动记录完成时间；已完成任务只显示在「完成」视图，不再混入截止、重要、时间、标签或归档分类。完成视图汇总所有已完成项（含已归档），按「今天完成 / 昨天完成 / 日期」收集，并显示每条任务的完成时刻；当天默认展开，更早日期折叠成日期标题，点击可展开/折叠；同时只展开一天，展开某天会自动收起其它日期。
- 点待办标题展开/收起当前任务的「进度列表」：勾选进度项即更新进度，输入框回车可新增进度项，× 删除。每个任务行都会显示「已完成/总数 · 百分比」的进度预览。
- 行尾的归档按钮不再真正删除任务：任务进入「归档」视图，可随时点「恢复」；「归档已完成」也会保留已完成任务。
- 每条待办行的分享按钮会向同步服务端生成 7 天有效的只读链接并复制到剪贴板：只包含任务快照（标题、优先级、截止/完成时间、标签、进度），不含同步用户名，打开后不能修改；需先配置同步服务端。
- 只有点击铅笔按钮才进入任务编辑；回车保存、Esc 取消。取消勾选「截止」可清除日期。编辑时鼠标移开仍保持展开，退出编辑恢复原草稿。
- 点图钉切换置顶。点齿轮或菜单栏「设置…」会在当前主窗口内切换到设置页（不弹新窗口）；右上角「返回」回到待办。外观、列表、同步、浮窗等设置修改立即生效并保存在本机。「部署指南」也在同一个窗口里显示。
- 如果桌面背景复杂，建议不透明度 90–100%，字号 16–18 pt，并打开加粗。归档已完成只是移到「归档」视图，不会丢失任务。

## 数据

待办存储在 `~/Library/Application Support/QuickTodo/tasks.json`。备份时复制该文件即可。偏好设置独立存储，恢复默认设置不会删除待办。

## 同步

首次启动会要求输入用户名；默认同步地址为 https://quicktodo.askhow.top。同步服务端、接口协议与部署方式见 [server/README.md](../../server/README.md)；网页版见 [apps/web/README.md](../web/README.md)。

## 构建与自检

在仓库根目录运行；自检使用内存示例和临时偏好域，不读写实际待办。

    cd apps/macos
    mkdir -p .build/ModuleCache
    sources="Sources/Core.swift Sources/Preferences.swift Sources/RootView.swift Sources/Rows.swift Sources/Settings.swift Sources/SyncManager.swift Sources/ServerGuide.swift"
    swiftc -module-cache-path .build/ModuleCache $sources Tests/main.swift -o .build/check-design && .build/check-design
    swiftc -O -module-cache-path .build/ModuleCache $sources Sources/main.swift -o .build/QuickTodo
    mv .build/QuickTodo QuickTodo.app/Contents/MacOS/QuickTodo
    codesign --force --sign - QuickTodo.app && codesign --verify --strict QuickTodo.app

图标资源由 `Assets/make_icon.py` 生成，`server` 与 `Tests` 的路径均相对本目录。