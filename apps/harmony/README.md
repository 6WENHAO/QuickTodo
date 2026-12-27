# QuickTodo 鸿蒙版（HarmonyOS API 26）

基于 **HarmonyOS API 26（26.0.0，`Release`）** 搭建的多端工程框架，覆盖**手机、平板、电脑（PC/2in1）、智能手表**与**桌面卡片、手表卡片**。

实现原则：**只使用官方推荐 API 与官方组件能力，不自绘模拟系统能力，不把未申请/未验证的能力写成“已支持”**。所有关键接口签名均已对照本机 SDK `26.0.0.105` 的 `.d.ts` 与打包 JSON Schema 核实。

> 当前状态：**已在本机用 DevEco 官方 hvigor（`6.26.9`）编译并通过 `assembleApp` 签名打包**（`build/outputs/default/harmony-default-signed.app`），已在 HUAWEI Pura X Max（API 26）真机安装运行并修复冷启动崩溃。核心业务功能已与 macOS 端对齐；沉浸光感视觉效果、智感握姿传感器表现与卡片点击交互以真机为准。

---

## 1. 设备与 HAP 分发设计

采用官方「一次开发，多端部署」的多 Entry HAP 分发模式，所有模块打入同一个 `.app`，安装时由系统按设备类型分发对应 HAP：

| 模块名 | 工程目录 | 类型 | `deviceTypes` | 职责 |
| --- | --- | --- | --- | --- |
| `entry` | `products/default` | `entry`（HAP） | `phone`, `tablet`, `2in1` | 手机/平板/电脑主界面、桌面卡片、网络同步、握姿感知 |
| `wearable` | `products/wearable` | `entry`（HAP） | `wearable` | 圆屏手表界面（官方弧形组件）、手表矩形/圆形卡片、同步 |
| `todo_feature` | `features/todo` | `har` | `phone`, `tablet`, `2in1` | 截止/重要/时间/完成/标签/归档分组视图、进度子清单、自动标签规则、分享与收件箱、半模态表单、悬浮导航主壳 |
| `common` | `common` | `har` | `phone`, `tablet`, `2in1`, `wearable` | 数据模型、Apple epoch 时间、标签解析与自动规则、ArkData 持久化、同步与分享服务、卡片数据组装、握姿监听封装 |

两个 Entry HAP 均配置 `deliveryWithInstall: true`、`installationFree: false`（普通应用，非元服务）。

### 为什么主界面不用 HDS `HdsTabs` 统一四端？

1. 官方 `UIDesignKit` 的 `HdsTabs` **不支持 Wearable**；手表端我们使用专为圆屏设计的官方 `ArcList` / `ArcListItem` / `ArcButton`，不硬套手机壳。
2. API 26 起，**标准 ArkUI `Tabs`** 原生支持 `barFloatingStyle`，字段 `FloatingTabBarStyle` 内含 `systemMaterial: uiMaterial.ImmersiveMaterial` 与 `adaptToHandedness: boolean`，与 `Navigation` 标题栏 `systemMaterial` 配合即可按官方规范完成悬浮导航 + 沉浸光感，无需引入 HDS 专属材质类型（`hdsMaterial` / `systemMaterialEffect` 与普通 ArkUI 材质类型不通用，网上示例常混抄，切勿混用）。
3. 后续若只为手机/平板/PC 做独立 HDS 定制页，可在该页面所在模块单独引入 `@kit.UIDesignKit`，不影响圆屏手表包。

---

## 2. 三层目录结构

```text
apps/harmony/
├── AppScope/                            # 应用级配置、名称、分层图标
│   └── app.json5                        # bundleName: top.askhow.quicktodo
├── common/                              # 公共能力 HAR（包名 common，入口 Index.ets）
│   └── src/main/ets/
│       ├── model/TodoModels.ets         # TodoItem / TagRule、#标签解析与自动标签规则
│       ├── util/TimeUtil.ets            # Apple epoch 秒转换与递增 updatedAt
│       ├── store/TodoStore.ets          # ArkData 持久化、合并、进度子清单、规则、批量操作、卡片 formId
│       ├── sync/TodoSyncService.ets     # NetworkKit POST /api/sync（60s 周期 + 350ms 防抖）
│       ├── sync/TodoShareService.ets    # /api/share、/api/share/deliver、/api/inbox、/api/settings
│       ├── card/CardHelper.ets          # FormBindingData 组装与活跃卡片 updateForm 刷新
│       └── motion/HoldingHandMonitor.ets# motion 握姿订阅（canIUse + 权限/异常保护）
├── features/todo/                       # 业务特性 HAR（包名 todo_feature）
│   └── src/main/ets/pages/MainShell.ets # 悬浮 Tabs + 沉浸材质 + 分组视图 + 半模态 + 握姿跟随按钮
├── products/
│   ├── default/                         # 默认 Entry HAP（模块名 entry）
│   │   └── src/main/
│   │       ├── module.json5             # 开启 UIMaterial.state、声明卡片 Ability 与权限
│   │       ├── ets/entryability/        # EntryAbility（singleton，处理卡片路由 onCreate/onNewWant）
│   │       ├── ets/entryformability/    # EntryFormAbility
│   │       ├── ets/widget/              # DesktopWidgetCard（纯卡片组件，不跨模块 import）
│   │       └── resources/base/profile/  # main_pages.json、form_config.json
│   └── wearable/                        # 手表 Entry HAP（模块名 wearable）
│       └── src/main/
│           ├── module.json5             # deviceTypes: ["wearable"]，仅声明 INTERNET 权限
│           ├── ets/wearableability/     # WearableAbility
│           ├── ets/wearableformability/ # WearableFormAbility
│           ├── ets/widget/              # WearableRectCard、WearableCircleCard
│           └── resources/base/          # form_config.json 与 4 张穿戴卡片预览 PNG
├── build-profile.json5                  # 三个 SDK 版本均为 26.0.0，runtimeOS: HarmonyOS
├── oh-package.json5                     # modelVersion 6.1.1
└── hvigor/hvigor-config.json5
```

