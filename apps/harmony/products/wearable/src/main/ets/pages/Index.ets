import {
  ArcButton,
  ArcButtonOptions,
  ArcButtonPosition,
  ArcButtonStyleMode,
  ArcList,
  ArcListItem,
  ColorMetrics,
  LengthMetrics,
  uiMaterial
} from '@kit.ArkUI';
import { inputMethod } from '@kit.IMEKit';
import { APPLE_EPOCH_OFFSET, TodoItem, TodoStore, TodoSyncService, deadlineInfo } from 'common';

interface WearTaskRow {
  id: string;
  title: string;
  done: boolean;
  importance: number;
  meta: string;
  overdue: boolean;
  today: boolean;
  completedLabel: string;
}

interface UndoState {
  id: string;
  actionText: string;
}

const CARD_BORDER: string = '#24FFFFFF';
const ACCENT_BLUE: string = '#6E9BFF';
const TEXT_SECONDARY: string = '#AEBBD6';

@Entry
@Component
struct Index {
  @State rows: WearTaskRow[] = [];
  @State doneRows: WearTaskRow[] = [];
  @State highCount: number = 0;
  @State doneCount: number = 0;
  @State statusText: string = '';
  @State mode: string = 'list';
  @State newTitle: string = '';
  @State newImportance: number = 1;
  @State serverUrl: string = '';
  @State username: string = '';
  @State autoSync: boolean = true;
  @State undo: UndoState | null = null;
  @State pendingConfirm: WearTaskRow | null = null;
  @State pendingDelete: WearTaskRow | null = null;
  @State inputFocused: boolean = false;

  private readonly listScroller: Scroller = new Scroller();
  // Toggle 属于官方明确「全页面生效」沉浸光感的组件，实例复用避免每次 build 重算。
  private readonly toggleMaterial: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial({
    style: uiMaterial.ImmersiveStyle.THIN,
    interactive: true
  });
  private undoTimer: number = 0;
  private unsubscribeStore: (() => void) | null = null;

  aboutToAppear(): void {
    const store: TodoStore = TodoStore.getInstance();
    this.serverUrl = store.getBaseUrl();
    this.username = store.getUsername();
    this.autoSync = store.getAutoSync();
    this.reload();
    this.unsubscribeStore = store.subscribe((source: string) => {
      this.reload();
      if (source === 'local') {
        TodoSyncService.getInstance().scheduleSync(store, (text: string, busy: boolean) => {
          this.statusText = text;
          if (!busy) {
            this.reload();
          }
        });
      }
    });
    if (this.autoSync && this.username.trim().length > 0) {
      this.syncNow();
    }
    this.requestListFocus();
  }

  aboutToDisappear(): void {
    this.clearUndo();
    if (this.unsubscribeStore !== null) {
      this.unsubscribeStore();
      this.unsubscribeStore = null;
    }
  }

  /** 系统返回键/返回手势：先关确认弹窗，再退输入法退出二级页，避免“返回又弹键盘”。 */
  onBackPress(): boolean {
    if (this.pendingDelete !== null) {
      this.pendingDelete = null;
      this.requestListFocus();
      return true;
    }
    if (this.pendingConfirm !== null) {
      this.pendingConfirm = null;
      this.requestListFocus();
      return true;
    }
    if (this.mode === 'add') {
      this.statusText = '';
      this.switchMode('list');
      return true;
    }
    if (this.mode === 'settings') {
      this.saveSettings();
      this.statusText = '';
      this.switchMode('list');
      return true;
    }
    if (this.mode === 'done') {
      this.switchMode('list');
      return true;
    }
    return false;
  }

  private hideKeyboard(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (error) {
      // 焦点未激活时忽略
    }
    try {
      inputMethod.getController().stopInputSession().catch(() => {
      });
    } catch (error) {
      // 无输入法会话时忽略
    }
  }

