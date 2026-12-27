import { uiMaterial, window } from '@kit.ArkUI';
import { ConfigurationConstant } from '@kit.AbilityKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { resourceManager } from '@kit.LocalizationKit';
import {
  APPLE_EPOCH_OFFSET,
  CardHelper,
  HoldingHandMonitor,
  InboxItem,
  ProgressStep,
  QT_ACCENT_NAMES,
  QT_THEME_NAMES,
  QtPalette,
  ShareResult,
  ShareSnapshot,
  RemoteTagRules,
  TagRule,
  TodoItem,
  TodoItemWire,
  TodoShareService,
  TodoStats,
  TodoStore,
  TodoSyncService,
  DeadlineInfo,
  deadlineInfo,
  makeTagRuleId,
  normalizeTodo,
  qtAccentColor,
  qtTheme,
  shareSnapshotToWires,
  todayLabel
} from 'common';

interface SectionSpec {
  key: string;
  title: string;
  items: TodoItem[];
  shareTag: string;
}

interface SettingRouteParam {
  key: string;
}

/** 列表底部留白，让最后一条待办能滚到悬浮导航与「+」按钮上方，滚到底时把这段空间拉出来。 */
const LIST_END_SPACE: number = 160;

interface ShareImportTarget {
  baseUrl: string;
  token: string;
}

/** 从分享页 URL（https://host/share/<token>）解析出服务端地址与分享 token。 */
function parseShareImportTarget(link: string): ShareImportTarget | null {
  const s: string = link.trim();
  const lower: string = s.toLowerCase();
  let prefix: string = '';
  if (lower.startsWith('https://')) {
    prefix = s.substring(0, 8);
  } else if (lower.startsWith('http://')) {
    prefix = s.substring(0, 7);
  } else {
    return null;
  }
  const rest: string = s.substring(prefix.length);
  const slash: number = rest.indexOf('/');
  if (slash <= 0) {
    return null;
  }
  const baseUrl: string = prefix + rest.substring(0, slash);
  let path: string = rest.substring(slash);
  const q: number = path.indexOf('?');
  if (q >= 0) {
    path = path.substring(0, q);
  }
  const hash: number = path.indexOf('#');
  if (hash >= 0) {
    path = path.substring(0, hash);
  }
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  const marker: string = '/share/';
  const idx: number = path.lastIndexOf(marker);
  if (idx < 0) {
    return null;
  }
  const token: string = path.substring(idx + marker.length);
  if (token.length === 0 || token.indexOf('/') >= 0) {
    return null;
  }
  const target: ShareImportTarget = { baseUrl: baseUrl, token: token };
  return target;
}

/** Flattened row for the todo tab so LazyForEach only builds visible rows (fast view switching). */
interface TodoRow {
  key: string;
  kind: number; // 0 = section header, 1 = task
  sectionKey: string;
  title: string;
  count: number;
  item: TodoItem | null;
  shareTag: string;
}

class TodoRowSource implements IDataSource {
  private listeners: DataChangeListener[] = [];
  private rows: TodoRow[] = [];

  totalCount(): number {
    return this.rows.length;
  }

  getData(index: number): TodoRow {
    return this.rows[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx: number = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }

  setRows(rows: TodoRow[]): void {
    this.rows = rows;
    this.listeners.forEach((listener: DataChangeListener) => {
      listener.onDataReloaded();
    });
  }
}

@Component
struct SyncSettingsPage {
  url: string = '';
  username: string = '';
  autoSync: boolean = true;
  statusText: string = '';
  syncing: boolean = false;
  materialSupported: boolean = false;
  onSave: (url: string, username: string, autoSync: boolean) => void = () => {};
  onSyncNow: () => void = () => {};

  @State urlValue: string = '';
  @State userValue: string = '';
  @State autoValue: boolean = true;
  @StorageLink('qtDark') darkMode: boolean = false;
  @StorageLink('qtAccent') accent: number = 0;

  private pal(): QtPalette {
    return qtTheme(this.darkMode, this.accent);
  }

  // Official scene "Toggle 沉浸光感": Toggle is in the full-page effective scope.
  private readonly toggleMaterial: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial({
    style: uiMaterial.ImmersiveStyle.THIN,
    materialColor: $r('app.color.qt_mat_card'),
    interactive: true,
    applyShadow: false,
    lightEffect: { color: '#40FFFFFF' }
  });

  aboutToAppear(): void {
    this.urlValue = this.url;
    this.userValue = this.username;
    this.autoValue = this.autoSync;
  }

  private save(): void {
    this.onSave(this.urlValue.trim(), this.userValue.trim(), this.autoValue);
  }

  build() {
    List() {
      ListItem() {
        Column({ space: 14 }) {
          Text('服务器地址')
          .fontSize(13)
          .fontColor($r('app.color.qt_sub'))
          .width('100%')
        TextInput({ placeholder: 'https://quicktodo.askhow.top', text: this.urlValue })
          .width('100%')
          .height(44)
          .backgroundColor($r('app.color.qt_surface'))
          .onChange((v: string) => {
            this.urlValue = v;
          })

        Text('用户名')
          .fontSize(13)
          .fontColor($r('app.color.qt_sub'))
          .width('100%')
        TextInput({ placeholder: '与桌面端/手表端保持一致', text: this.userValue })
          .width('100%')
          .height(44)
          .backgroundColor($r('app.color.qt_surface'))
          .onChange((v: string) => {
            this.userValue = v;
          })
        Text('用户名用于区分各自的待办，不是密码；留空将无法同步。')
          .fontSize(11)
          .fontColor($r('app.color.qt_sub'))
          .width('100%')

        Row() {
          Column({ space: 2 }) {
            Text('自动同步')
              .fontSize(14)
              .fontColor($r('app.color.qt_text'))
            Text('本地修改后 350ms 防抖上传，前台每 60 秒拉取')
              .fontSize(11)
              .fontColor($r('app.color.qt_sub'))
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.autoValue })
            .selectedColor(this.pal().brand)
            .systemMaterial(this.materialSupported ? this.toggleMaterial : undefined)
            .onChange((on: boolean) => {
              this.autoValue = on;
              this.save();
            })
        }
        .width('100%')
        .padding(12)
        .backgroundColor($r('app.color.qt_surface'))
        .borderRadius(12)

        Row({ space: 10 }) {
          Button('保存设置')
            .height(42)
            .layoutWeight(1)
            .backgroundColor($r('app.color.qt_surface_alt'))
            .fontColor($r('app.color.qt_text'))
            .onClick(() => {
              this.save();
              this.statusText = '设置已保存';
            })
          Button(this.syncing ? '同步中…' : '立即同步')
            .height(42)
            .layoutWeight(1)
            .backgroundColor(this.pal().brand)
            .enabled(!this.syncing)
            .onClick(() => {
              this.save();
              this.onSyncNow();
            })
        }
        .width('100%')

        if (this.statusText.length > 0) {
          Text(this.statusText)
            .fontSize(13)
            .fontColor($r('app.color.qt_sub'))
            .width('100%')
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 96 })
      }
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .backgroundColor($r('app.color.qt_bg'))
  }
}

function parseTags(text: string): string[] {
  return text
    .trim()
    .split(/\s+/)
    .map((s: string) => s.startsWith('#') ? s.slice(1) : s)
    .filter((s: string) => s.length > 0);
}

/** Deadline is stored at end of the chosen day (23:59), matching the macOS day-level deadline. */
function appleDeadlineForDate(d: Date): number {
  return new Date(d.getFullYear(), d.getMonth(), d.getDate(), 23, 59, 0).getTime() / 1000 - APPLE_EPOCH_OFFSET;
}

function todayDeadlineApple(): number {
  return appleDeadlineForDate(new Date());
}

function deadlineDayOffset(apple: number, nowAppleTime: number): number {
  const d: Date = new Date(Math.round((apple + APPLE_EPOCH_OFFSET) * 1000));
  const n: Date = new Date(Math.round((nowAppleTime + APPLE_EPOCH_OFFSET) * 1000));
  const sd: number = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  const sn: number = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime();
  return Math.round((sd - sn) / 86400000);
}

function deadlineDateLabel(apple: number | null): string {
  if (apple === null || apple <= 0) {
    return '未设置';
  }
  const d: Date = new Date(Math.round((apple + APPLE_EPOCH_OFFSET) * 1000));
  const weeks: string[] = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
  return `${d.getFullYear()}年${d.getMonth() + 1}月${d.getDate()}日 ${weeks[d.getDay()]}`;
}

function importanceLabel(value: number): string {
  if (value === 0) {
    return '高';
  }
  if (value === 1) {
    return '中';
  }
  return '低';
}

function importanceColor(value: number, lowColor: string): ResourceColor {
  if (value === 0) {
    return $r('app.color.qt_danger');
  }
  if (value === 1) {
    return $r('app.color.qt_warn');
  }
  return lowColor;
}

function importanceBg(value: number): Resource {
  if (value === 0) {
    return $r('app.color.qt_danger_soft');
  }
  return $r('app.color.qt_surface_alt');
}

function dayStart(ms: number): number {
  const d: Date = new Date(ms);
  return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
}

function completionDayLabel(apple: number | null, nowAppleTime: number): string {
  if (apple === null || apple <= 0) {
    return '未记录完成时间';
  }
  const ms: number = Math.round((apple + APPLE_EPOCH_OFFSET) * 1000);
  const nowMs: number = Math.round((nowAppleTime + APPLE_EPOCH_OFFSET) * 1000);
  const dd: number = dayStart(ms);
  const now: Date = new Date(nowMs);
  const today: number = dayStart(nowMs);
  const yesterday: number = dayStart(new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1).getTime());
  if (dd === today) {
    return '今天完成';
  }
  if (dd === yesterday) {
    return '昨天完成';
  }
  const d: Date = new Date(ms);
  const weeks: string[] = ['日', '一', '二', '三', '四', '五', '六'];
  return `${d.getMonth() + 1}月${d.getDate()}日 周${weeks[d.getDay()]}完成`;
}

@Component
struct TodoFormSheet {
  taskId: string = '';
  onClose: () => void = () => {};
  @State formTitle: string = '';
  @State formImportance: number = 1;
  @State formDeadline: number | null = null;
  @State formTags: string = '';
  @State errorText: string = '';
  @StorageLink('qtDark') darkMode: boolean = false;
  @StorageLink('qtAccent') accent: number = 0;

  private pal(): QtPalette {
    return qtTheme(this.darkMode, this.accent);
  }

  aboutToAppear(): void {
    if (this.taskId.length === 0) {
      // New task defaults to today, matching the macOS quick deadline default.
      this.formDeadline = todayDeadlineApple();
      return;
    }
    const item: TodoItem | null = TodoStore.getInstance().getTask(this.taskId);
    if (item !== null) {
      this.formTitle = item.title;
      this.formImportance = item.importance;
      this.formDeadline = item.deadline !== null && item.deadline > 0 ? item.deadline : todayDeadlineApple();
      this.formTags = item.tags.join(' ');
    } else {
      this.errorText = '任务不存在或已被删除';
    }
  }

  private setQuickDeadline(offset: number): void {
    if (offset < 0) {
      this.formDeadline = null;
      return;
    }
    const n: Date = new Date();
    this.formDeadline = appleDeadlineForDate(new Date(n.getFullYear(), n.getMonth(), n.getDate() + offset));
  }