本地 HAR 依赖统一使用 ohpm 官方工作区语法：

```json5
"dependencies": {
  "common": "@module:common",
  "todo_feature": "@module:todo_feature"
}
```

执行 `ohpm install` 后，ohpm 会根据根 `build-profile.json5` 的模块路径，在引用方模块的 `oh_modules/` 下生成指向本地源码的链接，无需联网拉包。跨模块引用统一从各 HAR 根目录 `Index.ets` 导出。

---

## 3. 特性实现与官方规范对照

### 3.1 悬浮导航（悬浮胶囊底栏）

代码位置：`features/todo/src/main/ets/pages/MainShell.ets`。

- 满足官方生效三要素：`.barOverlap(true)`、`.vertical(false)`、`.barPosition(BarPosition.End)`（并显式传 `Tabs({ barPosition: BarPosition.End })`）。
- 使用 API 26 原生 `.barFloatingStyle({ ... })`：
  - `barWidth` 按小/中/大断点配置（字段名 `smallBarWidth` / `mediumBarWidth` / `largeBarWidth`，以 SDK `FloatingTabBarWidth` 为准，单位非百分比）。
  - `barSideMargin: 16`、`barBottomMargin: 12` 避让底部。
  - `adaptToHandedness: true` 开启组件内置智感握姿跟随。
  - `systemMaterial: this.tabMaterial` 挂载沉浸材质（设备支持时），`maskColor: Color.Transparent`、`maskHeight: 0` 去掉与页面底色不符的白色遮罩边。
  - `applyShadow: false` + 半透明 `materialColor`（`qt_mat_card`）让胶囊与页面底色一致。
- 页签使用官方底部标签样式 `BottomTabBarStyle(icon, label)`，符合悬浮栏对页签样式的要求。
- 未额外叠加 `barBackgroundColor` / `barBackgroundBlurStyle` 遮挡材质层；各列表页去掉底部内边距并把 `contentEndOffset` 设为 `0`，待办内容一直延伸到底部、透过悬浮导航可见，不再被提前截断。

### 3.2 沉浸光感（Immersive Material）

- **开启前提**：`targetSdkVersion` 为 `"26.0.0"`；在 `entry` 的 `module.json5` 中声明（仅对 `type: "entry"` 模块生效）：
  ```json5
  "metadata": [{ "name": "ohos.arkui.UIMaterial.state", "value": "enable" }]
  ```
  手表 HAP 同样启用该 metadata（`uiMaterial.ImmersiveMaterial` 与 `isImmersiveMaterialSupported` 自 API 26 起官方支持 Wearable 26.0.0+），系统按穿戴算力自适应材质等级。
- **官方生效范围（务必遵守，避免 `Material inactive: out of scope`）**：除弹窗类组件/接口（Dialog、Toast、Popup、Tips、Menu、半模态转场）与 `Slider`、`Toggle`、`Select` 全页面生效外，其他组件仅在 `Navigation`/`NavDestination` 标题栏或横向底部悬浮 `Tabs` 中生效。**不在生效范围的内容区控件不自行用 `backgroundBlurStyle` + `linearGradient` 等属性拼玻璃效果冒充官方材质**；官方 FAQ 的明确替代方式只有 `backgroundColor` 等通用属性。
- **组件级挂载位置（全部在官方生效范围内）**：
  - 底部悬浮胶囊：`FloatingTabBarStyle.systemMaterial`（`tabMaterial`，API 26 横向底部悬浮 `Tabs` 属于官方生效范围）。
  - 待办页标题栏：按官方典型场景《沉浸光感典型场景—搜索框标题栏》，待办 Tab 用内层 `Navigation(this.todoStack)`，通过 `.title({ builder: TodoTitleBar, height }, { barStyle: BarStyle.STACK, scrollEffectOptions: { scrollEffectType: ScrollEffectType.GRADUAL_BLUR } })` 把 **搜索框 `Search.systemMaterial`（`searchMaterial`）与「截止 / 重要 / 时间」`Button.systemMaterial`（`filterMaterial` / 选中态 `selectedMaterial()`，按当前深浅×强调色取 `matBrand`）放进 Navigation 标题栏**，处于官方生效范围，使用真实 `uiMaterial.ImmersiveMaterial`；列表用 `.contentStartOffset(todoTitleHeight)` 避让标题栏，滚动时内容从材质下方透出并渐变模糊。
  - 其余三个 Tab 同样各自用内层 `Navigation` 承载标题栏材质（`barStyle: STACK` + `GRADUAL_BLUR`，列表 `contentStartOffset` 避让）：
    - 标签 Tab：标题「按标签浏览」+「清除筛选」+ 横向 `Scroll` 标签 chip 放进 `TagsTitleBar`，chip 挂 `filterMaterial` / 选中态 `selectedMaterial()`；标题高度随有无标签动态变化。
    - 完成 Tab：「已完成 / 已归档」分段按钮放进 `DoneTitleBar`，挂 `filterMaterial` / 选中态 `selectedMaterial()`。
    - 我的 Tab：`SettingsTitleBar` 把「我的」标题 + 统计摘要做成一块材质卡片（`titleCardMaterial`）。
  - 设置二级页（`NavDestination`）：`title(text, { systemMaterial: pageTitleMaterial })` 让标题栏本体带官方材质；「同步与账号」页的 `Toggle` 挂 `toggleMaterial`（`Toggle` 属官方全页面生效组件）。
  - 半模态（`bindSheet` 添加/编辑待办、分享）：`SheetOptions.systemMaterial` 传入 `sheetMaterial`（`ULTRA_THICK`），Sheet 内容根节点背景置为 `Color.Transparent`，由半模态背板承载材质。
  - 主壳外层 `Navigation(this.navStack).hideTitleBar(true)` 继续承载设置项二级页。