  /** 官方 FAQ：表冠事件只发给获焦组件；if/else 与输入框会抢焦点，需主动归还给 ArcList。 */
  private requestListFocus(): void {
    const targetId: string = 'wearArcList_' + this.mode;
    setTimeout(() => {
      try {
        this.getUIContext().getFocusController().requestFocus(targetId);
      } catch (error) {
        // 视图尚未挂载时忽略，onAppear 会再次请求
      }
    }, 80);
  }

  private switchMode(next: string): void {
    this.hideKeyboard();
    this.inputFocused = false;
    this.pendingConfirm = null;
    this.pendingDelete = null;
    this.mode = next;
    this.requestListFocus();
  }

  private reload(): void {
    const store: TodoStore = TodoStore.getInstance();
    const now: number = Date.now() / 1000 - APPLE_EPOCH_OFFSET;
    const all: TodoItem[] = store.getAllSnapshot();
    const active: TodoItem[] = all.filter((t: TodoItem) => !t.done && !t.archived);
    const finished: TodoItem[] = all.filter((t: TodoItem) => t.done && !t.archived);
    active.sort((a: TodoItem, b: TodoItem) => {
      if (a.importance !== b.importance) {
        return a.importance - b.importance;
      }
      const ad: number = a.deadline ?? Number.MAX_VALUE;
      const bd: number = b.deadline ?? Number.MAX_VALUE;
      if (ad !== bd && ad <= now + 86400 * 7) {
        return ad - bd;
      }
      return b.updatedAt - a.updatedAt;
    });
    finished.sort((a: TodoItem, b: TodoItem) => (b.completedAt ?? b.updatedAt) - (a.completedAt ?? a.updatedAt));

    let high: number = 0;
    const activeRows: WearTaskRow[] = active.map((t: TodoItem) => {
      if (t.importance === 0) {
        high++;
      }
      const due = deadlineInfo(t.deadline, now);
      const tagText: string = t.tags.length > 0 ? '#' + t.tags[0] : '';
      const meta: string = due.label.length > 0
        ? (tagText.length > 0 ? `${tagText} · ${due.label}` : due.label)
        : tagText;
      const r: WearTaskRow = {
        id: t.id,
        title: t.title,
        done: t.done,
        importance: t.importance,
        meta: meta,
        overdue: due.overdue,
        today: due.today,
        completedLabel: ''
      };
      return r;
    });
    const doneRows: WearTaskRow[] = finished.map((t: TodoItem) => {
      const r: WearTaskRow = {
        id: t.id,
        title: t.title,
        done: t.done,
        importance: t.importance,
        meta: '',
        overdue: false,
        today: false,
        completedLabel: this.formatCompleted(t.completedAt, now)
      };
      return r;
    });
    this.rows = activeRows;
    this.doneRows = doneRows;
    this.highCount = high;
    this.doneCount = doneRows.length;
  }

  private formatCompleted(completedAt: number | null, now: number): string {
    if (completedAt === null) {
      return '已完成';
    }
    const diff: number = Math.max(0, Math.floor(now - completedAt));
    if (diff < 60) {
      return '刚刚完成';
    }
    if (diff < 3600) {
      return `${Math.floor(diff / 60)} 分钟前`;
    }
    if (diff < 86400) {
      return `${Math.floor(diff / 3600)} 小时前`;
    }
    return `${Math.floor(diff / 86400)} 天前`;
  }

  private clearUndo(): void {
    if (this.undoTimer !== 0) {
      clearTimeout(this.undoTimer);
      this.undoTimer = 0;
    }
    this.undo = null;
  }

  private showUndo(id: string, actionText: string): void {
    this.clearUndo();
    this.undo = { id: id, actionText: actionText };
    this.undoTimer = setTimeout(() => {
      this.undo = null;
      this.undoTimer = 0;
    }, 6000);
  }

  private performUndo(): void {
    const pending: UndoState | null = this.undo;
    if (pending === null) {
      return;
    }
    TodoStore.getInstance().toggleDone(pending.id);
    this.clearUndo();
    this.statusText = '';
  }

  /** 防误触：点任务先弹实底确认卡，完成/恢复后仍保留 6 秒撤销。 */
  private requestToggle(item: WearTaskRow): void {
    this.pendingConfirm = item;
  }