  private quickSelected(offset: number): boolean {
    if (offset < 0) {
      return this.formDeadline === null || this.formDeadline <= 0;
    }
    if (this.formDeadline === null || this.formDeadline <= 0) {
      return false;
    }
    const nowAppleTime: number = Date.now() / 1000 - APPLE_EPOCH_OFFSET;
    return deadlineDayOffset(this.formDeadline, nowAppleTime) === offset;
  }

  private openDeadlinePicker(): void {
    const now: Date = new Date();
    const selectedMs: number = this.formDeadline !== null && this.formDeadline > 0
      ? Math.round((this.formDeadline + APPLE_EPOCH_OFFSET) * 1000)
      : now.getTime();
    // Official wheel date picker dialog (DatePickerDialog); the sheet stays open underneath.
    this.getUIContext().showDatePickerDialog({
      start: new Date(now.getFullYear() - 1, 0, 1),
      end: new Date(now.getFullYear() + 5, 11, 31),
      selected: new Date(selectedMs),
      onDateAccept: (value: Date) => {
        this.formDeadline = appleDeadlineForDate(value);
      }
    });
  }

  private save(): void {
    const title: string = this.formTitle.trim();
    if (title.length === 0) {
      this.errorText = '请输入待办内容';
      return;
    }
    const deadline: number | null = this.formDeadline;
    const tags: string[] = parseTags(this.formTags);
    const store: TodoStore = TodoStore.getInstance();
    const ok: boolean = this.taskId.length > 0
      ? store.updateTask(this.taskId, title, this.formImportance, deadline, tags)
      : store.addTask(title, this.formImportance, deadline, tags);
    if (ok) {
      this.onClose();
    } else {
      this.errorText = '保存失败，请重试';
    }
  }

  @Builder
  private FieldLabel(text: string) {
    Text(text).fontSize(13).fontColor($r('app.color.qt_sub')).width(52)
  }

  build() {
    Scroll() {
      Column({ space: 10 }) {
        Column({ space: 5 }) {
        Text('内容').fontSize(12).fontColor($r('app.color.qt_sub'))
        TextArea({ text: this.formTitle, placeholder: '待办内容，支持 #标签' })
          .width('100%')
          .height(66)
          .fontSize(15)
          .borderRadius(12)
          .backgroundColor($r('app.color.qt_surface'))
          .onChange((v: string) => {
            this.formTitle = v;
          })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      Row({ space: 8 }) {
        this.FieldLabel('优先级')
        Row({ space: 6 }) {
          ForEach(['高', '中', '低'], (label: string, idx: number) => {
            Button(label)
              .fontSize(13)
              .height(32)
              .layoutWeight(1)
              .backgroundColor(this.formImportance === idx ? this.pal().brand : $r('app.color.qt_surface'))
              .fontColor(this.formImportance === idx ? this.pal().onBrand : $r('app.color.qt_text'))
              .onClick(() => {
                this.formImportance = idx;
              })
          }, (label: string) => label)
        }
        .layoutWeight(1)
      }
      .width('100%')

      Row({ space: 8 }) {
        this.FieldLabel('截止')
        Row() {
          Text(deadlineDateLabel(this.formDeadline))
            .fontSize(14)
            .fontColor(this.formDeadline !== null ? $r('app.color.qt_text') : $r('app.color.qt_sub'))
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(18)
            .fontColor([$r('app.color.qt_sub')])
        }
        .height(36)
        .layoutWeight(1)
        .padding({ left: 12, right: 10 })
        .borderRadius(10)
        .backgroundColor($r('app.color.qt_surface'))
        .onClick(() => this.openDeadlinePicker())
      }
      .width('100%')

      Row({ space: 6 }) {
        ForEach([-1, 0, 1, 7], (offset: number) => {
          Text(offset < 0 ? '无' : (offset === 0 ? '今天' : (offset === 1 ? '明天' : '一周')))
            .fontSize(13)
            .height(30)
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .borderRadius(15)
            .backgroundColor(this.quickSelected(offset) ? this.pal().brand : $r('app.color.qt_surface'))
            .fontColor(this.quickSelected(offset) ? this.pal().onBrand : $r('app.color.qt_text'))
            .onClick(() => this.setQuickDeadline(offset))
        }, (offset: number) => offset.toString())
      }
      .width('100%')
      .padding({ left: 60 })

      Row({ space: 8 }) {
        this.FieldLabel('标签')
        TextInput({ text: this.formTags, placeholder: '空格分隔，也可 #标签' })
          .height(36)
          .fontSize(14)
          .layoutWeight(1)
          .borderRadius(10)
          .backgroundColor($r('app.color.qt_surface'))
          .onChange((v: string) => {
            this.formTags = v;
          })
      }
      .width('100%')

      if (this.errorText.length > 0) {
        Text(this.errorText).fontSize(12).fontColor($r('app.color.qt_danger')).width('100%')
      }

      Row({ space: 10 }) {
        Button('取消')
          .height(40)
          .fontSize(15)
          .layoutWeight(1)
          .backgroundColor($r('app.color.qt_surface_alt'))
          .fontColor($r('app.color.qt_text'))
          .onClick(() => this.onClose())
        Button(this.taskId.length > 0 ? '保存修改' : '添加')
          .height(40)
          .fontSize(15)
          .layoutWeight(2)
          .backgroundColor(this.pal().brand)
          .onClick(() => this.save())
      }
      .width('100%')
      .margin({ top: 2 })
    }
      .width('100%')
      .padding({ left: 20, right: 20, top: 4, bottom: 16 })
      // 半模态自身承载沉浸光感材质（SheetOptions.systemMaterial），内容区保持透明让材质透出。
      .backgroundColor(Color.Transparent)
    }
    .width('100%')
    .scrollBar(BarState.Off)
    .backgroundColor(Color.Transparent)
  }
}

@Component
struct ShareSheet {
  title: string = '';
  link: string = '';
  friend: string = '';
  status: string = '';
  onCopy: () => void = () => {};
  onSend: (to: string) => void = () => {};
  onClose: () => void = () => {};
  @StorageLink('qtDark') darkMode: boolean = false;
  @StorageLink('qtAccent') accent: number = 0;

  private pal(): QtPalette {
    return qtTheme(this.darkMode, this.accent);
  }

  build() {
    Column({ space: 14 }) {
      Text(this.title)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.qt_text'))
        .width('100%')

      Text('7 天内有效的只读分享链接，不含同步用户名')
        .fontSize(12)
        .fontColor($r('app.color.qt_sub'))
        .width('100%')

      Text(this.link)
        .fontSize(12)
        .fontColor(this.pal().brand)
        .width('100%')
        .padding(12)
        .backgroundColor($r('app.color.qt_surface'))
        .borderRadius(10)

      Row({ space: 12 }) {
        Button('复制链接')
          .height(42)
          .layoutWeight(1)
          .backgroundColor(this.pal().brand)
          .onClick(() => this.onCopy())
      }
      .width('100%')

      Column({ space: 8 }) {
        Text('或直接发送给 QuickTodo 好友（对方同步后在收件箱看到）')
          .fontSize(12)
          .fontColor($r('app.color.qt_sub'))
        TextInput({ text: this.friend, placeholder: '对方用户名' })
          .width('100%')
          .height(44)
          .backgroundColor($r('app.color.qt_surface'))
          .onChange((v: string) => {
            this.friend = v;
          })
        Button('发送给好友')
          .width('100%')
          .height(42)
          .backgroundColor($r('app.color.qt_surface_alt'))
          .fontColor($r('app.color.qt_text'))
          .onClick(() => this.onSend(this.friend))
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      if (this.status.length > 0) {
        Text(this.status).fontSize(13).fontColor(this.pal().brand).width('100%')
      }

      Button('关闭')
        .width('100%')
        .height(42)
        .backgroundColor($r('app.color.qt_surface_alt'))
        .fontColor($r('app.color.qt_text'))
        .onClick(() => this.onClose())
    }
    .width('100%')
    .height('100%')
    .padding({ left: 20, right: 20, top: 20, bottom: 32 })
    .backgroundColor(Color.Transparent)
  }
}

@Component
export struct MainShell {
  @State stats: TodoStats = { active: 0, high: 0, done: 0, archived: 0 };
  @State currentTab: number = 0;
  @State tasks: TodoItem[] = [];
  @State todoSections: SectionSpec[] = [];
  @State tagSections: SectionSpec[] = [];
  @State doneSections: SectionSpec[] = [];
  @State archivedSections: SectionSpec[] = [];
  @State tagRows: TodoRow[] = [];
  @State doneRows: TodoRow[] = [];
  @State archivedRows: TodoRow[] = [];
  @State themeMode: number = 0;
  @State collapsedKeys: string[] = [];
  @State nowApple: number = Date.now() / 1000 - APPLE_EPOCH_OFFSET;
  @State expandedTaskId: string = '';
  @State stepInput: string = '';
  @State todoViewMode: number = 0;
  @State doneSegment: number = 0;
  @State expandedDoneKey: string = 'done:今天完成';
  @State selectedTag: string = '';
  @State tagOptions: string[] = [];
  @State searchKeyword: string = '';
  @State focusTaskId: string = '';
  @State sheetKind: string = '';
  @State showSheet: boolean = false;
  @State editingTaskId: string = '';
  @State shareLink: string = '';
  @State shareToken: string = '';
  @State shareTitle: string = '';
  @State shareFriend: string = '';
  @State shareStatus: string = '';
  @State inboxItems: InboxItem[] = [];
  @State tagRules: TagRule[] = [];
  @State ruleTag: string = '';
  @State ruleTerms: string = '';
  @State ruleFields: number = 0;
  @State confirmClearDoneArmed: boolean = false;
  @State syncUrl: string = '';
  @State syncUser: string = '';
  @State autoSync: boolean = true;
  @State syncStatusText: string = '尚未同步';
  @State syncing: boolean = false;
  @State holdingText: string = '握姿监听未启动';
  @State holdingSide: string = 'right';
  @State materialSupported: boolean = false;
  @State confirmDeleteId: string = '';
  @StorageLink('qtDark') darkMode: boolean = false;
  @StorageLink('qtAccent') accent: number = 0;
  @StorageLink('qtSystemDark') @Watch('onSystemDarkChanged') systemDark: boolean = false;
  @StorageLink('routerSeq') @Watch('handleRouterEvent') routerSeq: number = 0;
  @StorageLink('shareImportSeq') @Watch('onShareImportEvent') shareImportSeq: number = 0;
  @StorageLink('shareImportLink') shareImportLink: string = '';

  private readonly monitor: HoldingHandMonitor = new HoldingHandMonitor();
  private readonly tabsController: TabsController = new TabsController();
  private readonly navStack: NavPathStack = new NavPathStack();
  private readonly todoStack: NavPathStack = new NavPathStack();
  private readonly tagsStack: NavPathStack = new NavPathStack();
  private readonly doneStack: NavPathStack = new NavPathStack();
  private readonly settingsStack: NavPathStack = new NavPathStack();
  private readonly todoSource: TodoRowSource = new TodoRowSource();
  private readonly todoTitleHeight: number = 92;
  private readonly doneTitleHeight: number = 46;
  private readonly settingsTitleHeight: number = 88;
  private confirmTimer: number = -1;
  private clearDoneTimer: number = -1;
  private unsubscribeStore: (() => void) | null = null;
  private doneFoldInit: boolean = false;
  private lastShareImportSeq: number = 0;