- **材质显示注意**：官方 FAQ 明确材质层级位于 `backgroundColor` 之下，不透明背景色会遮挡材质；所有挂了 `systemMaterial` 的控件在材质可用时都把 `backgroundColor` 置为 `Color.Transparent`，不支持时回退为原来的纯色。
- **内容区其余控件**：任务卡、分组标题、设置入口卡、待办/完成页底部操作按钮、悬浮「+」、半模态内表单控件等位于官方生效范围之外，按官方 FAQ 一律只使用纯 `backgroundColor`（`qt_brand` / `qt_surface` / `qt_surface_alt`），不挂 `systemMaterial`，也不再自造模糊、高光渐变、描边光晕。手表端没有 `Navigation` 标题栏/底部 `Tabs`，仅设置页 `Toggle` 挂官方材质。
- **材质资源色**（`materialColor` 必须为半透明，传不透明色会遮挡材质）：`qt_mat_search`、`qt_mat_control`、`qt_mat_brand`、`qt_mat_card`，均提供 base / dark 两套。
- **待办列表性能**：
  - `TodoPanel` 改用 `LazyForEach` + `TodoRowSource implements IDataSource`，把分组标题与任务行扁平化，只构建屏幕内可见行；
  - 点击「截止 / 重要 / 时间」只调用 `rebuildTodoSections()` 重建待办区并刷新数据源，不再重算标签、已完成、已归档分组；
  - 分组折叠、任务展开通过 `syncTodoRows()` 局部刷新；任务卡去掉每行无效的 `systemMaterial` 后，真机切换响应明显加快。
- **材质参数**（`uiMaterial.ImmersiveMaterial`）：
  - 仅底部悬浮胶囊与待办页标题栏控件保留材质实例：半透明 `qt_mat_*`、`interactive: true`、`lightEffect` 光感反馈、`applyShadow: false` 避免白边；关闭交互形变/光感反馈的设备由系统自适应。
  - 选中态强调色材质按「深浅 × 强调色」预生成 8 个实例（`accentMaterials` 惰性构建，`materialColor: qtTheme(d, a).matBrand`），由 `selectedMaterial()` 按 `darkMode`/`accent` 取用，切换主题时无需重建。
  - 材质实例缓存在组件字段中复用，不在每次 `build()` 新建。
- **算力与开关判断**：运行时通过 `uiMaterial.isImmersiveMaterialSupported()` 判断是否支持组件级材质；不强行指定 `MaterialLevel.EXQUISITE`，材质实例缓存在组件字段中复用，不在每次 `build()` 新建。
- 官方语义备忘：单独关闭某组件材质用 `.systemMaterial(uiMaterial.Material.empty)`；传 `undefined` 是恢复默认而非关闭。

### 3.3 智感握姿

采用两条官方路径，职责分开：

1. **底栏跟手**：`Tabs` 原生 `adaptToHandedness: true`，由组件内部完成跟随交互手切换位置，业务侧无需自造姿态轮询。
2. **自定义「+」按钮与状态展示**：`common/.../HoldingHandMonitor.ets` 封装：
   - `motion.on('holdingHandChanged', callback)` / `motion.off('holdingHandChanged', callback)`，使用同一回调引用，且只在订阅成功（`subscribed === true`）后退订，避免未订阅先 `off` 抛错。
   - 声明 `ohos.permission.DETECT_GESTURE`（`normal` / `system_grant`，声明即授权，无需动态弹窗）。手表 HAP 不订阅 motion，**不申请该权限**。
   - 能力保护：调用前执行 `canIUse('SystemCapability.MultimodalAwareness.Motion')`，并对 `on`/`off` 捕获 `BusinessError`（如 `201` 权限、`801` 设备不支持、`31500001~31500003` 服务/订阅异常）。
   - 枚举精确匹配：`LEFT_HAND_HELD`、`RIGHT_HAND_HELD`、`BOTH_HANDS_HELD`、`NOT_HELD`；`UNKNOWN_STATUS` 枚举值为 `16`，绝不能用数值区间判断。

**官方设备边界（已核对 SDK `device-define` 与能力清单）**：`SystemCapability.MultimodalAwareness.Motion` 目前仅出现在 **phone.json** 中。因此：

- 自定义 `motion` 订阅在平板/PC 上会走 `canIUse` 回退分支，在“我的”页如实显示「当前设备不支持智感握姿能力」，不伪造状态。
- 编译时出现的 `The system capacity of this api 'motion' is not supported on all devices` 属于多设备编译提示（WARN 非错误），运行时已有 `canIUse` 与 `try/catch` 双重保护。
- 真机触发条件需满足官方要求：系统“设置-系统”中开启「智感握姿」、亮屏解锁、五指自然握持且掌心接触、保护壳厚度 ≤3mm、不戴厚手套、屏幕朝向用户且不接触桌面等物体。

### 3.4 服务卡片（Form Kit）