  private confirmPending(): void {
    const pending: WearTaskRow | null = this.pendingConfirm;
    if (pending === null) {
      return;
    }
    TodoStore.getInstance().toggleDone(pending.id);
    this.showUndo(pending.id, pending.done ? '已恢复为待办' : '已标记完成');
    this.pendingConfirm = null;
    this.requestListFocus();
  }

  private confirmDeletePending(): void {
    const pending: WearTaskRow | null = this.pendingDelete;
    if (pending === null) {
      return;
    }
    TodoStore.getInstance().removeLocal(pending.id);
    this.pendingDelete = null;
    this.statusText = '已删除';
    this.requestListFocus();
  }

  private saveSettings(): void {
    TodoStore.getInstance().saveSyncSettings(this.serverUrl.trim(), this.username.trim(), this.autoSync);
    this.statusText = '设置已保存';
  }

  private syncNow(): void {
    if (this.username.trim().length === 0 || this.serverUrl.trim().length === 0) {
      this.statusText = '请先设置服务器地址与用户名';
      this.switchMode('settings');
      return;
    }
    this.saveSettings();
    this.statusText = '同步中…';
    TodoSyncService.getInstance().syncNow(TodoStore.getInstance(), (text: string, busy: boolean) => {
      this.statusText = text;
      if (!busy) {
        this.reload();
      }
    });
  }

  private addTask(): void {
    const title: string = this.newTitle.trim();
    if (title.length === 0) {
      this.statusText = '请输入待办内容';
      return;
    }
    if (TodoStore.getInstance().addTask(title, this.newImportance)) {
      this.newTitle = '';
      this.statusText = '';
      this.switchMode('list');
      this.reload();
    } else {
      this.statusText = '添加失败，请重试';
    }
  }

  private priorityColor(importance: number): ResourceColor {
    if (importance === 0) {
      return $r('app.color.qt_danger');
    }
    if (importance === 1) {
      return $r('app.color.qt_warn');
    }
    return ACCENT_BLUE;
  }