  // Official immersive materials (API 26 uiMaterial / systemMaterial), cached and reused.
  // Effective scopes per official docs: Navigation/NavDestination title bar, bottom floating Tabs bar,
  // dialog-class APIs (bindSheet is included), and Toggle/Slider/Select on any page.
  // Controls outside those scopes keep plain backgroundColor (official FAQ fallback).
  private readonly tabMaterial: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial({
    style: uiMaterial.ImmersiveStyle.THIN,
    materialColor: $r('app.color.qt_mat_card'),
    interactive: true,
    applyShadow: false,
    lightEffect: { color: '#40FFFFFF' }
  });
  private readonly searchMaterial: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial({
    style: uiMaterial.ImmersiveStyle.THIN,
    materialColor: $r('app.color.qt_mat_search'),
    interactive: true,
    applyShadow: false,
    lightEffect: { color: '#33FFFFFF' }
  });
  private readonly filterMaterial: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial({
    style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
    materialColor: $r('app.color.qt_mat_control'),
    interactive: true,
    applyShadow: false,
    lightEffect: { color: '#4DFFFFFF' }
  });
  // 强调色可切换：4 种强调色 × 浅/深两套材质实例，按当前主题取用。
  private readonly accentMaterials: uiMaterial.ImmersiveMaterial[] = [];
  private readonly titleCardMaterial: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial({
    style: uiMaterial.ImmersiveStyle.THIN,
    materialColor: $r('app.color.qt_mat_card'),
    interactive: false,
    applyShadow: true
  });
  private readonly pageTitleMaterial: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial({
    style: uiMaterial.ImmersiveStyle.THIN,
    materialColor: $r('app.color.qt_mat_card'),
    interactive: false,
    applyShadow: false
  });
  private readonly sheetMaterial: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial({
    style: uiMaterial.ImmersiveStyle.ULTRA_THICK,
    interactive: true,
    applyShadow: true
  });

  private pal(): QtPalette {
    return qtTheme(this.darkMode, this.accent);
  }

  private selectedMaterial(): uiMaterial.ImmersiveMaterial {
    if (this.accentMaterials.length === 0) {
      for (let d: number = 0; d < 2; d++) {
        for (let a: number = 0; a < 4; a++) {
          this.accentMaterials.push(new uiMaterial.ImmersiveMaterial({
            style: uiMaterial.ImmersiveStyle.THIN,
            materialColor: qtTheme(d === 1, a).matBrand,
            interactive: true,
            applyShadow: false,
            lightEffect: { color: '#66FFFFFF' }
          }));
        }
      }
    }
    const idx: number = (this.darkMode ? 4 : 0) + Math.max(0, Math.min(3, this.accent));
    return this.accentMaterials[idx];
  }

  private detectSystemDark(): boolean {
    try {
      return this.getContext().resourceManager.getConfigurationSync().colorMode === resourceManager.ColorMode.DARK;
    } catch (e) {
      return this.systemDark;
    }
  }

  private applyTheme(): void {
    const mode: number = this.themeMode;
    let dark: boolean = false;
    if (mode === 2) {
      dark = true;
    } else if (mode === 1) {
      dark = false;
    } else {
      dark = this.detectSystemDark();
      this.systemDark = dark;
    }
    this.darkMode = dark;
    try {
      this.getContext().getApplicationContext().setColorMode(
        mode === 1 ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
          : (mode === 2 ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
            : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET));
    } catch (e) {
      // setColorMode 只在窗口创建后生效；aboutToAppear 已满足，测试环境忽略。
    }
    this.updateSystemBars(dark);
    // setColorMode 切换会触发窗口重新配置，稍后再覆盖一次，避免系统把刚设置的状态栏颜色冲掉。
    setTimeout(() => {
      this.updateSystemBars(this.darkMode);
    }, 300);
  }

  /** 应用内强制深色时，系统状态栏/导航栏颜色和文字需要同步，否则会出现深底深字。 */
  private updateSystemBars(dark: boolean): void {
    try {
      window.getLastWindow(this.getContext()).then((win: window.Window) => {
        win.setWindowSystemBarProperties({
          statusBarColor: dark ? '#182124' : '#F3F7F6',
          navigationBarColor: dark ? '#182124' : '#F3F7F6',
          statusBarContentColor: dark ? '#FFFFFF' : '#112529',
          navigationBarContentColor: dark ? '#FFFFFF' : '#112529'
        }).catch(() => {
        });
      }).catch(() => {
      });
    } catch (e) {
      // 窗口尚未创建时忽略
    }
  }

  private onSystemDarkChanged(): void {
    if (this.themeMode === 0) {
      this.darkMode = this.systemDark;
      this.updateSystemBars(this.darkMode);
    }
  }

  private selectTheme(mode: number): void {
    this.themeMode = Math.max(0, Math.min(2, mode));
    TodoStore.getInstance().saveAppearance(this.themeMode, this.accent);
    this.applyTheme();
  }

  private selectAccent(idx: number): void {
    this.accent = Math.max(0, Math.min(3, idx));
    TodoStore.getInstance().saveAppearance(this.themeMode, this.accent);
  }

  aboutToAppear(): void {
    const store: TodoStore = TodoStore.getInstance();
    this.themeMode = store.getThemeMode();
    this.accent = store.getAccent();
    this.applyTheme();
    this.tasks = store.getAllSnapshot();
    this.refreshStats();
    this.syncUrl = store.getBaseUrl();
    this.syncUser = store.getUsername();
    this.autoSync = store.getAutoSync();
    this.tagRules = store.getTagRules();
    this.unsubscribeStore = store.subscribe((source: string) => {
      this.refreshAll();
      CardHelper.refreshAllForms(this.getContext());
      // Only local edits trigger debounced upload; remote merge must not loop back into sync.
      if (source === 'local') {
        TodoSyncService.getInstance().scheduleSync(TodoStore.getInstance(), (text: string, busy: boolean) => {
          this.syncStatusText = text;
          this.syncing = busy;
        });
      }
    });
    try {
      this.materialSupported = uiMaterial.isImmersiveMaterialSupported();
    } catch (e) {
      this.materialSupported = false;
    }
    this.monitor.start(
      (label: string, side: string) => {
        this.holdingText = label;
        if (side === 'left') {
          this.holdingSide = 'left';
        } else if (side === 'right') {
          this.holdingSide = 'right';
        }
      },
      (message: string) => {
        this.holdingText = message;
      }
    );
    this.handleRouterEvent();
    this.handleShareImport();
    this.refreshInbox();
    this.syncRemoteTagRules();
  }

  aboutToDisappear(): void {
    if (this.unsubscribeStore !== null) {
      this.unsubscribeStore();
      this.unsubscribeStore = null;
    }
    this.monitor.stop();
    if (this.confirmTimer >= 0) {
      clearTimeout(this.confirmTimer);
      this.confirmTimer = -1;
    }
    if (this.clearDoneTimer >= 0) {
      clearTimeout(this.clearDoneTimer);
      this.clearDoneTimer = -1;
    }
  }

  private getContext(): Context {
    return this.getUIContext().getHostContext()!;
  }

  private handleRouterEvent(): void {
    const tabVal: Object | undefined = AppStorage.get('routerTab');
    const tagVal: Object | undefined = AppStorage.get('routerTag');
    const taskVal: Object | undefined = AppStorage.get('routerTaskId');
    let targetTab: number = this.currentTab;
    if (typeof tabVal === 'number') {
      targetTab = Math.max(0, Math.min(3, tabVal as number));
    }
    if (typeof tagVal === 'string') {
      this.selectedTag = tagVal as string;
      if (this.selectedTag.length > 0) {
        targetTab = 1;
      }
    }
    if (typeof taskVal === 'string') {
      this.focusTaskId = taskVal as string;
      if (this.focusTaskId.length > 0) {
        targetTab = 0;
      }
    }
    this.switchTab(targetTab);
    this.refreshAll();
  }

  /** Tabs 的当前页只靠 controller 驱动，编程式切页（卡片路由、深链导入、加号）必须同时调用它。 */
  private switchTab(index: number): void {
    const target: number = Math.max(0, Math.min(3, index));
    this.currentTab = target;
    try {
      this.tabsController.changeIndex(target);
    } catch (e) {
      // Tabs 尚未挂载时忽略，状态本身已更新。
    }
  }

  private onShareImportEvent(): void {
    this.handleShareImport();
  }

  private showShareImportDialog(title: string, message: string): void {
    try {
      this.getUIContext().showAlertDialog({
        title: title,
        message: message,
        autoCancel: true,
        alignment: DialogAlignment.Center,
        confirm: {
          value: '好',
          action: () => {
          }
        }
      });
    } catch (e) {
      // 窗口尚未就绪时忽略提示，导入本身已完成。
    }
  }

  private async handleShareImport(): Promise<void> {
    const seq: number = this.shareImportSeq;
    if (seq <= 0 || seq === this.lastShareImportSeq) {
      return;
    }
    this.lastShareImportSeq = seq;
    const link: string = this.shareImportLink;
    const target: ShareImportTarget | null = parseShareImportTarget(link);
    if (target === null) {
      this.showShareImportDialog('无法导入分享', '链接格式无法识别，请从分享页面重新点击导入。');
      return;
    }
    try {
      const snap: ShareSnapshot = await TodoShareService.fetchShareSnapshot(target.baseUrl, target.token);
      const wires: TodoItemWire[] = shareSnapshotToWires(snap);
      if (wires.length === 0) {
        this.showShareImportDialog('无法导入分享', '分享内容为空或格式无法识别。');
        return;
      }
      const count: number = TodoStore.getInstance().importShareTasks(wires);
      if (count === 0) {
        this.showShareImportDialog('无法导入分享', '分享内容为空或格式无法识别。');
        return;
      }
      let hasActive: boolean = false;
      for (let i: number = 0; i < wires.length; i++) {
        if (wires[i].done !== true) {
          hasActive = true;
          break;
        }
      }
      this.selectedTag = '';
      this.searchKeyword = '';
      if (hasActive) {
        this.switchTab(0);
        this.todoViewMode = 0;
      } else {
        this.doneSegment = 0;
        this.switchTab(2);
      }
      this.syncStatusText = `已导入 ${count} 条分享待办`;
      const title: string = snap.kind === 'tag' ? `已导入标签 #${snap.tag}` : '已导入待办';
      let message: string = `共 ${count} 条待办已添加到 QuickTodo。`;
      if (snap.kind !== 'tag') {
        const firstTitle: string = (wires[0].title ?? '').trim();
        message = firstTitle.length > 0
          ? `“${firstTitle}”已添加到 QuickTodo。`
          : '已添加到 QuickTodo。';
      }
      this.showShareImportDialog(title, message);
    } catch (e) {
      let message: string = '分享链接可能已失效，或网络连接异常。';
      const err: Error = e as Error;
      if (err !== null && err !== undefined && typeof err.message === 'string' && err.message.indexOf('404') >= 0) {
        message = '分享链接已失效或不存在。';
      }
      this.showShareImportDialog('导入失败', message);
    }
  }

  private refreshAll(): void {
    const store: TodoStore = TodoStore.getInstance();
    this.tasks = store.getAllSnapshot();
    this.nowApple = Date.now() / 1000 - APPLE_EPOCH_OFFSET;
    this.refreshStats();
    this.tagOptions = store.allTags();
    this.tagRules = store.getTagRules();
    this.rebuildSections();
  }

  private refreshStats(): void {
    this.stats = TodoStore.getInstance().stats();
  }