| 卡片 | 所在 HAP / Ability | 尺寸与形状 | 预览图 / 默认卡 |
| --- | --- | --- | --- |
| 桌面待办卡片 `DesktopWidgetCard` | `entry` / `EntryFormAbility` | `supportShapes: ["rect"]`，`1*2`、`2*2`（默认）、`2*4`、`4*4`；`supportDeviceTypes: ["phone", "tablet", "2in1"]` | `isDefault: true`（全工程唯一） |
| 手表矩形卡片 `WearableRectCard` | `wearable` / `WearableFormAbility` | `supportShapes: ["rect"]`，`2*2`（默认）、`2*3`、`3*3`（穿戴专属规格）；`supportDeviceTypes: ["wearable"]` | 3 张 `previewImages` 与尺寸一一对应；`isDefault: false` |
| 手表圆形卡片 `WearableCircleCard` | `wearable` / `WearableFormAbility` | `supportShapes: ["circle"]`，`1*1`（圆形/一宫格）；`supportDeviceTypes: ["wearable"]` | 1 张圆形 `previewImages`；`isDefault: false` |

关键合规点：

- **尺寸严格按官方设备关系表**：桌面卡片未包含 `1*1`（官方表中 `1*1` 在 Phone/Tablet 仅用于锁屏、PC 不支持）；手表未包含 `2*4`、`4*4`、`6*4`（穿戴不支持）；未使用 API 26.1.0 才新增的 `2*1`、`4*2`。上架建议保留小尺寸 `2*2`，已配置。
- **`previewImages`**：官方说明当前仅智能穿戴卡片使用且穿戴卡片必须配置，因此桌面卡片不配 `previewImages`，穿戴卡片按 `supportDimensions` 顺序一一配齐（PNG 资源已生成在各自 HAP `resources/base/media/`）。
- **卡片名称与五元组**：`name` 为固定英文字符串不引用 `$string`，`displayName`/`description` 引用字符串资源；升级时不要随意改动卡片五元组（`bundleName`、`moduleName`、`abilityName`、`formName`、`formDimension`），否则系统会删除已添加的旧卡片。
- **默认卡数量**：全应用仅一张 `isDefault: true`（官方要求上架只允许一张默认卡片）。
- **刷新方式**：官方推荐的 `let localStorage = new LocalStorage()` + `@Entry(localStorage)` + `@LocalStorageProp`（不同卡片文件各自独立变量并带 `export {}` 避免脚本作用域重名）。没有直接用 `@State` 等待外部刷新。
- **数据通道与权限最小化**：
  - 卡片 UI 文件不 import 任何跨模块 HAR 或子组件，仅消费 `FormBindingData` 中的扁平字段（`dim`、`t0`~`t11`、`p0`~`p11`）。
  - **只读展示、点卡进应用**：卡片只列出未完成项（过滤 `done` 与 `archived`，按重要度/截止时间排序），不显示统计头部、进度条或「还差几个待办」等汇总文案，没有勾选/按钮（不再通过 `message` 回写 `toggle`）。整张卡片绑定官方 `postCardAction(this, { action: 'router', bundleName: 'top.askhow.quicktodo', moduleName: 'entry', abilityName: 'EntryAbility' })`，点击拉起 `EntryAbility` 进入应用；手表卡片同样保留 `router → moduleName:'wearable' / WearableAbility`。
  - **尽量多排**：去掉头部后紧凑排版——桌面卡片 `1*2` 显示 2 条、`2*2`/`2*4` 显示 6 条、`4*4` 显示 12 条；手表矩形卡 `2*2` 显示 4 条、`2*3` 显示 5 条、`3*3` 显示 8 条；圆形卡显示 5 条；无未完成项时居中显示「暂无待办」。条数与尺寸分支在卡片 `build()` 中逐条对齐，避免固定行数在 `2*3`/`3*3` 上底部空一条或半行被裁。
  - **尺寸记录自愈**：`CardHelper.dimName()` 覆盖 `1*2 / 2*2 / 2*4 / 4*4 / 1*1 / 6*4 / 2*3 / 3*3`；`refreshForm(context, formId)` 先经 `formProvider.getPublishedRunningFormInfoById(formId)` 读取 `RunningFormInfo.dimension`，若与本地缓存的 `TodoStore.formDim` 不一致则回写自愈后再组装数据，读取失败才回退缓存尺寸；`WearableFormAbility.dimensionToString` 补齐 `1*1 / 6*4 / 2*3 / 3*3`；`WearableAbility` 的 `onWindowStageCreate` 与 `onForeground` 会调用 `CardHelper.refreshAllForms()` 触发旧卡片自愈刷新。
  - **不使用 `call` 动作**：`call` 需要 `ohos.permission.KEEP_BACKGROUND_RUNNING` 且受 singleton 限制，卡片不采用；卡片也不使用手势。
  - 定时刷新：`updateEnabled: true` + `updateDuration: 1`（单位 30 分钟，系统允许的最高刷新频率即 30 分钟；未叠加冲突的定点刷新字段）。App 内增删改查与手动同步也会主动刷新所有已记录 `formId`。
  - `router` 动作拉起 `UIAbility` 的兼容处理（`launchType: "singleton"`，`onCreate`/`onNewWant` 解析参数）留在 `EntryAbility` 中，供旧版本卡片或后续入口复用。
- **设备支持边界**：
  - Form Kit 支持 Phone、Tablet、PC/2in1、TV、Wearable（智能手表）；**部分轻量级穿戴设备（如部分轻智能表）不支持 Form Kit**。
  - 锁屏卡片需 `renderingMode: singleColor` 或 `autoColor` 及锁屏开放能力/签名，本框架桌面与穿戴卡片默认均为桌面/穿戴用的 `fullColor`，未冒称已开通锁屏能力。

### 3.5 手表圆屏界面

`products/wearable/src/main/ets/pages/Index.ets`：