  @Builder
  private AmbientBackground() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#070A16')
        .linearGradient({
          angle: 145,
          colors: [[0x0E1733, 0], [0x0A0D20, 0.52], [0x130E28, 1]]
        })
      Circle({ width: 190, height: 190 })
        .fill('#2F6BFF')
        .opacity(0.20)
        .blur(52)
        .offset({ x: -60, y: -78 })
      Circle({ width: 170, height: 170 })
        .fill('#8B5CF6')
        .opacity(0.16)
        .blur(56)
        .offset({ x: 72, y: 86 })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private ActionRow(label: string, sub: string, onClick: () => void) {
    ArcListItem() {
      Row({ space: 6 }) {
        Text(label)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
        if (sub.length > 0) {
          Text(sub)
            .fontSize(8)
            .fontColor(TEXT_SECONDARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .width('88%')
      .height(30)
      .padding({ left: 14, right: 14 })
      .justifyContent(sub.length > 0 ? FlexAlign.SpaceBetween : FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .borderRadius(15)
      .backgroundColor('#14FFFFFF')
      .linearGradient({
        angle: 135,
        colors: [[0x26FFFFFF, 0], [0x0AFFFFFF, 1]]
      })
      .border({ width: 0.6, color: CARD_BORDER })
      .backgroundBlurStyle(BlurStyle.Thin, {
        colorMode: ThemeColorMode.DARK,
        adaptiveColor: AdaptiveColor.DEFAULT
      })
      .onClick(() => onClick())
    }
    .autoScale(true)
  }

  @Builder
  private TaskRow(item: WearTaskRow, isDone: boolean) {
    ArcListItem() {
      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Circle({ width: 5, height: 5 })
            .fill(isDone ? '#4ADE80' : this.priorityColor(item.importance))
          Text(item.title)
            .fontSize(12)
            .fontWeight(isDone ? FontWeight.Normal : FontWeight.Medium)
            .fontColor(isDone ? '#A7B4CE' : Color.White)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .textAlign(TextAlign.Start)
            .layoutWeight(1)
        }
        .width('100%')
        .justifyContent(FlexAlign.Start)
        .alignItems(VerticalAlign.Center)

        if (isDone) {
          Text(item.completedLabel)
            .fontSize(8)
            .fontColor('#7FE0A8')
            .maxLines(1)
        } else if (item.meta.length > 0) {
          Text(item.meta)
            .fontSize(8)
            .fontColor(item.overdue ? $r('app.color.qt_danger')
              : (item.today ? $r('app.color.qt_warn') : TEXT_SECONDARY))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .width('90%')
      .height(46)
      .padding({ left: 12, right: 12 })
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Start)
      .borderRadius(21)
      .backgroundColor('#14FFFFFF')
      .linearGradient({
        angle: 135,
        colors: [[0x26FFFFFF, 0], [0x0AFFFFFF, 1]]
      })
      .border({ width: 0.6, color: CARD_BORDER })
      .backgroundBlurStyle(BlurStyle.Thin, {
        colorMode: ThemeColorMode.DARK,
        adaptiveColor: AdaptiveColor.DEFAULT
      })
      .onClick(() => this.requestToggle(item))
    }
    .autoScale(true)
    .swipeAction({
      end: {
        builder: () => {
          this.TaskSwipeActions(item, isDone)
        }
      }
    })
  }

  @Builder
  private WatchSwipeButton(label: string, danger: boolean, onTap: () => void) {
    Text(label)
      .fontSize(10)
      .fontWeight(FontWeight.Bold)
      .fontColor(Color.White)
      .width(44)
      .height(34)
      .textAlign(TextAlign.Center)
      .borderRadius(17)
      .backgroundColor(danger ? '#B33A4358' : '#B33D64D8')
      .border({ width: 0.6, color: CARD_BORDER })
      .onClick(() => onTap())
  }

  /** 手表左滑待办露出操作项：完成/恢复、归档（待办）、删除。 */
  @Builder
  private TaskSwipeActions(item: WearTaskRow, isDone: boolean) {
    Row({ space: 4 }) {
      this.WatchSwipeButton(isDone ? '恢复' : '完成', false, () => this.requestToggle(item))
      if (!isDone) {
        this.WatchSwipeButton('归档', false, () => {
          TodoStore.getInstance().toggleArchive(item.id);
          this.requestListFocus();
        })
      }
      this.WatchSwipeButton('删除', true, () => {
        this.pendingDelete = item;
        this.requestListFocus();
      })
    }
    .height('100%')
    .padding({ left: 8 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private CompactHeader(title: string, sub: string) {
    ArcListItem() {
      Column({ space: 1 }) {
        Text(title)
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .maxLines(1)
        if (sub.length > 0) {
          Text(sub)
            .fontSize(8)
            .fontColor(TEXT_SECONDARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .textAlign(TextAlign.Center)
        }
      }
      .width('84%')
      .height(sub.length > 0 ? 30 : 24)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    }
    .autoScale(false)
  }

  @Builder
  private BackPill(onClick: () => void) {
    Text('‹ 返回')
      .fontSize(10)
      .fontWeight(FontWeight.Medium)
      .fontColor(Color.White)
      .width(54)
      .height(26)
      .textAlign(TextAlign.Center)
      .borderRadius(13)
      .backgroundColor('#1E2438')
      .border({ width: 0.6, color: CARD_BORDER })
      .onClick(() => onClick())
  }

  @Builder
  private TopEntry(label: string, onClick: () => void) {
    Text(label)
      .fontSize(10)
      .fontWeight(FontWeight.Medium)
      .fontColor(Color.White)
      .height(30)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .borderRadius(15)
      .backgroundColor('#14FFFFFF')
      .linearGradient({
        angle: 135,
        colors: [[0x26FFFFFF, 0], [0x0AFFFFFF, 1]]
      })
      .border({ width: 0.6, color: CARD_BORDER })
      .backgroundBlurStyle(BlurStyle.Thin, {
        colorMode: ThemeColorMode.DARK,
        adaptiveColor: AdaptiveColor.DEFAULT
      })
      .onClick(() => onClick())
  }

  /** 顶部并排入口：已完成（左）与设置（右），一进来在初始视图之外，向下轻滑可见。 */
  @Builder
  private TopEntries() {
    ArcListItem() {
      Row({ space: 8 }) {
        this.TopEntry('✓ 已完成', () => {
          this.switchMode('done');
        })
        this.TopEntry('⚙ 设置', () => {
          this.statusText = '';
          this.switchMode('settings');
        })
      }
      .width('88%')
      .height(30)
      .alignItems(VerticalAlign.Center)
    }
    .autoScale(false)
  }

  @Builder
  private HomeTitle() {
    ArcListItem() {
      Text('QuickTodo')
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .fontColor(Color.White)
        .width('84%')
        .height(26)
        .textAlign(TextAlign.Center)
    }
    .autoScale(false)
  }

  @Builder
  private ListView() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 设置与已完成并排放在列表最上方、初始视图之外：一进来不变，向下滑动即可看到
      // initialIndex 随顶部入口项 +1，保持标题落在顶部红框弧区、待办紧接排列
      ArcList({ initialIndex: this.rows.length >= 2 ? 3 : 2, scroller: this.listScroller }) {
        this.TopEntries()

        this.HomeTitle()

        if (this.rows.length > 0) {
          ForEach(this.rows, (item: WearTaskRow) => {
            this.TaskRow(item, false)
          }, (item: WearTaskRow) => item.id)
        } else {
          ArcListItem() {
            Column({ space: 4 }) {
              Text('待办已清空')
                .fontSize(12)
                .fontColor(Color.White)
              Text('点下方「＋ 添加」新建，下滑可见已完成与设置')
                .fontSize(8)
                .fontColor(TEXT_SECONDARY)
                .textAlign(TextAlign.Center)
                .width('76%')
            }
            .width('84%')
            .height(54)
            .justifyContent(FlexAlign.Center)
          }
        }

        // ArcButton 悬浮于底部边缘，末尾留白避免最后一项被遮挡
        ArcListItem() {
          Column().width('100%').height(40)
        }
      }
      .width('100%')
      .height('100%')
      .space(LengthMetrics.vp(4))
      .digitalCrownSensitivity(CrownSensitivity.HIGH)
      .scrollBar(BarState.Auto)
      .fadingEdge(true)
      .focusable(true)
      .focusOnTouch(true)
      .defaultFocus(true)
      .id('wearArcList_list')
      .onAppear(() => this.requestListFocus())

      if (this.undo !== null) {
        this.UndoBar()
      }

      ArcButton({
        options: new ArcButtonOptions({
          position: ArcButtonPosition.BOTTOM_EDGE,
          styleMode: ArcButtonStyleMode.CUSTOM,
          backgroundColor: ColorMetrics.rgba(84, 112, 204, 0.56),
          fontColor: ColorMetrics.rgba(255, 255, 255, 0.95),
          pressedFontColor: ColorMetrics.rgba(255, 255, 255, 0.75),
          backgroundBlurStyle: BlurStyle.Thin,
          shadowEnabled: false,
          label: '＋ 添加',
          onClick: () => {
            this.newTitle = '';
            this.statusText = '';
            this.switchMode('add');
          }
        })
      })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private DoneView() {
    Stack({ alignContent: Alignment.Bottom }) {
      ArcList({ initialIndex: this.doneRows.length > 0 ? 1 : 0, scroller: this.listScroller }) {
        this.CompactHeader(`已完成 ${this.doneCount}`, '点任务可恢复为待办')

        ForEach(this.doneRows, (item: WearTaskRow) => {
          this.TaskRow(item, true)
        }, (item: WearTaskRow) => item.id)

        if (this.doneRows.length === 0) {
          ArcListItem() {
            Column({ space: 4 }) {
              Text('还没有已完成待办')
                .fontSize(12)
                .fontColor(Color.White)
              Text('在待办列表勾选后会显示在这里')
                .fontSize(8)
                .fontColor(TEXT_SECONDARY)
                .textAlign(TextAlign.Center)
                .width('76%')
            }
            .width('84%')
            .height(54)
            .justifyContent(FlexAlign.Center)
          }
        }

        ArcListItem() {
          Column().width('100%').height(40)
        }
      }
      .width('100%')
      .height('100%')
      .space(LengthMetrics.vp(4))
      .digitalCrownSensitivity(CrownSensitivity.HIGH)
      .scrollBar(BarState.Auto)
      .fadingEdge(true)
      .focusable(true)
      .focusOnTouch(true)
      .defaultFocus(true)
      .id('wearArcList_done')
      .onAppear(() => this.requestListFocus())

      if (this.undo !== null) {
        this.UndoBar()
      }

      ArcButton({
        options: new ArcButtonOptions({
          position: ArcButtonPosition.BOTTOM_EDGE,
          styleMode: ArcButtonStyleMode.CUSTOM,
          backgroundColor: ColorMetrics.rgba(84, 112, 204, 0.56),
          fontColor: ColorMetrics.rgba(255, 255, 255, 0.95),
          pressedFontColor: ColorMetrics.rgba(255, 255, 255, 0.75),
          backgroundBlurStyle: BlurStyle.Thin,
          shadowEnabled: false,
          label: '↩ 返回',
          onClick: () => {
            this.switchMode('list');
          }
        })
      })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private AddView() {
    // 添加页不用 ArcList：内容整体上移并固定，一进来就能看到输入框、优先级与返回/保存
    Column({ space: 6 }) {
      Row() {
        this.BackPill(() => {
          this.statusText = '';
          this.newTitle = '';
          this.switchMode('list');
        })
        Text(this.statusText.length > 0 ? this.statusText : '添加待办')
          .fontSize(this.statusText.length > 0 ? 9 : 11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.statusText.length > 0 ? ACCENT_BLUE : TEXT_SECONDARY)
          .maxLines(1)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
        Text('保存')
          .fontSize(10)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .width(50)
          .height(26)
          .textAlign(TextAlign.Center)
          .borderRadius(13)
          .backgroundColor(ACCENT_BLUE)
          .onClick(() => this.addTask())
      }
      .width('76%')
      .height(26)
      .justifyContent(FlexAlign.SpaceBetween)
      .alignItems(VerticalAlign.Center)

      TextInput({ text: this.newTitle, placeholder: '输入待办内容' })
        .width('80%')
        .height(38)
        .fontSize(11)
        .fontColor(Color.White)
        .placeholderColor(TEXT_SECONDARY)
        .backgroundColor('#1E2438')
        .border({ width: 0.6, color: CARD_BORDER })
        .borderRadius(16)
        .onChange((v: string) => {
          this.newTitle = v;
          if (this.statusText.length > 0) {
            this.statusText = '';
          }
        })
        .onFocus(() => {
          this.inputFocused = true;
        })
        .onBlur(() => {
          this.inputFocused = false;
        })

      Row({ space: 8 }) {
        ForEach(['高', '中', '低'], (label: string, idx: number) => {
          Text(label)
            .fontSize(10)
            .fontColor(Color.White)
            .width(44)
            .height(26)
            .textAlign(TextAlign.Center)
            .borderRadius(13)
            .backgroundColor(this.newImportance === idx ? ACCENT_BLUE : '#1E2438')
            .border({ width: 0.6, color: CARD_BORDER })
            .onClick(() => {
              this.newImportance = idx;
            })
        }, (label: string) => label)
      }
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding({
      top: this.inputFocused ? 8 : 34,
      bottom: this.inputFocused ? 0 : 76
    })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private SettingsView() {
    Stack({ alignContent: Alignment.Bottom }) {
      ArcList({ initialIndex: 1, scroller: this.listScroller }) {
        ArcListItem() {
          Column({ space: 2 }) {
            this.BackPill(() => {
              this.saveSettings();
              this.statusText = '';
              this.switchMode('list');
            })
            Text(this.statusText.length > 0 ? this.statusText : '同步设置')
              .fontSize(8)
              .fontColor(this.statusText.length > 0 ? ACCENT_BLUE : TEXT_SECONDARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .height(44)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }
        .autoScale(false)

        ArcListItem() {
          Column({ space: 4 }) {
            Text('服务器地址')
              .fontSize(8)
              .fontColor(TEXT_SECONDARY)
              .alignSelf(ItemAlign.Start)
            TextInput({ text: this.serverUrl, placeholder: 'https://quicktodo.askhow.top' })
              .width('100%')
              .height(32)
              .fontSize(9)
              .fontColor(Color.White)
              .placeholderColor(TEXT_SECONDARY)
              .backgroundColor('#1E2438')
              .border({ width: 0.6, color: CARD_BORDER })
              .borderRadius(14)
              .onChange((v: string) => {
                this.serverUrl = v;
              })

            Text('用户名')
              .fontSize(8)
              .fontColor(TEXT_SECONDARY)
              .alignSelf(ItemAlign.Start)
            TextInput({ text: this.username, placeholder: '与手机/桌面一致' })
              .width('100%')
              .height(32)
              .fontSize(10)
              .fontColor(Color.White)
              .placeholderColor(TEXT_SECONDARY)
              .backgroundColor('#1E2438')
              .border({ width: 0.6, color: CARD_BORDER })
              .borderRadius(14)
              .onChange((v: string) => {
                this.username = v;
              })

            Row({ space: 8 }) {
              Text('自动同步')
                .fontSize(10)
                .fontColor(Color.White)
              Toggle({ type: ToggleType.Switch, isOn: this.autoSync })
                .selectedColor(ACCENT_BLUE)
                .systemMaterial(this.toggleMaterial)
                .onChange((on: boolean) => {
                  this.autoSync = on;
                  this.saveSettings();
                })
            }
            .width('100%')
            .height(28)
            .justifyContent(FlexAlign.SpaceBetween)
            .alignItems(VerticalAlign.Center)
          }
          .width('82%')
          .padding({ top: 4, bottom: 4 })
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }
        .autoScale(false)

        this.ActionRow('立即同步', '', () => {
          this.syncNow();
        })

        ArcListItem() {
          Column().width('100%').height(40)
        }
      }
      .width('100%')
      .height('100%')
      .space(LengthMetrics.vp(4))
      .digitalCrownSensitivity(CrownSensitivity.HIGH)
      .scrollBar(BarState.Auto)
      .fadingEdge(true)
      .focusable(true)
      .focusOnTouch(true)
      .defaultFocus(true)
      .id('wearArcList_settings')
      .onAppear(() => this.requestListFocus())

      ArcButton({
        options: new ArcButtonOptions({
          position: ArcButtonPosition.BOTTOM_EDGE,
          styleMode: ArcButtonStyleMode.CUSTOM,
          backgroundColor: ColorMetrics.rgba(84, 112, 204, 0.56),
          fontColor: ColorMetrics.rgba(255, 255, 255, 0.95),
          pressedFontColor: ColorMetrics.rgba(255, 255, 255, 0.75),
          backgroundBlurStyle: BlurStyle.Thin,
          shadowEnabled: false,
          label: '保存并返回',
          onClick: () => {
            this.saveSettings();
            this.statusText = '';
            this.switchMode('list');
          }
        })
      })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private UndoBar() {
    Row({ space: 6 }) {
      Text(this.undo !== null ? this.undo.actionText : '')
        .fontSize(10)
        .fontColor(Color.White)
      Text('撤销')
        .fontSize(10)
        .fontWeight(FontWeight.Bold)
        .fontColor(ACCENT_BLUE)
    }
    .width('74%')
    .height(28)
    .padding({ left: 12, right: 12 })
    .justifyContent(FlexAlign.SpaceBetween)
    .alignItems(VerticalAlign.Center)
    .borderRadius(14)
    .backgroundColor('#335A7BFF')
    .border({ width: 0.6, color: '#55A8C7FF' })
    .backgroundBlurStyle(BlurStyle.Thin, {
      colorMode: ThemeColorMode.DARK,
      adaptiveColor: AdaptiveColor.DEFAULT
    })
    .margin({ bottom: 52 })
    .onClick(() => this.performUndo())
  }

  @Builder
  private ConfirmOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      // 无弹窗卡片：整屏背景模糊 + 轻压暗，直接在上面显示文字与操作按钮
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#33000000')
        .backdropBlur(26)
        .onClick(() => {
          this.pendingConfirm = null;
          this.requestListFocus();
        })

      Column({ space: 8 }) {
        Text(this.pendingConfirm !== null && this.pendingConfirm.done ? '恢复为待办？' : '标记完成？')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .textAlign(TextAlign.Center)
          .textShadow({ radius: 8, color: '#99000000', offsetY: 2 })
        Text(this.pendingConfirm !== null ? this.pendingConfirm.title : '')
          .fontSize(10)
          .fontColor('#E6EDF8')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(TextAlign.Center)
          .textShadow({ radius: 6, color: '#99000000', offsetY: 1 })
        Row({ space: 12 }) {
          Text('取消')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .width(66)
            .height(30)
            .textAlign(TextAlign.Center)
            .borderRadius(15)
            .backgroundColor('#2EFFFFFF')
            .border({ width: 0.6, color: '#40FFFFFF' })
            .onClick(() => {
              this.pendingConfirm = null;
              this.requestListFocus();
            })
          Text(this.pendingConfirm !== null && this.pendingConfirm.done ? '恢复' : '标记完成')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(Color.White)
            .width(78)
            .height(30)
            .textAlign(TextAlign.Center)
            .borderRadius(15)
            .backgroundColor(this.pendingConfirm !== null && this.pendingConfirm.done ? '#CC2E9E6B' : '#CC5B84E8')
            .border({ width: 0.6, color: '#66FFFFFF' })
            .onClick(() => this.confirmPending())
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .margin({ top: 4 })
      }
      .width('82%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .onClick(() => {
      })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private DeleteOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#33000000')
        .backdropBlur(26)
        .onClick(() => {
          this.pendingDelete = null;
          this.requestListFocus();
        })

      Column({ space: 8 }) {
        Text('删除待办？')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .textAlign(TextAlign.Center)
          .textShadow({ radius: 8, color: '#99000000', offsetY: 2 })
        Text(this.pendingDelete !== null ? this.pendingDelete.title : '')
          .fontSize(10)
          .fontColor('#E6EDF8')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(TextAlign.Center)
          .textShadow({ radius: 6, color: '#99000000', offsetY: 1 })
        Row({ space: 12 }) {
          Text('取消')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .width(66)
            .height(30)
            .textAlign(TextAlign.Center)
            .borderRadius(15)
            .backgroundColor('#2EFFFFFF')
            .border({ width: 0.6, color: '#40FFFFFF' })
            .onClick(() => {
              this.pendingDelete = null;
              this.requestListFocus();
            })
          Text('删除')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(Color.White)
            .width(66)
            .height(30)
            .textAlign(TextAlign.Center)
            .borderRadius(15)
            .backgroundColor('#CCD94A52')
            .border({ width: 0.6, color: '#66FFFFFF' })
            .onClick(() => this.confirmDeletePending())
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .margin({ top: 4 })
      }
      .width('82%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .onClick(() => {
      })
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      this.AmbientBackground()

      if (this.mode === 'add') {
        this.AddView()
      } else if (this.mode === 'settings') {
        this.SettingsView()
      } else if (this.mode === 'done') {
        this.DoneView()
      } else {
        this.ListView()
      }

      if (this.pendingDelete !== null) {
        this.DeleteOverlay()
      } else if (this.pendingConfirm !== null) {
        this.ConfirmOverlay()
      }
    }
    .width('100%')
    .height('100%')
  }
}