  private matchesKeyword(item: TodoItem, kw: string): boolean {
    if (kw.length === 0) {
      return true;
    }
    if (item.title.toLowerCase().indexOf(kw) >= 0) {
      return true;
    }
    for (let i: number = 0; i < item.tags.length; i++) {
      if (item.tags[i].toLowerCase().indexOf(kw) >= 0) {
        return true;
      }
    }
    return false;
  }

  private beforeByDeadline(a: TodoItem, b: TodoItem): boolean {
    if (a.deadline === null && b.deadline === null) {
      return a.importance < b.importance;
    }
    if (a.deadline === null) {
      return false;
    }
    if (b.deadline === null) {
      return true;
    }
    if (a.deadline !== b.deadline) {
      return a.deadline < b.deadline;
    }
    return a.importance < b.importance;
  }

  private deadlineBucket(deadline: number | null, nowAppleTime: number): number {
    if (deadline === null || deadline <= 0) {
      return 4;
    }
    const ms: number = Math.round((deadline + APPLE_EPOCH_OFFSET) * 1000);
    const n: Date = new Date(Math.round((nowAppleTime + APPLE_EPOCH_OFFSET) * 1000));
    const dd: number = dayStart(ms);
    const today: number = dayStart(n.getTime());
    const week: number = dayStart(new Date(n.getFullYear(), n.getMonth(), n.getDate() + 7).getTime());
    if (dd < today) {
      return 0;
    }
    if (dd === today) {
      return 1;
    }
    if (dd < week) {
      return 2;
    }
    return 3;
  }

  /** Rebuild only the todo tab (used when switching 截止/重要/时间; tags/done/archived untouched). */
  private rebuildTodoSections(): void {
    const kw: string = this.searchKeyword.trim().toLowerCase();
    const now: number = this.nowApple;
    const activeAll: TodoItem[] = this.tasks.filter((t: TodoItem) =>
      !t.done && !t.archived && this.matchesKeyword(t, kw) &&
      (this.focusTaskId.length === 0 || t.id === this.focusTaskId));

    const activeSorted: TodoItem[] = activeAll.slice().sort((a: TodoItem, b: TodoItem) => {
      if (this.todoViewMode === 2) {
        return b.createdAt - a.createdAt;
      }
      if (this.todoViewMode === 1 && a.importance !== b.importance) {
        return a.importance - b.importance;
      }
      return this.beforeByDeadline(a, b) ? -1 : (this.beforeByDeadline(b, a) ? 1 : 0);
    });

    if (this.todoViewMode === 2) {
      this.todoSections = activeSorted.length > 0
        ? [{ key: 'todo:全部', title: '全部', items: activeSorted, shareTag: '' }]
        : [];
    } else if (this.todoViewMode === 1) {
      const titles: string[] = ['高', '中', '低'];
      const out: SectionSpec[] = [];
      titles.forEach((title: string, idx: number) => {
        const items: TodoItem[] = activeSorted.filter((t: TodoItem) => t.importance === idx);
        if (items.length > 0) {
          out.push({ key: 'todo:' + title, title: title, items: items, shareTag: '' });
        }
      });
      this.todoSections = out;
    } else {
      const titles: string[] = ['已逾期', '今天', '本周内', '更晚', '无截止'];
      const out: SectionSpec[] = [];
      titles.forEach((title: string, idx: number) => {
        const items: TodoItem[] = activeSorted.filter((t: TodoItem) => this.deadlineBucket(t.deadline, now) === idx);
        if (items.length > 0) {
          out.push({ key: 'todo:' + title, title: title, items: items, shareTag: '' });
        }
      });
      this.todoSections = out;
    }
    this.syncTodoRows();
  }

  /** Flatten sections/collapsed state into LazyForEach rows; only visible rows are built. */
  private syncTodoRows(): void {
    const rows: TodoRow[] = [];
    this.todoSections.forEach((sec: SectionSpec) => {
      const folded: boolean = this.isCollapsed(sec.key);
      rows.push({
        key: 'h:' + sec.key + '_' + sec.items.length + '_' + (folded ? 'c' : 'e'),
        kind: 0,
        sectionKey: sec.key,
        title: sec.title,
        count: sec.items.length,
        item: null,
        shareTag: sec.shareTag
      });
      if (!folded) {
        sec.items.forEach((it: TodoItem) => {
          rows.push({
            key: 't:' + it.id + '_' + it.updatedAt + '_' + (it.done ? '1' : '0') + '_' +
              (it.archived ? '1' : '0') + '_' + it.importance + '_' + it.progress.length +
              (this.expandedTaskId === it.id ? '_x' : ''),
            kind: 1,
            sectionKey: sec.key,
            title: '',
            count: 0,
            item: it,
            shareTag: ''
          });
        });
      }
    });
    this.todoSource.setRows(rows);
  }

  /** Flatten tag/done/archived sections into rows so every task can be a swipeable ListItem. */
  private buildSectionRows(sections: SectionSpec[]): TodoRow[] {
    const rows: TodoRow[] = [];
    sections.forEach((sec: SectionSpec) => {
      const folded: boolean = this.isCollapsed(sec.key);
      rows.push({
        key: 'h:' + sec.key + '_' + sec.items.length + '_' + (folded ? 'c' : 'e'),
        kind: 0,
        sectionKey: sec.key,
        title: sec.title,
        count: sec.items.length,
        item: null,
        shareTag: sec.shareTag
      });
      if (!folded) {
        sec.items.forEach((it: TodoItem) => {
          rows.push({
            key: 't:' + sec.key + '_' + it.id + '_' + it.updatedAt + '_' + (it.done ? '1' : '0') + '_' +
              (it.archived ? '1' : '0') + '_' + it.importance + '_' + it.progress.length +
              (this.expandedTaskId === it.id ? '_x' : ''),
            kind: 1,
            sectionKey: sec.key,
            title: '',
            count: 0,
            item: it,
            shareTag: ''
          });
        });
      }
    });
    return rows;
  }

  private syncOtherRows(): void {
    this.tagRows = this.buildSectionRows(this.tagSections);
    this.doneRows = this.buildSectionRows(this.doneSections);
    this.archivedRows = this.buildSectionRows(this.archivedSections);
  }

  private rebuildSections(): void {
    const kw: string = this.searchKeyword.trim().toLowerCase();
    const now: number = this.nowApple;
    this.rebuildTodoSections();

    const tagActive: TodoItem[] = this.tasks.filter((t: TodoItem) =>
      !t.done && !t.archived && this.matchesKeyword(t, kw));
    const tagNames: string[] = [];
    tagActive.forEach((t: TodoItem) => {
      t.tags.forEach((tag: string) => {
        if (tagNames.indexOf(tag) < 0) {
          tagNames.push(tag);
        }
      });
    });
    tagNames.sort();
    const tagOut: SectionSpec[] = [];
    tagNames.forEach((tag: string) => {
      if (this.selectedTag.length > 0 && this.selectedTag !== tag) {
        return;
      }
      const items: TodoItem[] = tagActive.filter((t: TodoItem) => t.tags.indexOf(tag) >= 0);
      if (items.length > 0) {
        tagOut.push({ key: 'tag:#' + tag, title: '#' + tag, items: items, shareTag: tag });
      }
    });
    if (this.selectedTag.length === 0) {
      const untagged: TodoItem[] = tagActive.filter((t: TodoItem) => t.tags.length === 0);
      if (untagged.length > 0) {
        tagOut.push({ key: 'tag:未分类', title: '未分类', items: untagged, shareTag: '' });
      }
    }
    this.tagSections = tagOut;

    const doneList: TodoItem[] = this.tasks
      .filter((t: TodoItem) => t.done && !t.archived && this.matchesKeyword(t, kw))
      .sort((a: TodoItem, b: TodoItem) => (b.completedAt ?? b.updatedAt) - (a.completedAt ?? a.updatedAt));
    const doneOut: SectionSpec[] = [];
    const seenDays: string[] = [];
    doneList.forEach((item: TodoItem) => {
      const title: string = completionDayLabel(item.completedAt, now);
      let idx: number = seenDays.indexOf(title);
      if (idx < 0) {
        seenDays.push(title);
        idx = seenDays.length - 1;
        doneOut.push({ key: 'done:' + title, title: title, items: [], shareTag: '' });
      }
      doneOut[idx].items.push(item);
    });
    if (!this.doneFoldInit) {
      this.doneFoldInit = true;
      const hasExpanded: boolean = doneOut.some((sec: SectionSpec) => sec.key === this.expandedDoneKey);
      if (!hasExpanded && doneOut.length > 0) {
        this.expandedDoneKey = doneOut[0].key;
      }
    }
    this.doneSections = doneOut;

    const archivedList: TodoItem[] = this.tasks
      .filter((t: TodoItem) => t.archived && this.matchesKeyword(t, kw))
      .sort((a: TodoItem, b: TodoItem) => (b.archivedAt ?? b.updatedAt) - (a.archivedAt ?? a.updatedAt));
    this.archivedSections = archivedList.length > 0
      ? [{ key: 'archived:已归档', title: '已归档', items: archivedList, shareTag: '' }]
      : [];
    this.syncOtherRows();
  }

  private isCollapsed(key: string): boolean {
    if (key.indexOf('done:') === 0) {
      // 已完成按日期分组：默认只展开今天，且同时只允许展开一天。
      return key !== this.expandedDoneKey;
    }
    return this.collapsedKeys.indexOf(key) >= 0;
  }

  private toggleSection(key: string): void {
    if (key.indexOf('done:') === 0) {
      this.expandedDoneKey = this.expandedDoneKey === key ? '' : key;
      this.syncOtherRows();
      return;
    }
    const next: string[] = this.collapsedKeys.slice();
    const idx: number = next.indexOf(key);
    if (idx >= 0) {
      next.splice(idx, 1);
    } else {
      next.push(key);
    }
    this.collapsedKeys = next;
    this.syncTodoRows();
    this.syncOtherRows();
  }

  private dueLabel(deadline: number | null): string {
    return deadlineInfo(deadline, this.nowApple).label;
  }

  private dueColor(deadline: number | null): Resource {
    const info: DeadlineInfo = deadlineInfo(deadline, this.nowApple);
    if (info.overdue) {
      return $r('app.color.qt_danger');
    }
    if (info.today) {
      return $r('app.color.qt_warn');
    }
    return $r('app.color.qt_sub');
  }

  private progressLabel(item: TodoItem): string {
    if (item.progress.length === 0) {
      return '';
    }
    let finished: number = 0;
    item.progress.forEach((p: ProgressStep) => {
      if (p.done) {
        finished++;
      }
    });
    return `进度 ${finished}/${item.progress.length} · ${Math.round(finished * 100 / item.progress.length)}%`;
  }

  private sheetCloseTimer: number = -1;

  private openTodoSheet(taskId: string): void {
    if (this.sheetCloseTimer >= 0) {
      clearTimeout(this.sheetCloseTimer);
      this.sheetCloseTimer = -1;
    }
    this.editingTaskId = taskId;
    this.sheetKind = 'todo';
    this.showSheet = true;
  }

  private openAddSheet(): void {
    this.switchTab(0);
    this.openTodoSheet('');
  }

  private openEditSheet(id: string): void {
    this.openTodoSheet(id);
  }