- **尺寸基准**：WATCH 5 等圆屏为 `466×466 px = 233×233 vp`，所有行高、字号按 vp 精算（行高 32~46vp、正文 12vp），不再用 68~88vp 的大尺寸把任务挤出屏幕。
- **官方圆屏组件**：`ArcList`、`ArcListItem`（`autoScale(true)` 滚动缩放）、`ArcButton`（`ArcButtonPosition.BOTTOM_EDGE`；样式改为 `ArcButtonStyleMode.CUSTOM` + 半透明深蓝 `ColorMetrics.rgba(84,112,204,0.56)` + `backgroundBlurStyle(BlurStyle.Thin)`，与页面毛玻璃卡片统一、不再用高饱和纯蓝；`fadingEdge(true)` 边缘柔和淡出）。
- **表冠焦点适配（按官方 FAQ《智能表表冠旋转事件无响应问题定位》）**：表冠事件只发给获焦组件，且 `if/else` 条件切换、输入框获焦、Stack 覆盖都会导致失焦。四个视图的 `ArcList` 分别设置唯一 `.id('wearArcList_<mode>')` + `.focusable(true)` + `.focusOnTouch(true)` + `.defaultFocus(true)` + `.digitalCrownSensitivity(CrownSensitivity.HIGH)`，在 `onAppear` 与 `switchMode()` 中调用 `getFocusController().requestFocus(...)` 主动归还焦点。
- **防误触与已完成视图**：
  - 点击待办不再直接 `toggleDone`，也不用弹窗卡片：整屏 `backdropBlur(26)` 把背景虚化并轻压暗（`#33000000`），直接在其上显示标题、待办文字与半透明「取消 / 标记完成」胶囊按钮，按返回键或点空白处取消；确认后才标记完成，随后底部出现 6 秒「撤销」胶囊。
  - **左滑操作**：`TaskRow` 通过 `swipeAction({ end: { builder: TaskSwipeActions } })` 左滑露出半透明胶囊按钮——「完成 / 恢复」、「归档」（已完成项不显示）、「删除」（`#CCD94A52`）。删除不弹 SystemDialog，而是在 `pendingDelete !== null` 时优先渲染整屏 `DeleteOverlay`（同一 `backdropBlur(26)` +「删除待办？」+ 取消/删除），返回键先清 `pendingDelete`，确认后调用 `removeLocal` 并提示「已删除」。
  - 首页首屏只放标题与今日待办；「✓ 已完成」与「⚙ 设置」两个简洁胶囊入口**并排放在列表最上方**、初始视图之外（无副标题，只有图标+文字；初始 `initialIndex` 跳过它们），一进来看不到，**向下轻滑**即可看到；「已完成」页按完成时间倒序展示，点击可确认恢复。
- **设置快速入口**：首页向下轻滑到顶部即可看到「⚙ 设置」（不再用左滑进设置，避免与左滑操作菜单冲突；首页 `PanGesture` 已移除）。
- **视觉与材质**：深靛蓝渐变底色 + 两处柔光光晕取代纯黑；卡片采用半透明线性渐变 + 细高光边框 + `backgroundBlurStyle(BlurStyle.Thin)`（官方推荐的内容区替代方案）；设置页 `Toggle` 挂 `uiMaterial.ImmersiveMaterial`（全页面生效）。
- **入口与同步**：首页默认自动同步（`aboutToAppear` + 本地变更防抖 + 周期同步），不再放手动同步按钮；设置页提供服务器地址、用户名、自动同步开关与「立即同步」。添加页不用 `ArcList`，用固定 `Column` 将返回/保存、输入框、优先级整体上移到首屏可见位置；与手机端共用 `common` 的 `TodoStore` / `TodoSyncService`，`WearableAbility.onForeground` 启动周期同步。
- **顶部标题与首屏留白（模拟器实测）**：`ArcList` 默认把 `initialIndex:0` 的列表项放在圆屏正中，顶部会空出近 40% 屏高。首页把「QuickTodo」标题放在顶部红框弧区，并按其上方顶部入口项来前移 `initialIndex`（`>=2` 条待办取 3，否则取 2），标题下方紧接待办；「✓ 已完成 / ⚙ 设置」并排项位于标题上方、初始不可见，向下轻滑露出；已完成页取 1。设置等二级页把返回按钮水平居中置顶、页面小字标题放在返回按钮正下方（`initialIndex:1` + 紧凑表单，避免顶部裁切）。首页首屏可见标题 + 3 条待办。

---

## 4. 业务与同步对齐情况

### 4.1 与 macOS 端对齐的功能

主界面四个悬浮页签按 macOS 的分组能力做厚，避免重复堆叠筛选 chip：

| 页签 | 对应 macOS 视图 | 能力 |
| --- | --- | --- |
| 待办 | 截止 / 重要 / 时间 | 顶部三视图切换；截止按「已逾期/今天/本周内/更晚/无截止」、重要按高/中/低、时间按创建时间分组；分组标题可折叠并显示数量；支持标题与标签搜索 |
| 标签 | 标签 | 按标签分组展示（含「未分类」），每组可折叠、带「分享」按钮；顶部 `#标签` 可点击聚焦单标签筛选 |
| 完成 | 完成 / 归档 | 已完成按完成日期分组（今天/昨天/具体日期），默认展开今天（当天无已完成时展开最近一天），**同时只展开一天**，点开另一天会自动收起原来的；支持「归档已完成」「清除已完成」两步确认；已归档按归档时间展示 |
| 我的 | 设置与协作 | 入口列表（外观与主题、同步与账号、分享收件箱、自动标签规则、空间化与说明），点击后进入独立二级页分别设置，不再把全部表单堆在一页 |

- **进度子清单**：点击任务标题或进度文字展开子步骤，支持勾选、添加、删除，标题行显示 `进度 x/y · pct%`，随同步协议一起传输。
- **只读分享与收件箱**：任务行**左滑**菜单与标签分组标题的「分享」可生成 7 天只读链接（`POST /api/share`），半模态内复制链接或发送给好友（`POST /api/share/deliver`）；「我的」页读取收件箱（`GET /api/inbox`），导入时拉取快照并新建本地待办、保留进度与标签，然后移除收件箱条目（`POST /api/inbox/dismiss`）。
- **浏览器分享页一键导入（`quicktodo://` 深链）**：`products/default/src/main/module.json5` 的 `EntryAbility` 增加 `skills`：`actions: ["ohos.want.action.viewData"]`、`entities: ["entity.system.browsable"]`、`uris: [{ scheme: "quicktodo" }]`，与 macOS / Windows 共用同一个 `quicktodo://import?link=<分享页 URL>` 链接格式。`EntryAbility.onCreate` / `onNewWant` 从 `want.uri`（或 `want.parameters.link`）解析 `link` 并写入 `AppStorage` 的 `shareImportLink` 与自增 `shareImportSeq`；`MainShell` 通过 `@StorageLink('shareImportSeq') @Watch(...)` 响应（冷启动与热启动都覆盖），解析分享页 URL 得到服务端 origin 与 `/share/<token>`，调用 `GET /api/share/<token>` 导入并弹 `showAlertDialog` 提示，按导入内容自动切到待办或完成页。`Tabs` 增加 `TabsController`，`switchTab()` 同时更新 `currentTab` 并调用 `controller.changeIndex()`，保证卡片路由 / 深链 / 加号入口的编程式切页真正生效。
  - **分享快照格式**：与 macOS / Windows / 服务端统一使用展示文本字段——`title`、`done`、`importance`（「高/中/低」）、`deadline`（`yyyy-MM-dd` 或 `null`）、`deadlineOverdue`、`completedAt`（`yyyy-MM-dd HH:mm` 或 `null`）、`tags`、`progress: [{ title, done }]`。`TodoShareService` 创建分享时把本地 `TodoItem` 转成该格式，读取快照时再转回本地数字 Apple epoch 与 0/1/2 优先级（截止取当天 23:59），因此鸿蒙生成的分享在 macOS / Windows 上也能正确显示与导入，其他端的分享导入鸿蒙后日期、优先级、完成时间也保持一致。
- **左滑操作代替内联按钮**：任务条目不再在卡片内放「编辑 / 分享 / 归档 / 删除」与优先级按钮（此前小方块按钮在截图里像右下角圆点，也不好点）。`TaskListItem` 用官方 `ListItem.swipeAction({ end: { builder: TaskSwipeActions }, edgeEffect: SwipeEdgeEffect.Spring })`，左滑操作区与卡片同底色、同高度并向右圆角，左侧额外铺 14vp 补到卡片圆角背后，整体保持一张卡片的轮廓；四项「编辑、分享、归档 / 恢复、删除」以内嵌分隔线分段（删除红字），不是独立按钮；删除走 `getUIContext().showAlertDialog(...)` 二次确认（替代已废弃的 `AlertDialog.show`）。
- **列表底部留白**：待办 / 标签 / 完成 / 已归档 / 我的页签的列表统一 `.contentEndOffset(LIST_END_SPACE)`（160vp），滚到底时把这段空间拉出来，最后一条待办可完整露出在悬浮导航栏与「+」按钮上方，不再被遮挡。
- **添加/编辑**：统一走官方 `bindSheet` 半模态，点击右下角跟手「+」添加，任务行左滑「编辑」回填；优先级仍可通过左滑「编辑」或原有勾选交互调整。
  - **弹窗尺寸与关闭**：添加/编辑半模态用 `SheetSize.FIT_CONTENT` 紧贴内容高度，标题由 `SheetOptions.title` 交给系统标题栏（「添加待办 / 编辑待办」），不再在内容里重复标题，也不留顶部空档；内容压缩为「内容（66vp）+ 优先级 + 截止 + 快捷选项 + 标签 + 按钮」的紧凑单列；`bindSheet` 用独立状态 `showSheet` 控制显隐，关闭时先置 `showSheet = false`、保留 `sheetKind` 内容 400ms 等收起动画结束再清理，修复点「确定」后不消失或短暂空白的问题；关闭按钮、返回键、点击遮罩与保存成功都走同一路径。
  - **截止时间**：日期内部统一存 Apple epoch 秒（当天 23:59:00）；新建默认今天，编辑保留原截止日期（原任务无截止时也默认今天）。日期行右侧只留 `sys.symbol.chevron_right` 箭头（不写「选择滚轮」字样），点击整行直接弹出官方 `getUIContext().showDatePickerDialog(...)` 年/月/日滚轮（范围前后一年到未来五年），确认后回填；下方提供与 macOS 一致的快捷选项 **无 / 今天 / 明天 / 一周**（`+7` 天），当前日期命中的选项高亮。
  - **已完成分组手风琴**：`expandedDoneKey` 记录当前展开的日期分组（默认 `done:今天完成`，无今天分组时展开第一个分组），`isCollapsed()` 对 `done:` 前缀只认该 key；点击其他日期标题会切换展开对象，点击当前日期则收起，不再使用通用的多选 `collapsedKeys`。

### 4.3 主题与配色（对齐 macOS）