  private closeSheet(): void {
    // Keep sheetKind/content during the dismiss animation so the sheet never flashes blank,
    // then clear it once the sheet has closed.
    this.showSheet = false;
    if (this.sheetCloseTimer >= 0) {
      clearTimeout(this.sheetCloseTimer);
    }
    this.sheetCloseTimer = setTimeout(() => {
      this.sheetCloseTimer = -1;
      if (this.showSheet) {
        return;
      }
      this.sheetKind = '';
      this.editingTaskId = '';
      this.shareToken = '';
      this.shareLink = '';
      this.shareFriend = '';
      this.shareStatus = '';
    }, 400);
  }

  private confirmDeleteDialog(item: TodoItem): void {
    this.getUIContext().showAlertDialog({
      title: '删除待办',
      message: `确定删除「${item.title}」？删除仅作用于本机。`,
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: $r('app.color.qt_danger'),
        action: () => {
          this.confirmDeleteId = '';
          TodoStore.getInstance().removeLocal(item.id);
        }
      }
    });
  }

  private confirmClearDone(): void {
    if (this.confirmClearDoneArmed) {
      this.confirmClearDoneArmed = false;
      if (this.clearDoneTimer >= 0) {
        clearTimeout(this.clearDoneTimer);
        this.clearDoneTimer = -1;
      }
      TodoStore.getInstance().clearDone();
      return;
    }
    this.confirmClearDoneArmed = true;
    this.clearDoneTimer = setTimeout(() => {
      this.confirmClearDoneArmed = false;
      this.clearDoneTimer = -1;
    }, 3000);
  }

  private toggleExpandTask(id: string): void {
    this.expandedTaskId = this.expandedTaskId === id ? '' : id;
    this.stepInput = '';
    this.syncTodoRows();
    this.syncOtherRows();
  }

  private addStepFor(id: string): void {
    if (TodoStore.getInstance().addStep(id, this.stepInput)) {
      this.stepInput = '';
    }
  }

  private showShare(title: string, result: ShareResult): void {
    this.shareTitle = title;
    this.shareToken = result.token;
    this.shareLink = TodoShareService.shareLink(this.syncUrl, result.path);
    this.shareStatus = '';
    this.shareFriend = '';
    this.sheetKind = 'share';
    this.showSheet = true;
  }

  private async shareTask(item: TodoItem): Promise<void> {
    try {
      const result: ShareResult = await TodoShareService.createTaskShare(this.syncUrl, item);
      this.showShare('分享「' + item.title + '」', result);
    } catch (e) {
      this.shareStatus = '生成分享失败，请检查同步地址与网络';
    }
  }

  private async shareTag(tag: string): Promise<void> {
    const items: TodoItem[] = this.tasks.filter((t: TodoItem) => !t.done && !t.archived && t.tags.indexOf(tag) >= 0);
    if (items.length === 0) {
      return;
    }
    try {
      const result: ShareResult = await TodoShareService.createTagShare(this.syncUrl, tag, items);
      this.showShare('分享标签 #' + tag + '（' + items.length + ' 条）', result);
    } catch (e) {
      this.shareStatus = '生成标签分享失败，请检查同步地址与网络';
    }
  }