- **色板口径**：`common/src/main/ets/theme/QtTheme.ets` 按 `apps/macos/Sources/Preferences.swift` 定义 `QtPalette` 与 `qtTheme(dark, accent)`，手机/平板/PC 的 `color.json`（base/dark）同步为同一组颜色：浅色 `背景 #F3F7F6 / 卡片 #FFFFFF / 正文 #112529 / 次要 #52646A`，深色 `#182124 / #253135 / #F7FAFA / #BCCACC`。
- **强调色 4 款**：青绿、蓝、紫、橙——浅色 `#007469 / #225DBD / #6946BC / #AD490F`，深色 `#64E1C7 / #92BFFF / #C7ACFF / #FFAC72`；按钮文字用 `onBrand`（浅色 `#FFFFFF`，深色 `#10201F` 保证对比度）；低优先级用 macOS 的 `.systemBlue` 语义色 `lowPriority`。
- **主题模式**：跟随系统 / 浅色 / 深色三档。`EntryAbility.onCreate` 读取 `resourceManager.getConfigurationSync().colorMode` 写入 `AppStorage` 的 `qtSystemDark`，并初始化 `qtAccent` 与 `qtDark`；`onConfigurationUpdate` 在「跟随系统」时联动 `qtDark`。切换时通过 `applicationContext.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT / DARK / NOT_SET)` 让系统资源与状态栏图标一起切换，并用 `window.setWindowSystemBarProperties({ statusBarColor, navigationBarColor, statusBarContentColor, navigationBarContentColor })` 同步状态栏/导航栏底色，随后 300ms 再覆盖一次避免切换瞬时残留黑色。
- **跨组件共享**：`@StorageLink('qtDark')`、`@StorageLink('qtAccent')` 供 `MainShell` 与 `SyncSettingsPage`、`TodoFormSheet`、`ShareSheet` 共享；各组件 `pal(): QtPalette` 取当前色板，深色/强调色切换即时生效，无需重启。外观偏好通过 `TodoStore.getThemeMode() / getAccent() / saveAppearance(themeMode, accent)` 持久化。
- **外观与主题页**：`MainShell` 的 `AppearancePage()`（二级页 `NavDestination`，设置入口「外观与主题」）提供主题三选一、强调色四色块（选中态用 `pal().brand` 描边）、实时预览卡（勾选框、标题、高优先级/标签/今天、主次按钮）与沉浸材质说明。

### 4.2 数据协议

与 `apps/windows` 及 `server/sync_server.py` 保持一致：

- **字段**：`id`、`title`、`deadline`、`importance`（0 高 / 1 中 / 2 低）、`done`、`createdAt`、`tags`、`completedAt`、`progress`、`archived`、`archivedAt`、`updatedAt`。
- **时间基准**：Apple epoch 秒（`2001-01-01` 起算），换算关系为 **Apple = Unix − `978307200`**，渲染时 `Unix = Apple + 978307200`；`updatedAt` 保留毫秒小数并保证同秒单调递增。旧版鸿蒙实现曾误用 `Unix + offset` 存储（约偏到 2088 年），`TimeUtil.repairLegacyApple()` 在 `normalizeTodo()` 载入/合并任务时把超过 2045 年的旧时间戳一次性减去 `2×offset` 修正为真实 Apple 值，保证与 macOS/服务端一致。
- **输入解析**：标题中 `#标签` 自动拆出并去尾部中英文标点（与桌面端规则一致）。
- **同步协议**：`POST {baseUrl}/api/sync`，请求 `{ "user": 用户名, "tasks": [...] }`，响应取 `tasks` 与 `revision`。HTTP 请求使用 API 26 推荐的 `http.HttpRequestOptions.body`（而非旧 `extraData`）、15 秒连接/读取超时、每次请求后 `httpRequest.destroy()`。
- **合并规则**：同 `id` 时 `remote.updatedAt >= local.updatedAt` 采用远端版本；远端新增 `id` 加入本地；远端没有的 `id` 不据此删除本地。未使用 `call` 或后台长驻任务，周期同步在 `UIAbility.onForeground` 启动、`onBackground` 停止（60 秒周期，本地修改后 350ms 防抖触发）。
- **本地存储**：`preferences.getPreferencesSync(context.getApplicationContext(), { name: 'quicktodo_store_v1' })` 存于应用级上下文，主界面 Ability、卡片 `FormExtensionAbility` 共享同一数据源；每次写入后 `flush()` 持久化并捕获异常。
- **默认服务器**：`https://quicktodo.askhow.top`，可在应用「我的」页修改并点「立即同步」。用户名按服务端约定是分区标识而非密码。

**已知协议边界（与桌面端相同）**：本同步协议没有「删除墓碑」字段，客户端「删除」仅移除本机记录；若服务端仍保留该任务，下一次同步合并会把它拉回本地。若后续需要跨端同步删除，需服务端先扩展墓碑字段（如 `deletedAt`），届时各端一起升级合并规则，不在客户端私自伪造删除语义。

---

## 5. 关于“支持鸿蒙所有特性”的说明与后续扩展位

没有任何框架能在一开始不加区分地“铺满全部鸿蒙特性”——部分能力依赖特定硬件算力、特定设备形态，或需要 AGC 后台申请开放能力/上架审核（如互动卡片、锁屏卡片、背板透明卡片 `transparencyEnabled` 等）。本工程遵循官方「按需集成、系统兜底」的原则，已经打好可扩展的分层骨架，后续接入位置如下：

- **新硬件/空间能力**：在 `common` 中封装官方 Kit 接口（加 `canIUse` 检查与权限声明），在 `features/` 下新建业务 HAR 或由对应设备的 Entry HAP 消费。
- **HDS 系列组件（`HdsNavigation`/`HdsTabs`/`MiniBar`）**：仅建议用于 `entry`（phone/tablet/2in1）单独定制的页面，并严格使用 `hdsMaterial` 材质参数；不与穿戴模块耦合。
- **AGC 依赖型卡片能力**：锁屏卡片、互动卡片、背板透明卡片需在拿到对应 AGC 能力授权后再开启对应字段，代码中已按官方默认安全值配置。
- **跨设备协同**：多 HAP 已按设备拆分，后续可在 `common` 增加分布式数据管理/跨端协同 Kit 接入，不需要推翻 UI 壳结构。

---

## 6. 打开、签名、构建与真机验证

### 6.1 DevEco Studio 打开（推荐）

1. 使用 **DevEco Studio 6.1.1 / API 26 SDK**（本机实测 DevEco 安装目录下 SDK 版本 `26.0.0.105 Release`、hvigor `6.26.9`）打开 `apps/harmony/` 目录。
2. 首次打开若提示安装/同步依赖，让 DevEco 执行 ohpm 同步（或在终端运行 `ohpm install`），会自动建立 `@module:` 本地链接。
3. 配置自动签名：
   - 打开 **File → Project Structure → Signing Configs**，勾选 **Automatically generate signature** 并登录华为开发者账号。
   - DevEco 会自动生成 `app.signingConfigs`。请确认 `app.products[0]` 中也存在 `"signingConfig": "default"`（指向刚生成的同名条目；若 DevEco 只生成了 `signingConfigs` 而没补引用，需手动补上这一行，否则只会打出未签名包）。
   - 由于本工程含两个不同 `deviceTypes` 的 Entry HAP，若手动配置签名 Profile，需保证签名 Profile 包含目标调试设备（自动签名通常会自动处理）。**切勿把别人项目的证书、`.p12`、密钥口令提交进仓库**（`.gitignore` 已忽略证书与 `local.properties`）。
4. 运行：
   - 手机 / 平板 / 电脑模拟器或真机：选择运行 `entry` 模块（产品 `default`）。
   - 手表模拟器或真机：连接对应目标后运行 `wearable` 模块。
5. 添加卡片验证：
   - 手机/平板/PC：长按桌面应用图标 → 服务卡片 → 选择「待办速览」（支持 4 种尺寸）；卡片只读展示未完成待办，**点击卡片任意位置**通过 `postCardAction router` 拉起 `EntryAbility` 进入应用（不支持在桌面勾选或操作单个条目）。
   - 手表：在手表桌面/卡片管理中查找「腕上待办」（矩形）与「待办概览」（圆形）；矩形卡 `2*2` 显示 4 条、`2*3` 显示 5 条、`3*3` 显示 8 条，点击同样拉起 `WearableAbility`。若曾添加过旧版卡片，启动手表应用后会按真实卡片尺寸自动刷新修正条数。

### 6.2 命令行构建（Git Bash 示例）

本机 DevEco 路径为 `D:\Program Files\DevEco Studio`（按你本机安装路径调整）：

```bash
cd "E:/AI_SPACE/quicktodo/apps/harmony"

export DEVECO_SDK_HOME='D:\Program Files\DevEco Studio\sdk'
export NODE_HOME='D:\Program Files\DevEco Studio\tools\node'
export PATH="/d/Program Files/DevEco Studio/tools/node:$PATH"

# 1. 安装/链接本地 HAR 依赖（@module: 语法）
"$NODE_HOME/node.exe" "D:\Program Files\DevEco Studio\tools\ohpm\bin\pm-cli.js" install

# 2. 构建两个 HAP 并打包为同一个 .app
"$NODE_HOME/node.exe" "D:\Program Files\DevEco Studio\tools\hvigor\bin\hvigorw.js" \
  --mode project -p product=default -p buildMode=debug clean assembleApp --no-daemon
```

PowerShell 对应写法：将 `export` 换成 `$env:DEVECO_SDK_HOME = '...'`、`$env:NODE_HOME = '...'`，并用 `&` 调用 `node.exe`。

构建产物（未签名状态下文件名带 `-unsigned`）：

- 默认 HAP：`products/default/build/default/outputs/default/entry-default-unsigned.hap`
- 手表 HAP：`products/wearable/build/default/outputs/default/wearable-default-unsigned.hap`
- 整包 App：`build/outputs/default/harmony-default-unsigned.app`

只想单独编译某一模块可加 `--mode module -p module=entry@default assembleHap`（或 `wearable@default`）。未配置签名时 `SignHap`/`SignApp` 步骤仅打印 `No signingConfig found for product default` 提示并跳过，属正常行为。

### 6.3 调试注意事项

- **沉浸光感与握姿必须真机验证**：模拟器可运行代码逻辑，但光感材质渲染效果、算力档位表现与握姿传感器数据以真机为准。
- **卡片不支持断点调试与 Hot Reload**，卡片内也不支持 `setTimeout`。修改卡片代码后需重新安装/编译卡片或使用 DevEco 卡片预览能力；排查逻辑可查看 `hilog` 日志（Tag：`EntryFormAbility`、`WearableFormAbility`、`CardHelper`、`TodoStore`）。

---

## 7. 官方资料索引

- 配置 ArkTS 卡片（字段、`previewImages`、`supportShapes`、尺寸与设备支持表）：https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-ui-widget-configuration
- 沉浸光感最佳实践（生效范围、功耗与组件约束）：https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-spatiality-immersive
- 开启沉浸光感（`ohos.arkui.UIMaterial.state`、`targetSdkVersion` 要求）：https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-immersive-light-sense-enable
- 多模态感知 / 智感握姿（`motion` 握持手监听）：https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/motion-guidelines
- HDS 悬浮页签样式对照（供后续单独定制 HDS 页参考）：https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/ui-design-hds-tabs-bar-floating
- 本机 SDK 类型声明（最权威签名依据）：`sdk/default/openharmony/ets/component/tabs.d.ts`、`navigation.d.ts`、`api/@ohos.arkui.uiMaterial.d.ts`、`api/@ohos.multimodalAwareness.motion.d.ts`、`api/@ohos.app.form.formInfo.d.ts`。