  private copyShareLink(): void {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.shareLink);
      pasteboard.getSystemPasteboard().setDataSync(data);
      this.shareStatus = '已复制链接（7 天内有效）';
    } catch (e) {
      this.shareStatus = '复制失败，请手动长按选择链接';
    }
  }

  private async deliverShare(to: string): Promise<void> {
    if (to.trim().length === 0 || this.shareToken.length === 0) {
      this.shareStatus = '请输入对方用户名';
      return;
    }
    try {
      await TodoShareService.deliverShare(this.syncUrl, this.syncUser, to.trim(), this.shareToken);
      this.shareStatus = `已发送给 @${to.trim()}，对方同步后在收件箱可见`;
    } catch (e) {
      this.shareStatus = '发送失败，请检查用户名与网络';
    }
  }

  private async refreshInbox(): Promise<void> {
    if (this.syncUrl.length === 0 || this.syncUser.length === 0) {
      this.inboxItems = [];
      return;
    }
    try {
      this.inboxItems = await TodoShareService.fetchInbox(this.syncUrl, this.syncUser);
    } catch (e) {
      this.inboxItems = [];
    }
  }

  private async importInboxItem(item: InboxItem): Promise<void> {
    try {
      const snap: ShareSnapshot = await TodoShareService.fetchShareSnapshot(this.syncUrl, item.token);
      const wires: TodoItemWire[] = shareSnapshotToWires(snap);
      const count: number = TodoStore.getInstance().importShareTasks(wires);
      await TodoShareService.dismissInbox(this.syncUrl, this.syncUser, item.id);
      this.inboxItems = this.inboxItems.filter((x: InboxItem) => x.id !== item.id);
      this.syncStatusText = `已导入 ${count} 条分享待办`;
    } catch (e) {
      this.syncStatusText = '导入失败：分享可能已失效或网络异常';
    }
  }

  private async dismissInboxItem(item: InboxItem): Promise<void> {
    try {
      await TodoShareService.dismissInbox(this.syncUrl, this.syncUser, item.id);
      this.inboxItems = this.inboxItems.filter((x: InboxItem) => x.id !== item.id);
    } catch (e) {
      this.syncStatusText = '忽略失败，请检查网络';
    }
  }

  private async syncRemoteTagRules(): Promise<void> {
    if (this.syncUrl.length === 0 || this.syncUser.length === 0) {
      return;
    }
    const store: TodoStore = TodoStore.getInstance();
    try {
      const remote: RemoteTagRules = await TodoShareService.fetchRemoteTagRules(this.syncUrl, this.syncUser);
      if (remote.updatedAt > store.getTagRulesUpdatedAt()) {
        store.saveTagRules(remote.tagRules, remote.updatedAt);
        store.applyTagRules();
        this.tagRules = store.getTagRules();
      } else if (store.getTagRulesUpdatedAt() > remote.updatedAt) {
        await TodoShareService.pushTagRules(this.syncUrl, this.syncUser, store.getTagRules(), store.getTagRulesUpdatedAt());
      }
    } catch (e) {
      // Remote settings are optional; local rules still work offline.
    }
  }

  private saveSyncSettings(url: string, username: string, autoSync: boolean): void {
    this.syncUrl = url;
    this.syncUser = username;
    this.autoSync = autoSync;
    TodoStore.getInstance().saveSyncSettings(url, username, autoSync);
    TodoSyncService.getInstance().startPeriodic(TodoStore.getInstance(), (text: string, busy: boolean) => {
      this.syncStatusText = text;
      this.syncing = busy;
    });
    this.syncStatusText = '设置已保存';
    this.refreshInbox();
    this.syncRemoteTagRules();
  }

  private syncNowFromSettings(): void {
    if (this.syncUser.trim().length === 0) {
      this.syncStatusText = '请先填写用户名';
      return;
    }
    TodoSyncService.getInstance().syncNow(TodoStore.getInstance(), (text: string, busy: boolean) => {
      this.syncStatusText = text;
      this.syncing = busy;
    });
    this.refreshInbox();
    this.syncRemoteTagRules();
  }

  private addTagRule(): void {
    if (this.ruleTag.trim().length === 0 || this.ruleTerms.trim().length === 0) {
      return;
    }
    const terms: string[] = this.ruleTerms.split(/[,，\s]+/).filter((s: string) => s.length > 0);
    const fields: string[] = this.ruleFields === 0
      ? ['title', 'progress']
      : (this.ruleFields === 1 ? ['title'] : ['progress']);
    const next: TagRule[] = this.tagRules.slice();
    const idx: number = next.findIndex((r: TagRule) => r.tag.toLowerCase() === this.ruleTag.trim().toLowerCase());
    const rule: TagRule = {
      id: idx >= 0 ? next[idx].id : makeTagRuleId(),
      tag: this.ruleTag.trim().replace(/^#+/, ''),
      terms: terms,
      fields: fields
    };
    if (idx >= 0) {
      next[idx] = rule;
    } else {
      next.push(rule);
    }
    TodoStore.getInstance().saveTagRules(next);
    TodoStore.getInstance().applyTagRules();
    this.tagRules = TodoStore.getInstance().getTagRules();
    this.ruleTag = '';
    this.ruleTerms = '';
    TodoShareService.pushTagRules(this.syncUrl, this.syncUser, this.tagRules, TodoStore.getInstance().getTagRulesUpdatedAt())
      .catch(() => {});
  }

  private removeTagRule(id: string): void {
    const next: TagRule[] = this.tagRules.filter((r: TagRule) => r.id !== id);
    TodoStore.getInstance().saveTagRules(next);
    this.tagRules = TodoStore.getInstance().getTagRules();
    TodoShareService.pushTagRules(this.syncUrl, this.syncUser, this.tagRules, TodoStore.getInstance().getTagRulesUpdatedAt())
      .catch(() => {});
  }

  @Builder
  private ProgressDetail(item: TodoItem) {
    Column({ space: 6 }) {
      ForEach(item.progress, (step: ProgressStep) => {
        Row({ space: 8 }) {
          Toggle({ type: ToggleType.Checkbox, isOn: step.done })
            .selectedColor(this.pal().brand)
            .onChange((isOn: boolean) => {
              if (isOn !== step.done) {
                TodoStore.getInstance().toggleStep(item.id, step.id);
              }
            })
          Text(step.title)
            .fontSize(12)
            .fontColor(step.done ? $r('app.color.qt_sub') : $r('app.color.qt_text'))
            .decoration({ type: step.done ? TextDecorationType.LineThrough : TextDecorationType.None })
            .layoutWeight(1)
          Button('×')
            .fontSize(12)
            .height(24)
            .padding({ left: 8, right: 8 })
            .backgroundColor(Color.Transparent)
            .fontColor($r('app.color.qt_sub'))
            .onClick(() => TodoStore.getInstance().removeStep(item.id, step.id))
        }
        .width('100%')
      }, (step: ProgressStep) => step.id + '_' + step.done)
      Row({ space: 8 }) {
        TextInput({ text: this.stepInput, placeholder: '添加进度项，回车保存' })
          .layoutWeight(1)
          .height(34)
          .fontSize(13)
          .backgroundColor($r('app.color.qt_surface_alt'))
          .onChange((v: string) => {
            this.stepInput = v;
          })
          .onSubmit(() => this.addStepFor(item.id))
        Button('添加')
          .fontSize(12)
          .height(34)
          .backgroundColor(this.pal().brand)
          .onClick(() => this.addStepFor(item.id))
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .backgroundColor($r('app.color.qt_surface_alt'))
    .borderRadius(10)
    .margin({ top: 4 })
  }

  @Builder
  private TaskRow(item: TodoItem, showArchived: boolean) {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Toggle({ type: ToggleType.Checkbox, isOn: item.done })
          .selectedColor(this.pal().brand)
          .onChange((isOn: boolean) => {
            if (isOn !== item.done) {
              TodoStore.getInstance().toggleDone(item.id);
            }
          })

        Column({ space: 4 }) {
          Text(item.title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(item.done || item.archived ? $r('app.color.qt_sub') : $r('app.color.qt_text'))
            .decoration({ type: item.done ? TextDecorationType.LineThrough : TextDecorationType.None })
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .onClick(() => this.toggleExpandTask(item.id))
          Row({ space: 6 }) {
            Text(importanceLabel(item.importance))
              .fontSize(10)
              .fontColor(importanceColor(item.importance, this.pal().lowPriority))
              .backgroundColor(importanceBg(item.importance))
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(4)
            if (item.tags.length > 0) {
              Text(item.tags.map((t: string) => '#' + t).join(' '))
                .fontSize(10)
                .fontColor(this.pal().brand)
                .maxLines(1)
            }
            if (this.dueLabel(item.deadline).length > 0 && !item.done) {
              Text(this.dueLabel(item.deadline))
                .fontSize(10)
                .fontColor(this.dueColor(item.deadline))
            }
            if (item.done && item.completedAt !== null) {
              Text(completionDayLabel(item.completedAt, this.nowApple))
                .fontSize(10)
                .fontColor($r('app.color.qt_sub'))
            }
            if (this.progressLabel(item).length > 0) {
              Text(this.progressLabel(item))
                .fontSize(10)
                .fontColor(this.pal().brand)
                .onClick(() => this.toggleExpandTask(item.id))
            }
            if (item.archived) {
              Text('已归档').fontSize(10).fontColor($r('app.color.qt_sub'))
            }
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')

      if (this.expandedTaskId === item.id) {
        this.ProgressDetail(item)
      }
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .backgroundColor($r('app.color.qt_surface'))
    .borderRadius(14)
    .border({ width: 0.6, color: $r('app.color.qt_border') })
  }

  /** 左滑露出的单项操作：与卡片同底色、等高，整段嵌在条目轮廓里，不再是一排独立按钮。 */
  @Builder
  private SwipeActionButton(label: string, fg: ResourceColor, onTap: () => void) {
    Button(label)
      .type(ButtonType.Normal)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .height('100%')
      .layoutWeight(1)
      .padding(0)
      .borderRadius(0)
      .backgroundColor(Color.Transparent)
      .fontColor(fg)
      .onClick(() => onTap())
  }

  @Builder
  private SwipeActionDivider() {
    Divider()
      .vertical(true)
      .height(22)
      .strokeWidth(0.5)
      .color($r('app.color.qt_border'))
  }

  @Builder
  private TaskSwipeActions(item: TodoItem, showArchived: boolean) {
    Row() {
      this.SwipeActionButton('编辑', $r('app.color.qt_text'), () => this.openEditSheet(item.id))
      this.SwipeActionDivider()
      this.SwipeActionButton('分享', this.pal().brand, () => {
        this.shareTask(item);
      })
      this.SwipeActionDivider()
      this.SwipeActionButton(showArchived ? '恢复' : '归档', $r('app.color.qt_text'),
        () => TodoStore.getInstance().toggleArchive(item.id))
      this.SwipeActionDivider()
      this.SwipeActionButton('删除', $r('app.color.qt_danger'), () => this.confirmDeleteDialog(item))
    }
    // 向左多铺 14vp（卡片圆角半径）到卡片背后，滑开时圆角缺口由同色面板补齐，整体保持一张卡片的外形。
    .width(238)
    .height('100%')
    .margin({ left: -14 })
    .padding({ left: 14 })
    .alignItems(VerticalAlign.Center)
    .backgroundColor($r('app.color.qt_surface'))
    .borderRadius({ topRight: 14, bottomRight: 14 })
    .border({ width: 0.6, color: $r('app.color.qt_border') })
    .clip(true)
  }

  @Builder
  private TaskListItem(item: TodoItem, showArchived: boolean) {
    ListItem() {
      this.TaskRow(item, showArchived)
    }
    .swipeAction({
      end: {
        builder: () => {
          this.TaskSwipeActions(item, showArchived)
        }
      },
      edgeEffect: SwipeEdgeEffect.Spring
    })
  }

  @Builder
  private TagGroupHeader(row: TodoRow) {
    Row({ space: 6 }) {
      Text(`${this.isCollapsed(row.sectionKey) ? '▸' : '▾'} ${row.title}`)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.pal().brand)
        .layoutWeight(1)
      Text(row.count.toString())
        .fontSize(12)
        .fontColor($r('app.color.qt_sub'))
      if (row.shareTag.length > 0) {
        Button('分享')
          .fontSize(11)
          .height(24)
          .padding({ left: 8, right: 8 })
          .backgroundColor(Color.Transparent)
          .fontColor(this.pal().brand)
          .onClick(() => this.shareTag(row.shareTag))
      }
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
    .borderRadius(10)
    .backgroundColor($r('app.color.qt_surface_alt'))
    .onClick(() => this.toggleSection(row.sectionKey))
  }

  @Builder
  private EmptyHint(title: string, hint: string) {
    Column({ space: 8 }) {
      Text(title).fontSize(15).fontColor($r('app.color.qt_sub'))
      Text(hint).fontSize(12).fontColor($r('app.color.qt_sub'))
    }
    .width('100%')
    .margin({ top: 48 })
  }

  @Builder
  private TodoGroupHeader(row: TodoRow) {
    Row({ space: 6 }) {
      Text(`${this.isCollapsed(row.sectionKey) ? '▸' : '▾'} ${row.title}`)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.pal().brand)
        .layoutWeight(1)
      Text(row.count.toString())
        .fontSize(12)
        .fontColor($r('app.color.qt_sub'))
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
    .borderRadius(10)
    .backgroundColor($r('app.color.qt_surface_alt'))
    .onClick(() => this.toggleSection(row.sectionKey))
  }

  @Builder
  private TodoTitleBar() {
    Column({ space: 6 }) {
      // Official scene "搜索框标题栏": controls placed in the Navigation title bar are inside
      // the effective scope of systemMaterial and get real immersive material.
      Search({ value: this.searchKeyword, placeholder: '搜索待办标题或标签' })
        .width('100%')
        .height(40)
        // 官方 FAQ：材质位于 backgroundColor 之上，不透明背景色会遮挡材质，因此在支持材质时置为透明。
        .backgroundColor(this.materialSupported ? Color.Transparent : $r('app.color.qt_surface'))
        .systemMaterial(this.materialSupported ? this.searchMaterial : undefined)
        .onChange((value: string) => {
          this.searchKeyword = value;
          this.rebuildSections();
        })

      Row({ space: 8 }) {
        ForEach(['截止', '重要', '时间'], (label: string, idx: number) => {
          Button(label)
            .fontSize(13)
            .fontWeight(this.todoViewMode === idx ? FontWeight.Bold : FontWeight.Medium)
            .height(32)
            .layoutWeight(1)
            .backgroundColor(this.materialSupported
              ? Color.Transparent
              : (this.todoViewMode === idx ? this.pal().brand : $r('app.color.qt_surface')))
            .fontColor(this.todoViewMode === idx ? this.pal().onBrand : $r('app.color.qt_text'))
            .systemMaterial(this.materialSupported
              ? (this.todoViewMode === idx ? this.selectedMaterial() : this.filterMaterial)
              : undefined)
            .onClick(() => {
              if (this.todoViewMode === idx) {
                return;
              }
              this.todoViewMode = idx;
              this.rebuildTodoSections();
            })
        }, (label: string) => label)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 4, bottom: 8 })
  }

  @Builder
  private TodoPanel() {
    Navigation(this.todoStack) {
      Column() {
        if (this.focusTaskId.length > 0) {
          Row() {
            Text('已定位到卡片指定的任务').fontSize(12).fontColor(this.pal().brand).layoutWeight(1)
            Button('查看全部')
              .fontSize(12)
              .backgroundColor(Color.Transparent)
              .fontColor(this.pal().brand)
              .onClick(() => {
                this.focusTaskId = '';
                this.rebuildSections();
              })
          }
          .width('100%')
          .margin({ top: this.todoTitleHeight })
          .padding({ left: 16, right: 16, top: 6, bottom: 6 })
        }

        Column() {
          if (this.todoSections.length === 0) {
            Column() {
              this.EmptyHint('暂无待办', '点右下角 + 添加，用 #标签 分类')
            }
            .width('100%')
            .padding({ top: this.focusTaskId.length > 0 ? 0 : this.todoTitleHeight })
          } else {
            List({ space: 8 }) {
              LazyForEach(this.todoSource, (row: TodoRow) => {
                if (row.kind === 0) {
                  ListItem() {
                    this.TodoGroupHeader(row)
                  }
                } else if (row.item !== null) {
                  this.TaskListItem(row.item as TodoItem, false)
                }
              }, (row: TodoRow) => row.key)
            }
            .width('100%')
            .layoutWeight(1)
            .scrollBar(BarState.Auto)
            .cachedCount(2)
            .contentStartOffset(this.focusTaskId.length > 0 ? 0 : this.todoTitleHeight)
            .contentEndOffset(LIST_END_SPACE)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16 })
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.qt_bg'))
    }
    .title({ builder: this.TodoTitleBar, height: this.todoTitleHeight }, {
      barStyle: BarStyle.STACK,
      scrollEffectOptions: {
        scrollEffectType: ScrollEffectType.GRADUAL_BLUR
      }
    })
    .hideToolBar(true)
    .width('100%')
    .height('100%')
  }

  private tagsTitleHeight(): number {
    return this.tagOptions.length > 0 ? 90 : 48;
  }

  @Builder
  private TagsTitleBar() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Text('按标签浏览')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.qt_text'))
          .layoutWeight(1)
        if (this.selectedTag.length > 0) {
          Button('清除筛选')
            .fontSize(12)
            .height(28)
            .backgroundColor(this.materialSupported ? Color.Transparent : $r('app.color.qt_surface_alt'))
            .fontColor(this.pal().brand)
            .systemMaterial(this.materialSupported ? this.filterMaterial : undefined)
            .onClick(() => {
              this.selectedTag = '';
              this.rebuildSections();
            })
        }
      }
      .width('100%')
      .height(34)

      if (this.tagOptions.length > 0) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.tagOptions, (tag: string) => {
              Button('#' + tag)
                .fontSize(12)
                .fontWeight(this.selectedTag === tag ? FontWeight.Bold : FontWeight.Medium)
                .height(30)
                .padding({ left: 10, right: 10 })
                .backgroundColor(this.materialSupported
                  ? Color.Transparent
                  : (this.selectedTag === tag ? this.pal().brand : $r('app.color.qt_surface')))
                .fontColor(this.selectedTag === tag ? this.pal().onBrand : $r('app.color.qt_text'))
                .systemMaterial(this.materialSupported
                  ? (this.selectedTag === tag ? this.selectedMaterial() : this.filterMaterial)
                  : undefined)
                .onClick(() => {
                  this.selectedTag = this.selectedTag === tag ? '' : tag;
                  this.rebuildSections();
                })
            }, (tag: string) => tag)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .height(32)
        .align(Alignment.Start)
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 4, bottom: 8 })
  }

  @Builder
  private TagsPanel() {
    Navigation(this.tagsStack) {
      Column() {
        Column() {
          if (this.tagSections.length === 0) {
            Column() {
              this.EmptyHint('暂无标签待办', '添加待办时写入 #标签，这里会自动归类')
            }
            .width('100%')
            .padding({ top: this.tagsTitleHeight() })
          } else {
            List({ space: 8 }) {
              ForEach(this.tagRows, (row: TodoRow) => {
                if (row.kind === 0) {
                  ListItem() {
                    this.TagGroupHeader(row)
                  }
                } else if (row.item !== null) {
                  this.TaskListItem(row.item as TodoItem, false)
                }
              }, (row: TodoRow) => row.key)
            }
            .width('100%')
            .layoutWeight(1)
            .scrollBar(BarState.Auto)
            .contentStartOffset(this.tagsTitleHeight())
            .contentEndOffset(LIST_END_SPACE)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16 })
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.qt_bg'))
    }
    .title({ builder: this.TagsTitleBar, height: this.tagsTitleHeight() }, {
      barStyle: BarStyle.STACK,
      scrollEffectOptions: {
        scrollEffectType: ScrollEffectType.GRADUAL_BLUR
      }
    })
    .hideToolBar(true)
    .width('100%')
    .height('100%')
  }

  @Builder
  private DoneTitleBar() {
    Row({ space: 8 }) {
      Button(`已完成（${this.stats.done}）`)
        .fontSize(13)
        .height(34)
        .layoutWeight(1)
        .backgroundColor(this.materialSupported
          ? Color.Transparent
          : (this.doneSegment === 0 ? this.pal().brand : $r('app.color.qt_surface')))
        .fontColor(this.doneSegment === 0 ? this.pal().onBrand : $r('app.color.qt_text'))
        .systemMaterial(this.materialSupported
          ? (this.doneSegment === 0 ? this.selectedMaterial() : this.filterMaterial)
          : undefined)
        .onClick(() => {
          this.doneSegment = 0;
        })
      Button(`已归档（${this.stats.archived}）`)
        .fontSize(13)
        .height(34)
        .layoutWeight(1)
        .backgroundColor(this.materialSupported
          ? Color.Transparent
          : (this.doneSegment === 1 ? this.pal().brand : $r('app.color.qt_surface')))
        .fontColor(this.doneSegment === 1 ? this.pal().onBrand : $r('app.color.qt_text'))
        .systemMaterial(this.materialSupported
          ? (this.doneSegment === 1 ? this.selectedMaterial() : this.filterMaterial)
          : undefined)
        .onClick(() => {
          this.doneSegment = 1;
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 4, bottom: 8 })
  }

  @Builder
  private DonePanel() {
    Navigation(this.doneStack) {
      Column({ space: 10 }) {
        Column() {
          if (this.doneSegment === 0) {
            if (this.doneSections.length === 0) {
              Column() {
                this.EmptyHint('这里还是空的', '勾选完成的待办会出现在这里')
              }
              .width('100%')
              .padding({ top: this.doneTitleHeight })
            } else {
              List({ space: 8 }) {
                ForEach(this.doneRows, (row: TodoRow) => {
                  if (row.kind === 0) {
                    ListItem() {
                      this.TodoGroupHeader(row)
                    }
                  } else if (row.item !== null) {
                    this.TaskListItem(row.item as TodoItem, false)
                  }
                }, (row: TodoRow) => row.key)
              }
              .width('100%')
              .layoutWeight(1)
              .scrollBar(BarState.Auto)
              .contentStartOffset(this.doneTitleHeight)
              .contentEndOffset(LIST_END_SPACE)
            }
          } else {
            if (this.archivedSections.length === 0) {
              Column() {
                this.EmptyHint('还没有归档', '左滑待办或已完成条目点「归档」')
              }
              .width('100%')
              .padding({ top: this.doneTitleHeight })
            } else {
              List({ space: 8 }) {
                ForEach(this.archivedRows, (row: TodoRow) => {
                  if (row.kind === 0) {
                    ListItem() {
                      this.TodoGroupHeader(row)
                    }
                  } else if (row.item !== null) {
                    this.TaskListItem(row.item as TodoItem, true)
                  }
                }, (row: TodoRow) => row.key)
              }
              .width('100%')
              .layoutWeight(1)
              .scrollBar(BarState.Auto)
              .contentStartOffset(this.doneTitleHeight)
              .contentEndOffset(LIST_END_SPACE)
            }
          }
        }
        .layoutWeight(1)
        .width('100%')

        if (this.doneSegment === 0) {
          Row({ space: 8 }) {
            Button('归档已完成')
              .fontSize(12)
              .height(34)
              .layoutWeight(1)
              .backgroundColor($r('app.color.qt_surface_alt'))
              .fontColor($r('app.color.qt_text'))
              .onClick(() => TodoStore.getInstance().archiveDone())
            Button(this.confirmClearDoneArmed ? '确认清除已完成' : '清除已完成')
              .fontSize(12)
              .height(34)
              .layoutWeight(1)
              .backgroundColor($r('app.color.qt_danger_soft'))
              .fontColor($r('app.color.qt_danger'))
              .onClick(() => this.confirmClearDone())
          }
          .width('100%')
        }
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16, top: 0, bottom: 0 })
      .backgroundColor($r('app.color.qt_bg'))
    }
    .title({ builder: this.DoneTitleBar, height: this.doneTitleHeight }, {
      barStyle: BarStyle.STACK,
      scrollEffectOptions: {
        scrollEffectType: ScrollEffectType.GRADUAL_BLUR
      }
    })
    .hideToolBar(true)
    .width('100%')
    .height('100%')
  }

  @Builder
  private InboxBlock() {
    Column({ space: 10 }) {
      Row() {
        Text(`分享收件箱（${this.inboxItems.length}）`)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.qt_text'))
          .layoutWeight(1)
        Button('刷新')
          .fontSize(12)
          .height(28)
          .backgroundColor(Color.Transparent)
          .fontColor(this.pal().brand)
          .onClick(() => this.refreshInbox())
      }
      .width('100%')

      if (this.inboxItems.length === 0) {
        Text('暂时没有收到分享')
          .fontSize(12)
          .fontColor($r('app.color.qt_sub'))
          .width('100%')
      } else {
        ForEach(this.inboxItems, (item: InboxItem) => {
          Column({ space: 6 }) {
            Text(`来自 @${item.from} · ${item.kind === 'tag' ? '#' + item.tag + '（' + item.count + ' 条）' : item.title}`)
              .fontSize(13)
              .fontColor($r('app.color.qt_text'))
              .maxLines(2)
              .width('100%')
            Row({ space: 8 }) {
              Button('导入')
                .fontSize(12)
                .height(28)
                .backgroundColor(this.pal().brand)
                .onClick(() => this.importInboxItem(item))
              Button('忽略')
                .fontSize(12)
                .height(28)
                .backgroundColor($r('app.color.qt_surface_alt'))
                .fontColor($r('app.color.qt_sub'))
                .onClick(() => this.dismissInboxItem(item))
            }
            .width('100%')
          }
          .width('100%')
          .padding(10)
          .backgroundColor($r('app.color.qt_bg'))
          .borderRadius(10)
        }, (item: InboxItem) => item.id)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(14)
    .backgroundColor($r('app.color.qt_surface'))
    .borderRadius(16)
  }

  @Builder
  private TagRulesBlock() {
    Column({ space: 10 }) {
      Row() {
        Text(`自动标签规则（${this.tagRules.length}）`)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.qt_text'))
          .layoutWeight(1)
        Button('应用到全部')
          .fontSize(12)
          .height(28)
          .backgroundColor(Color.Transparent)
          .fontColor(this.pal().brand)
          .onClick(() => TodoStore.getInstance().applyTagRules())
      }
      .width('100%')

      ForEach(this.tagRules, (rule: TagRule) => {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text('#' + rule.tag + ' ← ' + rule.terms.join('、'))
              .fontSize(12)
              .fontColor($r('app.color.qt_text'))
              .maxLines(2)
            Text(rule.fields.join(' + ')).fontSize(10).fontColor($r('app.color.qt_sub'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Button('删除')
            .fontSize(11)
            .height(26)
            .backgroundColor($r('app.color.qt_danger_soft'))
            .fontColor($r('app.color.qt_danger'))
            .onClick(() => this.removeTagRule(rule.id))
        }
        .width('100%')
        .padding(8)
        .backgroundColor($r('app.color.qt_bg'))
        .borderRadius(8)
      }, (rule: TagRule) => rule.id)

      TextInput({ text: this.ruleTag, placeholder: '标签名，如 工作' })
        .width('100%')
        .height(40)
        .backgroundColor($r('app.color.qt_bg'))
        .onChange((v: string) => {
          this.ruleTag = v;
        })
      TextInput({ text: this.ruleTerms, placeholder: '关键词，用逗号或空格分隔' })
        .width('100%')
        .height(40)
        .backgroundColor($r('app.color.qt_bg'))
        .onChange((v: string) => {
          this.ruleTerms = v;
        })
      Row({ space: 6 }) {
        ForEach(['标题+进度', '仅标题', '仅进度'], (label: string, idx: number) => {
          Button(label)
            .fontSize(11)
            .height(30)
            .layoutWeight(1)
            .backgroundColor(this.ruleFields === idx ? this.pal().brand : $r('app.color.qt_bg'))
            .fontColor(this.ruleFields === idx ? this.pal().onBrand : $r('app.color.qt_sub'))
            .onClick(() => {
              this.ruleFields = idx;
            })
        }, (label: string) => label)
      }
      .width('100%')
      Button('添加 / 更新规则')
        .width('100%')
        .height(38)
        .backgroundColor(this.pal().brand)
        .onClick(() => this.addTagRule())
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(14)
    .backgroundColor($r('app.color.qt_surface'))
    .borderRadius(16)
  }

  @Builder
  private SettingRow(title: string, subtitle: string, key: string) {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Text(title)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.qt_text'))
          .maxLines(1)
        Text(subtitle)
          .fontSize(11)
          .fontColor($r('app.color.qt_sub'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text('›')
        .fontSize(20)
        .fontColor($r('app.color.qt_sub'))
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 14, bottom: 14 })
    .backgroundColor($r('app.color.qt_surface'))
    .borderRadius(14)
    .border({ width: 0.6, color: $r('app.color.qt_border') })
    .onClick(() => this.navStack.pushPath({ name: 'setting', param: { key: key } as SettingRouteParam }))
  }

  @Builder
  private SettingsTitleBar() {
    Column() {
      Column({ space: 4 }) {
        Text('我的')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.qt_text'))
          .width('100%')
        Text(`待办 ${this.stats.active} · 高优 ${this.stats.high} · 已完成 ${this.stats.done} · 已归档 ${this.stats.archived} · ${todayLabel(this.nowApple)}`)
          .fontSize(12)
          .fontColor($r('app.color.qt_sub'))
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      .borderRadius(18)
      .backgroundColor(this.materialSupported ? Color.Transparent : $r('app.color.qt_surface'))
      .systemMaterial(this.materialSupported ? this.titleCardMaterial : undefined)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 6, bottom: 6 })
  }

  @Builder
  private SettingsPanel() {
    Navigation(this.settingsStack) {
      List({ space: 12 }) {
        ListItem() {
          this.SettingRow('外观与主题',
            `主题：${QT_THEME_NAMES[Math.max(0, Math.min(2, this.themeMode))]} · 强调色：${QT_ACCENT_NAMES[Math.max(0, Math.min(3, this.accent))]}`,
            'appearance')
        }
        ListItem() {
          this.SettingRow('同步与账号',
            this.syncUser.length > 0 ? `@${this.syncUser} · ${this.autoSync ? '自动同步' : '手动同步'}` : '未设置用户名，点此配置',
            'sync')
        }
        ListItem() {
          this.SettingRow('分享收件箱', `收到 ${this.inboxItems.length} 条分享 · 导入或忽略`, 'inbox')
        }
        ListItem() {
          this.SettingRow('自动标签规则', `已配置 ${this.tagRules.length} 条关键词规则`, 'rules')
        }
        ListItem() {
          this.SettingRow('空间化与说明', '沉浸光感、悬浮导航、握姿状态与同步规则', 'about')
        }
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16 })
      .scrollBar(BarState.Off)
      .contentStartOffset(this.settingsTitleHeight)
      .contentEndOffset(LIST_END_SPACE)
      .backgroundColor($r('app.color.qt_bg'))
    }
    .title({ builder: this.SettingsTitleBar, height: this.settingsTitleHeight }, {
      barStyle: BarStyle.STACK,
      scrollEffectOptions: {
        scrollEffectType: ScrollEffectType.GRADUAL_BLUR
      }
    })
    .hideToolBar(true)
    .width('100%')
    .height('100%')
  }

  @Builder
  private AppearancePage() {
    List() {
      ListItem() {
        Column({ space: 14 }) {
          Column({ space: 8 }) {
            Text('主题')
              .fontSize(13)
              .fontColor($r('app.color.qt_sub'))
              .width('100%')
            Row({ space: 8 }) {
              ForEach(QT_THEME_NAMES, (label: string, idx: number) => {
                Button(label)
                  .fontSize(13)
                  .fontWeight(this.themeMode === idx ? FontWeight.Bold : FontWeight.Medium)
                  .height(38)
                  .layoutWeight(1)
                  .borderRadius(10)
                  .backgroundColor(this.themeMode === idx ? this.pal().brand : $r('app.color.qt_surface'))
                  .fontColor(this.themeMode === idx ? this.pal().onBrand : $r('app.color.qt_text'))
                  .onClick(() => this.selectTheme(idx))
              }, (label: string) => label)
            }
            .width('100%')
          }

          Column({ space: 8 }) {
            Text('强调色')
              .fontSize(13)
              .fontColor($r('app.color.qt_sub'))
              .width('100%')
            Row({ space: 8 }) {
              ForEach(QT_ACCENT_NAMES, (name: string, idx: number) => {
                Column({ space: 5 }) {
                  Circle({ width: 18, height: 18 })
                    .fill(qtAccentColor(this.darkMode, idx))
                  Text(name)
                    .fontSize(11)
                    .fontWeight(this.accent === idx ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.accent === idx ? this.pal().brand : $r('app.color.qt_sub'))
                }
                .layoutWeight(1)
                .height(58)
                .justifyContent(FlexAlign.Center)
                .borderRadius(12)
                .backgroundColor($r('app.color.qt_surface'))
                .border({
                  width: this.accent === idx ? 1.5 : 0.6,
                  color: this.accent === idx ? this.pal().brand : $r('app.color.qt_border')
                })
                .onClick(() => this.selectAccent(idx))
              }, (name: string) => name)
            }
            .width('100%')
          }

          Column({ space: 10 }) {
            Text('预览')
              .fontSize(11)
              .fontColor($r('app.color.qt_sub'))
              .width('100%')
            Row({ space: 8 }) {
              Toggle({ type: ToggleType.Checkbox, isOn: true })
                .selectedColor(this.pal().brand)
                .enabled(false)
              Column({ space: 4 }) {
                Text('待办标题')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.qt_text'))
                Row({ space: 6 }) {
                  Text('高')
                    .fontSize(10)
                    .fontColor($r('app.color.qt_danger'))
                    .backgroundColor($r('app.color.qt_danger_soft'))
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .borderRadius(4)
                  Text('#标签')
                    .fontSize(10)
                    .fontColor(this.pal().brand)
                  Text('今天')
                    .fontSize(10)
                    .fontColor($r('app.color.qt_warn'))
                }
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            Row({ space: 8 }) {
              Button('主要按钮')
                .fontSize(12)
                .height(32)
                .backgroundColor(this.pal().brand)
                .fontColor(this.pal().onBrand)
                .onClick(() => {
                })
              Button('次要按钮')
                .fontSize(12)
                .height(32)
                .backgroundColor($r('app.color.qt_surface_alt'))
                .fontColor($r('app.color.qt_text'))
                .onClick(() => {
                })
            }
            .width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.qt_surface'))
          .borderRadius(14)
          .border({ width: 0.6, color: $r('app.color.qt_border') })

          Text('配色与 macOS 端保持一致：青绿为默认强调色，可切换蓝色 / 紫色 / 橙色；浅色与深色分别使用对应的表面、卡片与文字颜色。')
            .fontSize(11)
            .fontColor($r('app.color.qt_sub'))
            .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 96 })
      }
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .backgroundColor($r('app.color.qt_bg'))
  }

  @Builder
  private SettingsDestination(name: string, param: Object) {
    NavDestination() {
      if (name === 'setting') {
        if ((param as SettingRouteParam).key === 'appearance') {
          this.AppearancePage()
        } else if ((param as SettingRouteParam).key === 'sync') {
          SyncSettingsPage({
            url: this.syncUrl,
            username: this.syncUser,
            autoSync: this.autoSync,
            statusText: this.syncStatusText,
            syncing: this.syncing,
            materialSupported: this.materialSupported,
            onSave: (url: string, user: string, autoSync: boolean) => this.saveSyncSettings(url, user, autoSync),
            onSyncNow: () => this.syncNowFromSettings()
          })
        } else if ((param as SettingRouteParam).key === 'inbox') {
          List() {
            ListItem() {
              Column({ space: 12 }) {
                this.InboxBlock()
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 96 })
            }
          }
          .width('100%')
          .height('100%')
          .scrollBar(BarState.Off)
          .backgroundColor($r('app.color.qt_bg'))
        } else if ((param as SettingRouteParam).key === 'rules') {
          List() {
            ListItem() {
              Column({ space: 12 }) {
                this.TagRulesBlock()
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 96 })
            }
          }
          .width('100%')
          .height('100%')
          .scrollBar(BarState.Off)
          .backgroundColor($r('app.color.qt_bg'))
        } else {
          List() {
            ListItem() {
              Column({ space: 14 }) {
                Column({ space: 10 }) {
                  Text(`沉浸光感材质：${this.materialSupported ? '当前设备支持' : '当前设备算力档位不支持或不生效'}`)
                    .fontSize(13).fontColor($r('app.color.qt_text')).width('100%')
                  Text('悬浮导航：Tabs.barFloatingStyle（沉浸材质 + adaptToHandedness 智感握姿跟手）')
                    .fontSize(12).fontColor($r('app.color.qt_sub')).width('100%')
                  Text(`握姿状态（motion.holdingHandChanged）：${this.holdingText}`)
                    .fontSize(12).fontColor($r('app.color.qt_sub')).width('100%')
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')
                .padding(14)
                .backgroundColor($r('app.color.qt_surface'))
                .borderRadius(14)

                Column({ space: 10 }) {
                  Text('同步与数据边界')
                    .fontSize(14).fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.qt_text')).width('100%')
                  Text('同步规则：同 id 以较新的 updatedAt 为准；远端新增条目加入本地，远端缺失条目不删除本地。')
                    .fontSize(12).fontColor($r('app.color.qt_sub')).width('100%')
                  Text('删除仅作用于本机；现有同步协议没有删除墓碑字段，跨端删除同步需服务端扩展。')
                    .fontSize(12).fontColor($r('app.color.qt_sub')).width('100%')
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')
                .padding(14)
                .backgroundColor($r('app.color.qt_surface'))
                .borderRadius(14)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 96 })
            }
          }
          .width('100%')
          .height('100%')
          .scrollBar(BarState.Off)
          .backgroundColor($r('app.color.qt_bg'))
        }
      }
    }
    .title((param as SettingRouteParam).key === 'appearance' ? '外观与主题'
      : ((param as SettingRouteParam).key === 'sync' ? '同步与账号'
        : ((param as SettingRouteParam).key === 'inbox' ? '分享收件箱'
          : ((param as SettingRouteParam).key === 'rules' ? '自动标签规则' : '空间化与说明'))), {
      // NavDestination 标题栏属于官方生效范围，标题栏本体挂官方沉浸材质。
      systemMaterial: this.materialSupported ? this.pageTitleMaterial : undefined
    })
    .backgroundColor($r('app.color.qt_bg'))
  }

  @Builder
  private SheetBuilder() {
    if (this.sheetKind === 'todo') {
      TodoFormSheet({
        taskId: this.editingTaskId,
        onClose: () => this.closeSheet()
      })
    } else if (this.sheetKind === 'share') {
      ShareSheet({
        title: this.shareTitle,
        link: this.shareLink,
        friend: this.shareFriend,
        status: this.shareStatus,
        onCopy: () => this.copyShareLink(),
        onSend: (to: string) => this.deliverShare(to),
        onClose: () => this.closeSheet()
      })
    }
  }

  build() {
    Navigation(this.navStack) {
      Stack({ alignContent: this.holdingSide === 'left' ? Alignment.BottomStart : Alignment.BottomEnd }) {
        Tabs({ barPosition: BarPosition.End, controller: this.tabsController }) {
        TabContent() {
          this.TodoPanel()
        }
        .tabBar(new BottomTabBarStyle($r('app.media.ic_tab_todo'), '待办'))

        TabContent() {
          this.TagsPanel()
        }
        .tabBar(new BottomTabBarStyle($r('app.media.ic_tab_tag'), '标签'))

        TabContent() {
          this.DonePanel()
        }
        .tabBar(new BottomTabBarStyle($r('app.media.ic_tab_done'), '完成'))

        TabContent() {
          this.SettingsPanel()
        }
        .tabBar(new BottomTabBarStyle($r('app.media.ic_tab_me'), '我的'))
      }
      .width('100%')
      .height('100%')
      .vertical(false)
      .barOverlap(true)
      .barPosition(BarPosition.End)
      .onChange((index: number) => {
        this.currentTab = index;
        if (index === 3) {
          this.refreshInbox();
        }
      })
      .barFloatingStyle({
        barWidth: {
          smallBarWidth: 300,
          mediumBarWidth: 380,
          largeBarWidth: 420
        },
        barSideMargin: 16,
        barBottomMargin: 12,
        maskColor: Color.Transparent,
        maskHeight: 0,
        adaptToHandedness: true,
        systemMaterial: this.materialSupported ? this.tabMaterial : undefined
      } as FloatingTabBarStyle)

      // Follows holding hand via MultimodalAwarenessKit, kept above the floating bottom bar.
      Button('+')
        .width(54)
        .height(54)
        .fontSize(28)
        .fontColor(this.pal().onBrand)
        .backgroundColor(this.pal().brand)
        .borderRadius(27)
        .shadow({ radius: 12, color: '#26000000', offsetX: 0, offsetY: 4 })
        .margin({ left: 24, right: 24, bottom: 98 })
        .onClick(() => this.openAddSheet())
      }
      .width('100%')
      .height('100%')
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }
    .mode(NavigationMode.Auto)
    .hideTitleBar(true)
    .navDestination(this.SettingsDestination)
    .width('100%')
    .height('100%')
    .bindSheet(this.showSheet, this.SheetBuilder(), {
      height: this.sheetKind === 'todo' ? SheetSize.FIT_CONTENT : SheetSize.MEDIUM,
      title: this.sheetKind === 'todo'
        ? { title: this.editingTaskId.length > 0 ? '编辑待办' : '添加待办' }
        : undefined,
      dragBar: true,
      showClose: true,
      // 半模态转场属于官方「弹窗类接口」，材质可在全页面生效；材质由半模态背板承载。
      systemMaterial: this.materialSupported ? this.sheetMaterial : undefined,
      onWillDismiss: (action: DismissSheetAction) => {
        action.dismiss();
        this.closeSheet();
      }
    })
  }
}
