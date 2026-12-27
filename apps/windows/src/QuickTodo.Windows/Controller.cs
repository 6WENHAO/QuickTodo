using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Media;
using Avalonia.Styling;
using Avalonia.Platform;
using Avalonia.Threading;
using QuickTodo.Windows.Ui;

namespace QuickTodo.Windows;

/// <summary>应用控制器：mac 版 AppDelegate + rebuild() 的移植。</summary>
public sealed class Controller
{
    private readonly IClassicDesktopStyleApplicationLifetime _lifetime;
    public Store Store { get; } = new();
    public SyncService Sync { get; }
    public Prefs P { get; private set; } = new();
    public bool Dark { get; private set; }
    public ViewAxis Axis { get; private set; } = ViewAxis.Deadline;
    public string? EditingId { get; private set; }
    public string? ExpandedId { get; private set; }
    public string? ExpandedCompletedTitle { get; private set; }
    private bool _completedFoldInitialized;
    private (string title, int imp, int dl)? _draft;
    private bool _hovered;
    private bool _temporaryVisible;
    private bool _settingsShowing;
    private bool _popupActive;
    private bool _didPresentUsernameSetup;
    private bool _exiting;
    private bool _firstRebuild = true;
    private DispatcherTimer? _updateTimer;
    private int? _popupAnchorX;
    private bool _menuOpen;
    private bool _modeChangedInSettings;
    private bool _suppressDeactivate;
    private DispatcherTimer? _hoverGuard;
    private DispatcherTimer? _hoverDebounce;
    private DispatcherTimer? _hoverTransition;
    private bool? _pendingHover;
    private long _popupHiddenAt;

    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential)]
    private struct WinPoint { public int X; public int Y; }
    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential)]
    private struct WinRect { public int Left; public int Top; public int Right; public int Bottom; }
    [System.Runtime.InteropServices.DllImport("user32.dll", SetLastError = true)]
    private static extern bool GetCursorPos(out WinPoint lpPoint);
    [System.Runtime.InteropServices.DllImport("user32.dll", SetLastError = true)]
    private static extern bool GetWindowRect(IntPtr hWnd, out WinRect lpRect);

    public PanelWindow Window { get; private set; } = null!;
    public RootView Root { get; private set; } = null!;
    public SettingsView? Settings { get; private set; }
    public RowCallbacks RowCb { get; }
    private TrayService? _tray;

    public List<SectionSpec> CurrentSpecs { get; private set; } = new();
    public HashSet<string> CollapsedIds { get; private set; } = new();
    public bool CanArchiveDone { get; private set; }
    public string CountText { get; private set; } = "";
    public List<InboxItem> InboxItems { get; private set; } = new();

    public Controller(IClassicDesktopStyleApplicationLifetime lifetime)
    {
        _lifetime = lifetime;
        Sync = new SyncService(Store);
        RowCb = new RowCallbacks
        {
            ToggleDone = id => ToggleDone(id),
            ToggleExpand = id => ToggleExpand(id),
            More = (id, anchor) => ShowRowMenu(id, anchor),
            ToggleStep = (tid, sid) => ToggleStep(tid, sid),
            DeleteStep = (tid, sid) => DeleteStep(tid, sid),
            AddStep = (tid, title) => AddStep(tid, title),
        };
        Sync.StatusChanged += () => Dispatcher.UIThread.Post(() => Settings?.RefreshSyncStatus());
        Sync.RemoteMerged += () => Dispatcher.UIThread.Post(() => Rebuild(syncAfter: false));
        Sync.RemoteTagRules += OnRemoteTagRules;
        Sync.RemoteInbox += OnRemoteInbox;
        Store.Changed += () => Sync.RequestSync();
    }

    // ---------- 启动 ----------

    public void Start()
    {
        Store.Load();
        P = Prefs.Load();
        Diag.Log("prefs loaded: floating=" + P.FloatingWindow + " view=" + P.ViewAxis + " tasks=" + Store.Items.Count);
        var devUser = Environment.GetEnvironmentVariable("QT_DEV_USER");
        if (!string.IsNullOrEmpty(devUser) && string.IsNullOrWhiteSpace(P.SyncUser)) P.SyncUser = devUser;
        Axis = (ViewAxis)Math.Clamp(P.ViewAxis, 0, 5);
        Dark = ComputeDark();

        Window = new PanelWindow(this);
        Root = new RootView(this);
        Diag.Log("window + root created");
        Window.SetContent(Root);
        Window.Closing += (_, e) => { if (!_exiting) e.Cancel = true; };

        ApplyPreferences(P, initial: true, save: false);
        Rebuild(syncAfter: false);
        Diag.Log("prefs applied, rebuilt");

        if (P.FloatingWindow) ShowFloating();
        else Window.Hide();
        Diag.Log("window shown visible=" + Window.IsVisible + " size=" + Window.Width + "x" + Window.Height);

        _tray = new TrayService(this);
        _tray.Install();
        Diag.Log("tray installed");

        PresentUsernameSetupIfNeeded();
        Diag.Log("username setup checked, did=" + _didPresentUsernameSetup);

        StartUpdateTimer();
        StartHoverGuard();
        HandleStartupDeepLinks();

        if (Application.Current is { } app)
        {
            app.PlatformSettings!.ColorValuesChanged += (_, _) => Dispatcher.UIThread.Post(OnSystemThemeChanged);
        }

        if (Environment.GetEnvironmentVariable("QT_DEV_OPEN") == "settings")
            DispatcherTimer.RunOnce(() => OpenSettings(), TimeSpan.FromMilliseconds(800));
        if (double.TryParse(Environment.GetEnvironmentVariable("QT_DEV_HOVER"), out var devHoverSec) && devHoverSec > 0)
            DispatcherTimer.RunOnce(() => SetHovered(true), TimeSpan.FromSeconds(devHoverSec));
        Diag.Log("startup complete");
    }

    private bool ComputeDark()
    {
        if (P.Theme == 1) return false;
        if (P.Theme == 2) return true;
        try
        {
            return Application.Current?.PlatformSettings?.GetColorValues().ThemeVariant == PlatformThemeVariant.Dark;
        }
        catch { return false; }
    }

    private void OnSystemThemeChanged()
    {
        if (P.Theme != 0) return;
        var d = ComputeDark();
        if (d == Dark) return;
        Dark = d;
        ApplyColors();
        Rebuild(syncAfter: false);
        Settings?.SyncFromController();
    }

    private void StartUpdateTimer()
    {
        _updateTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(30) };
        _updateTimer.Tick += async (_, _) =>
        {
            _updateTimer!.Stop();
            await CheckForUpdates(manual: false);
        };
        _updateTimer.Start();
    }

    // ---------- 偏好 ----------

    public void ApplyPreferences(Prefs next, bool initial = false, bool save = true)
    {
        var old = P;
        P = next;
        if (save) P.Save();
        Dark = ComputeDark();
        Window.Topmost = P.Top;
        ApplyColors();

        var oldRules = string.Join("|", old.TagRules.Select(r => r.Tag + ":" + string.Join(",", r.Terms) + ":" + string.Join(",", r.Fields)));
        var newRules = string.Join("|", P.TagRules.Select(r => r.Tag + ":" + string.Join(",", r.Terms) + ":" + string.Join(",", r.Fields)));
        if (oldRules != newRules || Math.Abs(old.TagRulesUpdatedAt - P.TagRulesUpdatedAt) > 1e-9)
            Sync.PushTagRules(P.TagRules, P.TagRulesUpdatedAt);

        Sync.Configure(P);
        Rebuild(syncAfter: !initial);
        var modeChanged = old.FloatingWindow != P.FloatingWindow;
        if (modeChanged && _settingsShowing)
        {
            // 设置页还开着，延后到 CloseSettings 归位，避免把设置窗口自己关掉
            _modeChangedInSettings = true;
        }
        else if (modeChanged && !initial)
        {
            ReconcileWindowMode();
        }
    }

    /// <summary>按当前浮窗/弹窗设置让窗口归位。</summary>
    private void ReconcileWindowMode(bool showPopupAfterSwitch = false)
    {
        if (P.FloatingWindow)
        {
            ShowFloating(reposition: false);
            return;
        }
        _popupActive = false;
        _temporaryVisible = false;
        _hovered = false;
        Window.Topmost = P.Top;
        _suppressDeactivate = true;
        try { Window.Hide(); }
        finally { _suppressDeactivate = false; }
        Window.ResetOpenAnimation();
        if (showPopupAfterSwitch) ShowPopup();
    }

    public void ApplyColors()
    {
        var surfaceColor = ChromeVisible ? Prefs.Surface(Dark) : Pal.AColor(Prefs.Surface(Dark), P.Opacity / 100.0);
        Window.Surface.Background = Pal.B(surfaceColor);
        Window.Surface.BorderBrush = Pal.Alpha(Prefs.Ink(Dark), ChromeVisible ? 0.12 : 0.05);
    }

    // ---------- 悬停 / 浮窗 ----------

    public static readonly bool DevForceChrome = Environment.GetEnvironmentVariable("QT_DEV_FORCE_CHROME") == "1";

    // 设置界面打开时始终保持完整尺寸与不透明背景，不随鼠标移出收缩
    public bool ChromeVisible => DevForceChrome || !P.AutoHide || _hovered || EditingId != null || _temporaryVisible || _settingsShowing;

    /// <summary>用物理像素坐标判断鼠标是否真的在窗口矩形内，避免 Avalonia 内容切换后 IsPointerOver 状态卡住。</summary>
    private bool CursorInsideWindow()
    {
        try
        {
            var handle = Window?.TryGetPlatformHandle()?.Handle ?? IntPtr.Zero;
            if (handle == IntPtr.Zero) return false;
            if (!GetCursorPos(out var pt) || !GetWindowRect(handle, out var rc)) return false;
            return pt.X >= rc.Left && pt.X < rc.Right && pt.Y >= rc.Top && pt.Y < rc.Bottom;
        }
        catch { return false; }
    }

    private void StartHoverGuard()
    {
        _hoverGuard = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(200) };
        _hoverGuard.Tick += (_, _) =>
        {
            if (_exiting || _settingsShowing || _menuOpen || !P.FloatingWindow || !P.AutoHide) return;
            if (!Window.IsVisible) return;
            var inside = CursorInsideWindow();
            if (inside != _hovered) { SetHovered(inside); return; }
            CancelPendingHover(); // 光标已回到当前生效状态，取消尚未执行的防抖切换
            if (Window.IsAnimatingSize || _hoverTransition != null) return; // 展开/收起动画进行中，不要抢先把尺寸校正到终点
            // 状态与光标一致但尺寸被内容切换打断时，静默校正（不重定位，避免干扰拖拽）
            var (w, h) = ChromeVisible ? (420d, 540d) : ComputeCollapsedSize();
            if (Math.Abs(Window.Width - w) > 1 || Math.Abs(Window.Height - h) > 1)
                Window.SetPanelSize(w, h, false);
        };
        _hoverGuard.Start();
    }

    private void SyncHoverAndShape()
    {
        CancelPendingHover();
        StopHoverTransition(applyTarget: false);
        var hovered = CursorInsideWindow();
        if (_hovered != hovered)
        {
            _hovered = hovered;
            ApplyColors();
            Root.Refresh();
        }
        ApplyWindowShape(animated: false);
    }

    /// <summary>悬停状态变化入口：防抖后再真正切换，避免鼠标快速划过窗口边缘时动画反复启停、窗口抖动。</summary>
    public void SetHovered(bool value)
    {
        if (_exiting || !P.FloatingWindow || _settingsShowing) return;
        if (!value && _menuOpen) { CancelPendingHover(); return; } // 菜单弹出时鼠标会「离开」窗口，不能因此收起
        if (_hovered == value) { CancelPendingHover(); return; }
        if (_pendingHover == value) return; // 已调度同一目标，等待防抖到期即可
        _pendingHover = value;
        _hoverDebounce?.Stop();
        // 移入稍快（跟手），移出多留一点缓冲，避免在边缘来回抖动
        _hoverDebounce = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(value ? 60 : 160) };
        _hoverDebounce.Tick += (_, _) =>
        {
            _hoverDebounce?.Stop();
            var target = _pendingHover;
            _pendingHover = null;
            if (target is { } v) CommitHover(v);
        };
        _hoverDebounce.Start();
    }

    private void CancelPendingHover()
    {
        if (_pendingHover is null) return;
        _pendingHover = null;
        _hoverDebounce?.Stop();
        _hoverDebounce = null;
    }

    private void CommitHover(bool value)
    {
        if (_exiting || !P.FloatingWindow || _settingsShowing) return;
        if (!value && _menuOpen) return;
        if (_hovered == value) return;
        var before = ChromeVisible;
        _hovered = value;
        if (before == ChromeVisible) return;
        if (P.ShrinkOnExit && P.AnimateResize)
        {
            AnimateHoverTransition();
            return;
        }
        StopHoverTransition(applyTarget: false);
        ApplyColors();
        Root.Refresh();
        ApplyWindowShape(animated: false);
    }

    /// <summary>
    /// 浮窗展开/收起过渡：全程只有一套内容（不再用位图快照叠第二层文字），
    /// 先淡出旧内容、切换、再淡入新内容，面板底色透明度同步渐变，既没有重影也没有空白闪白。
    /// </summary>
    private void AnimateHoverTransition()
    {
        _hoverTransition?.Stop();
        _hoverTransition = null;

        var expanding = ChromeVisible;
        var sw = Window.Width; var sh = Window.Height;
        double toW = expanding ? 420d : sw, toH = expanding ? 540d : sh;
        const double fadeOutDur = 0.065, sizeDur = 0.16, fadeInDur = 0.13;
        var swapAt = fadeOutDur;
        var start = DateTime.UtcNow;
        var switched = false;

        var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(16) };
        _hoverTransition = timer;
        timer.Tick += (_, _) =>
        {
            try
            {
                if (!ReferenceEquals(_hoverTransition, timer)) { timer.Stop(); return; }
                var t = (DateTime.UtcNow - start).TotalSeconds;

                if (!switched && t >= swapAt)
                {
                    // 旧内容已完全淡出（透明度 0）时才切换内容，两套文字不会同时出现
                    switched = true;
                    Window.ContentOpacity = 0;
                    Root.Refresh();
                    if (!expanding)
                    {
                        (toW, toH) = ComputeCollapsedSize();
                        ApplyColors(); // 保持第一阶段已经渐变到的收起态半透明底色，不能再重置回不透明
                    }
                }

                if (expanding)
                {
                    // 展开：尺寸边展开边把底色从收起态半透明渐变为展开态不透明
                    var st = Math.Min(1, t / sizeDur);
                    var es = Anim.Ease(st);
                    Window.Width = sw + (toW - sw) * es;
                    Window.Height = sh + (toH - sh) * es;
                    ApplySurfaceTransition(true, Anim.Ease(st));
                }
                else if (!switched)
                {
                    // 收起第一阶段：文字淡出的同时，底色透明度同步从展开态不透明降到收起态半透明；
                    // 不能等切换后再慢慢变，否则文字消失后窗口仍是一整块浅色底，看着就像闪白
                    var outT = Math.Min(1, t / fadeOutDur);
                    Window.ContentOpacity = 1 - Anim.Ease(outT);
                    ApplySurfaceTransition(false, Anim.Ease(outT));
                }

                if (!switched)
                {
                    if (expanding) Window.ContentOpacity = 1 - Anim.Ease(Math.Min(1, t / fadeOutDur));
                    return;
                }

                var since = Math.Max(0, t - swapAt);
                var ft = Math.Min(1, since / fadeInDur);
                Window.ContentOpacity = Anim.EaseOut(ft);

                if (!expanding)
                {
                    // 收起第二阶段：窗口收拢到紧凑尺寸，底色已固定为目标半透明样式，只让新内容淡入
                    var stc = Math.Min(1, since / sizeDur);
                    var esc = 1 - Math.Pow(1 - stc, 3);
                    Window.Width = sw + (toW - sw) * esc;
                    Window.Height = sh + (toH - sh) * esc;
                    if (stc >= 1 && ft >= 1)
                    {
                        Window.Width = toW; Window.Height = toH;
                        Window.ContentOpacity = 1;
                        ApplyColors();
                        timer.Stop();
                        if (ReferenceEquals(_hoverTransition, timer)) _hoverTransition = null;
                    }
                    return;
                }

                if (ft >= 1 && t >= sizeDur)
                {
                    Window.Width = 420; Window.Height = 540;
                    Window.ContentOpacity = 1;
                    ApplyColors();
                    timer.Stop();
                    if (ReferenceEquals(_hoverTransition, timer)) _hoverTransition = null;
                }
            }
            catch (ObjectDisposedException)
            {
                timer.Stop();
                if (ReferenceEquals(_hoverTransition, timer)) _hoverTransition = null;
            }
        };
        timer.Start();
    }

    /// <summary>过渡中平滑插值面板底色/边框透明度：k=0 为旧状态样式，k=1 为目标状态样式。</summary>
    private void ApplySurfaceTransition(bool toExpanded, double k)
    {
        k = Math.Clamp(k, 0, 1);
        var baseColor = Prefs.Surface(Dark);
        var collapsedAlpha = P.Opacity / 100.0;
        double a0 = toExpanded ? collapsedAlpha : 1.0;
        double a1 = toExpanded ? 1.0 : collapsedAlpha;
        Window.Surface.Background = Pal.B(Pal.AColor(baseColor, a0 + (a1 - a0) * k));
        double b0 = toExpanded ? 0.05 : 0.12;
        double b1 = toExpanded ? 0.12 : 0.05;
        Window.Surface.BorderBrush = Pal.Alpha(Prefs.Ink(Dark), b0 + (b1 - b0) * k);
    }

    /// <summary>停止浮窗过渡。applyTarget 为 true 时立即把窗口/内容定形到当前状态。</summary>
    private void StopHoverTransition(bool applyTarget)
    {
        if (_hoverTransition != null)
        {
            _hoverTransition.Stop();
            _hoverTransition = null;
            Window.ContentOpacity = 1;
            ApplyColors();
        }
        if (!applyTarget) return;
        ApplyColors();
        Root.Refresh();
        ApplyWindowShape(animated: false);
    }

    private void ApplyWindowShape(bool animated, bool reposition = false)
    {
        if (!P.FloatingWindow) return;
        if (_hoverTransition != null)
        {
            // 其他逻辑要求立即定形时，结束进行中的过渡
            _hoverTransition.Stop();
            _hoverTransition = null;
            Window.ContentOpacity = 1;
            ApplyColors();
            Root.Refresh();
        }
        if (ChromeVisible)
        {
            Window.SetPanelSize(420, 540, animated);
            if (reposition) Window.PlaceTopRight(420, 540);
            return;
        }
        if (!P.ShrinkOnExit) { Window.SetPanelSize(420, 540, false); return; }
        var (w, h) = ComputeCollapsedSize();
        Window.SetPanelSize(w, h, animated);
        if (reposition) Window.PlaceTopRight(w, h);
    }

    private (double W, double H) ComputeCollapsedSize()
    {
        Root.Doc.Measure(new Size(408, double.PositiveInfinity));
        var h = Math.Min(540, Math.Ceiling(Root.Doc.DesiredSize.Height) + 12);
        double reading = 48;
        foreach (var item in CollapsedItems())
        {
            var tb = new TextBlock { Text = item.Title, FontSize = P.FontSize, FontWeight = P.Bold ? FontWeight.SemiBold : FontWeight.Medium };
            tb.Measure(Size.Infinity);
            reading = Math.Max(reading, Math.Ceiling(tb.DesiredSize.Width) + 32);
            if (reading >= 408) { reading = 408; break; }
        }
        return (Math.Min(420, reading + 12), Math.Max(28, h));
    }

    private IEnumerable<TodoItem> CollapsedItems() =>
        Store.Items.Where(t => CollapsedIds.Contains(t.Id));

    public void ShowFloating(bool reposition = true)
    {
        if (!P.FloatingWindow) return;
        // 从弹窗模式切回浮窗时，清理弹窗期间残留的临时可见/激活标记；
        // 否则 _temporaryVisible 会一直让 ChromeVisible 为 true，鼠标移开不再收缩
        _popupActive = false;
        _temporaryVisible = false;
        CancelPendingHover();
        StopHoverTransition(applyTarget: false);
        ApplyWindowShape(animated: false, reposition);
        if (!Window.IsVisible) Window.Show();
        if (Environment.GetEnvironmentVariable("QT_DEV_POS") == "center") Window.PlaceCenter();
        _hovered = CursorInsideWindow();
        Root.Refresh();
        ApplyWindowShape(animated: false, reposition);
    }

    public void TogglePanel()
    {
        if (!P.FloatingWindow) { TogglePopup(); return; }
        if (Window.IsVisible) { Window.Hide(); }
        else
        {
            Window.Show();
            Root.Refresh();
            ApplyWindowShape(animated: false);
        }
        Sync.RequestSync();
    }

    // ---------- 图标弹窗（浮窗关闭时） ----------

    public void TogglePopup()
    {
        if (P.FloatingWindow) return;
        if (_settingsShowing) { HidePopup(); CloseSettings(); return; }
        if (_popupActive) { HidePopup(); return; }
        // 点击托盘图标会先让弹窗失焦（Deactivated 早于托盘点击回调），这次点击的意图是收起弹窗，不能立刻再弹出
        if (Environment.TickCount64 - _popupHiddenAt < 500) { _popupHiddenAt = 0; return; }
        ShowPopup();
    }

    public void ShowPopup()
    {
        if (P.FloatingWindow) return;
        _popupHiddenAt = 0;
        _popupActive = true;
        _temporaryVisible = true;
        // 先取消可能仍在运行的关闭动画并复位整体变换，避免 Hide/Show 瞬间露出缩小的内容
        Window.ResetOpenAnimation();
        Window.SetPanelSize(420, 540, false);
        _suppressDeactivate = true;
        try
        {
            Window.Hide();
            Window.Show();
        }
        finally { _suppressDeactivate = false; }
        Window.PlacePopup(420, 540, _popupAnchorX);
        Window.Topmost = true;
        Root.Refresh();
        ApplyColors();
        Root.Refresh();
        // 内容/配色就绪后再播打开动画，避免动画首帧闪出旧内容
        Window.PlayOpenAnimation();
        Sync.RequestSync();
    }

    public void HidePopup()
    {
        if (!_popupActive) return;
        _popupActive = false;
        _temporaryVisible = false;
        if (P.FloatingWindow) return;
        Window.PlayCloseAnimation(() =>
        {
            if (_popupActive) return;
            Window.Hide();
            Window.Topmost = P.Top;
        });
    }

    public void OnWindowDeactivated()
    {
        if (_suppressDeactivate || _menuOpen) return; // 重显窗口/弹出菜单时不应触发收起
        if (P.FloatingWindow) return;
        if (_popupActive && !_settingsShowing)
        {
            _popupHiddenAt = Environment.TickCount64;
            HidePopup();
        }
    }

    public void SetPopupAnchor(int x) => _popupAnchorX = x;

    // ---------- 主流程 ----------

    public void Rebuild(bool syncAfter = true)
    {
        var all = Store.Items;
        if (EditingId != null && all.All(t => t.Id != EditingId)) { ExitEditing(); return; }

        var available = all.Where(t => Axis == ViewAxis.Archived ? t.Archived : !t.Archived).ToList();
        List<TodoItem> items;
        if (Axis == ViewAxis.Completed) items = all.Where(t => t.Done || t.Id == EditingId).ToList();
        else items = available.Where(t => !t.Done || t.Id == EditingId).ToList();

        CanArchiveDone = all.Any(t => t.Done && !t.Archived);
        if (Axis == ViewAxis.Completed) CountText = "已完成 " + items.Count(t => t.Done);
        else if (Axis == ViewAxis.Archived) CountText = "已归档 " + items.Count;
        else CountText = "剩余 " + items.Count(t => !t.Done);

        var sorted = SortExact(items, Axis);
        var specs = new List<SectionSpec>();
        switch (Axis)
        {
            case ViewAxis.Deadline:
            {
                var titles = new[] { "已逾期", "今天", "本周内", "更晚", "无截止" };
                for (int i = 0; i < titles.Length; i++)
                {
                    var list = sorted.Where(t => QtTime.Bucket(t.Deadline) == i).ToList();
                    if (list.Count > 0) specs.Add(new SectionSpec { Title = titles[i], Items = list });
                }
                break;
            }
            case ViewAxis.Importance:
                for (int imp = 0; imp < 3; imp++)
                {
                    var list = sorted.Where(t => t.Importance == imp).ToList();
                    if (list.Count > 0) specs.Add(new SectionSpec { Title = Pal.ImportanceLabels[imp], Items = list });
                }
                break;
            case ViewAxis.Created:
                if (sorted.Count > 0) specs.Add(new SectionSpec { Title = "全部", Items = sorted });
                break;
            case ViewAxis.Completed:
            {
                var byDay = new SortedDictionary<DateTime, List<TodoItem>>();
                var unknown = new List<TodoItem>();
                foreach (var item in sorted)
                {
                    if (item.CompletedAt is not null)
                    {
                        var day = QtTime.ToDateTime(item.CompletedAt).Date;
                        if (!byDay.TryGetValue(day, out var l)) byDay[day] = l = new List<TodoItem>();
                        l.Add(item);
                    }
                    else unknown.Add(item);
                }
                if (!_completedFoldInitialized)
                {
                    _completedFoldInitialized = true;
                    ExpandedCompletedTitle = byDay.ContainsKey(DateTime.Today) ? QtText.CompletionTitle(DateTime.Today) : null;
                }
                foreach (var kv in byDay.OrderByDescending(k => k.Key))
                {
                    var title = QtText.CompletionTitle(kv.Key);
                    specs.Add(new SectionSpec { Title = title, Items = kv.Value, Collapsed = ExpandedCompletedTitle != title, Toggleable = true });
                }
                if (unknown.Count > 0)
                {
                    var t = "未记录完成时间";
                    specs.Add(new SectionSpec { Title = t, Items = unknown, Collapsed = ExpandedCompletedTitle != t, Toggleable = true });
                }
                break;
            }
            case ViewAxis.Archived:
                if (sorted.Count > 0) specs.Add(new SectionSpec { Title = "已归档", Items = sorted });
                break;
            case ViewAxis.Tag:
            {
                var names = sorted.SelectMany(t => t.Tags).Distinct().OrderBy(t => t, StringComparer.Ordinal).ToList();
                foreach (var tag in names)
                {
                    var list = sorted.Where(t => t.Tags.Contains(tag)).ToList();
                    if (list.Count > 0) specs.Add(new SectionSpec { Title = "＃" + tag, Items = list, Tag = tag });
                }
                var untagged = sorted.Where(t => t.Tags.Count == 0).ToList();
                if (untagged.Count > 0) specs.Add(new SectionSpec { Title = "未分类", Items = untagged });
                break;
            }
        }

        CurrentSpecs = specs;
        var recent = items.Where(t => !t.Done && !t.Archived)
            .OrderByDescending(t => t.CreatedAt).Take(Math.Max(0, P.CollapsedCount))
            .Select(t => t.Id).ToHashSet();
        CollapsedIds = recent;

        Root.Refresh();
        if (_firstRebuild) { _firstRebuild = false; }
        ApplyWindowShape(animated: false);
        if (syncAfter) Sync.RequestSync();
    }

    // 正确的排序实现（与 Swift AppDelegate.sort 完全一致）
    private static List<TodoItem> SortExact(List<TodoItem> items, ViewAxis mode)
    {
        var list = items.ToList();
        if (mode == ViewAxis.Archived)
        {
            list.Sort((a, b) => (b.ArchivedAt ?? double.MinValue).CompareTo(a.ArchivedAt ?? double.MinValue));
            return list;
        }
        if (mode == ViewAxis.Completed)
        {
            list.Sort((a, b) =>
            {
                var x = a.CompletedAt ?? double.MinValue;
                var y = b.CompletedAt ?? double.MinValue;
                if (x != y) return y.CompareTo(x);
                return b.CreatedAt.CompareTo(a.CreatedAt);
            });
            return list;
        }
        list.Sort((a, b) =>
        {
            if (a.Done != b.Done) return a.Done ? 1 : -1;
            if (mode == ViewAxis.Created) return b.CreatedAt.CompareTo(a.CreatedAt);
            if (mode == ViewAxis.Importance && a.Importance != b.Importance) return a.Importance.CompareTo(b.Importance);
            return Before(a, b) ? -1 : Before(b, a) ? 1 : 0;
        });
        return list;
    }

    private static bool Before(TodoItem a, TodoItem b)
    {
        if (a.Deadline is null && b.Deadline is null) return a.Importance < b.Importance;
        if (a.Deadline is null) return false;
        if (b.Deadline is null) return true;
        if (a.Deadline != b.Deadline) return a.Deadline < b.Deadline;
        return a.Importance < b.Importance;
    }

    // ---------- 操作 ----------

    public void ToggleDone(string id) { Store.ToggleDone(id); Rebuild(); }

    public void ToggleExpand(string id)
    {
        ExpandedId = ExpandedId == id ? null : id;
        Rebuild(syncAfter: false);
    }

    public void ToggleStep(string tid, string sid) { Store.ToggleStep(tid, sid); Rebuild(); }
    public void DeleteStep(string tid, string sid) { Store.RemoveStep(tid, sid); Rebuild(); }

    public void AddStep(string tid, string title)
    {
        Store.AddStep(tid, title);
        Store.ApplyTagRules(P.TagRules);
        Rebuild();
    }

    public void ArchiveDone()
    {
        if (EditingId != null) { ExitEditing(); return; }
        Store.ArchiveDone();
        ExpandedId = null;
        Rebuild();
    }

    public void ToggleArchive(string id)
    {
        var item = Store.Find(id);
        if (item is null) return;
        if (item.Archived) Store.Unarchive(id); else Store.Archive(id);
        ExpandedId = null;
        if (EditingId == id) { ExitEditing(); return; }
        Rebuild();
    }

    public void ChangeView(int idx)
    {
        var next = (ViewAxis)idx;
        if (next == ViewAxis.Completed && Axis != ViewAxis.Completed)
        {
            ExpandedCompletedTitle = null;
            _completedFoldInitialized = false;
        }
        Axis = next;
        P.ViewAxis = idx;
        P.Save();
        Rebuild();
    }

    public void ToggleSection(string title)
    {
        if (Axis != ViewAxis.Completed) return;
        ExpandedCompletedTitle = ExpandedCompletedTitle == title ? null : title;
        Rebuild(syncAfter: false);
    }

    public void ToggleTop()
    {
        var next = ClonePrefs(P);
        next.Top = !next.Top;
        ApplyPreferences(next);
        Settings?.SyncFromController();
    }

    public static Prefs ClonePrefsPublic(Prefs p) => ClonePrefs(p);

    private static Prefs ClonePrefs(Prefs p)
    {
        return System.Text.Json.JsonSerializer.Deserialize<Prefs>(
            System.Text.Json.JsonSerializer.Serialize(p, JsonOpts.Camel), JsonOpts.Camel)!;
    }

    // ---------- 编辑 / 新增 ----------

    public void SubmitComposer()
    {
        var raw = Root.TitleText;
        var parsed = QtText.ParseTags(raw);
        if (parsed.Title.Length == 0) return;
        if (EditingId != null)
        {
            double? deadline = null;
            if (Root.HasDateChecked) deadline = QtTime.FromDateTime(Root.PickedDate.Date);
            Store.Update(EditingId, parsed.Title, Root.ImpIndex, deadline, parsed.Tags);
            Store.ApplyTagRules(P.TagRules);
            ExitEditing();
            return;
        }
        var item = new TodoItem
        {
            Title = parsed.Title,
            Deadline = SelectedDeadline(),
            Importance = Root.ImpIndex,
            Tags = parsed.Tags,
        };
        Store.Add(item);
        Store.ApplyTagRules(P.TagRules);
        Root.ClearTitle();
        Root.SetComposerValues(P.Importance, P.Deadline);
        Rebuild();
    }

    private double? SelectedDeadline()
    {
        var i = Root.DlIndex;
        if (i < 1 || i > 3) return null;
        var days = new[] { 0, 0, 1, 7 }[i];
        return QtTime.FromDateTime(DateTime.Today.AddDays(days));
    }

    public void ComposerDefaultsChanged() { }

    public void BeginEdit(string id)
    {
        var item = Store.Find(id);
        if (item is null) return;
        if (EditingId is null) _draft = (Root.TitleText, Root.ImpIndex, Root.DlIndex);
        EditingId = id;
        Root.BeginEdit(item);
        Rebuild();
    }

    public void ExitEditing()
    {
        EditingId = null;
        var (title, imp, dl) = _draft ?? (string.Empty, P.Importance, P.Deadline);
        _draft = null;
        Root.EndEdit(title, imp, dl);
        Rebuild();
    }

    public void CancelEdit()
    {
        if (EditingId != null) ExitEditing();
        else Root.ClearTitle();
    }

    public void ShowRowMenu(string id, Control anchor)
    {
        var item = Store.Find(id);
        if (item is null) return;
        var menu = new MenuFlyout();
        var edit = new MenuItem { Header = "编辑" };
        edit.Click += (_, _) => BeginEdit(id);
        var share = new MenuItem { Header = "分享链接" };
        share.Click += async (_, _) => await ShareTask(id);
        var archive = new MenuItem { Header = item.Archived ? "恢复" : "归档" };
        archive.Click += (_, _) => ToggleArchive(id);
        menu.Items.Add(edit);
        menu.Items.Add(share);
        menu.Items.Add(archive);
        _menuOpen = true;
        menu.Closed += (_, _) =>
        {
            _menuOpen = false;
            if (!Window.IsPointerOver) SetHovered(false);
        };
        menu.ShowAt(anchor);
    }

    public async Task ShareTask(string id)
    {
        var item = Store.Find(id);
        if (item is null) return;
        try
        {
            var link = await Sync.CreateShareLinkAsync(item);
            try { await ((TopLevel)Window).Clipboard!.SetTextAsync(link); } catch { }
            await ShowShareSuccessAsync(link, "1 条待办");
        }
        catch (SyncService.ShareError ex)
        {
            await Dialogs.Message(Window, "无法生成分享链接", ex.Message, "好");
        }
        catch (Exception ex)
        {
            await Dialogs.Message(Window, "无法生成分享链接", ex.Message, "好");
        }
    }

    public async Task ShareTag(string tag)
    {
        var items = CurrentSpecs.FirstOrDefault(s => s.Tag == tag)?.Items ?? new List<TodoItem>();
        if (items.Count == 0)
        {
            await Dialogs.Message(Window, "无法分享标签", "这个标签下没有未完成的待办。", "好");
            return;
        }
        try
        {
            var link = await Sync.CreateTagShareLinkAsync(tag, items);
            try { await ((TopLevel)Window).Clipboard!.SetTextAsync(link); } catch { }
            await ShowShareSuccessAsync(link, "标签 #" + tag + " · 共 " + items.Count + " 条待办");
        }
        catch (Exception ex)
        {
            await Dialogs.Message(Window, "无法生成标签分享", ex.Message, "好");
        }
    }

    private async Task ShowShareSuccessAsync(string link, string summary)
    {
        var res = await Dialogs.Message(Window, "只读分享链接已复制", summary + " · 7 天内有效：\n" + link + "\n\n也可以直接发送给 QuickTodo 好友。", "发送给好友…", "打开链接", "好");
        if (res == 0) await PromptShareFriendAsync(link, summary);
        else if (res == 1)
        {
            try { System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(link) { UseShellExecute = true }); } catch { }
        }
    }

    private async Task PromptShareFriendAsync(string link, string summary)
    {
        if (!Uri.TryCreate(link, UriKind.Absolute, out var uri)) { await Dialogs.Message(Window, "无法发送", "分享链接格式无效。", "好"); return; }
        var token = uri.AbsolutePath.TrimEnd('/').Split('/').LastOrDefault() ?? "";
        if (token.Length == 0) { await Dialogs.Message(Window, "无法发送", "分享链接格式无效。", "好"); return; }
        var recipient = await Dialogs.AskShareRecipient(Window, P.ShareFriends);
        if (recipient is null) return;
        var name = recipient.Name.Trim().TrimStart('@').Trim();
        if (name.Length == 0) { await Dialogs.Message(Window, "无法发送", "请输入对方用户名。", "好"); return; }
        if (name == P.SyncUser.Trim()) { await Dialogs.Message(Window, "无法发送", "不能发给自己。", "好"); return; }
        try
        {
            var already = await Sync.DeliverShareAsync(token, name);
            if (recipient.Save && !P.ShareFriends.Contains(name)) { P.ShareFriends.Add(name); P.Save(); }
            await Dialogs.Message(Window, "已发送给 @" + name, already ? "对方的收件箱里已经有这条分享了。" : "对方下次同步后会在「收件箱」看到这条分享。", "好");
        }
        catch (Exception ex)
        {
            await Dialogs.Message(Window, "发送失败", ex.Message, "好");
        }
    }

    public async Task ShowInbox()
    {
        try
        {
            InboxItems = await Sync.LoadInboxAsync();
            Root.SetInboxCount(InboxItems.Count);
        }
        catch (Exception ex)
        {
            await Dialogs.Message(Window, "无法读取收件箱", ex.Message, "好");
            return;
        }
        if (InboxItems.Count == 0)
        {
            await Dialogs.Message(Window, "收件箱", "暂时没有收到分享。别人直接发给你后会出现在这里。", "好");
            return;
        }
        var choice = await Dialogs.PickInboxItem(Window, InboxItems);
        if (choice is null || choice.Index < 0 || choice.Index >= InboxItems.Count) return;
        var item = InboxItems[choice.Index];
        if (choice.Import) await ImportInboxItemAsync(item);
        else await DismissInboxItemAsync(item);
    }

    private async Task ImportInboxItemAsync(InboxItem item)
    {
        var uri = Sync.ShareWebUri(item.Token);
        if (uri is null) { await Dialogs.Message(Window, "导入失败", "分享链接格式无效。", "好"); return; }
        try
        {
            var result = await Sync.ImportShareLinkAsync(uri.ToString());
            foreach (var t in result.Items) Store.Add(t);
            Store.ApplyTagRules(P.TagRules);
            var anyActive = result.Items.Any(i => !i.Done);
            if (anyActive)
            {
                if (Axis == ViewAxis.Completed || Axis == ViewAxis.Archived) ChangeView((int)ViewAxis.Deadline);
                else Rebuild();
            }
            else
            {
                if (Axis != ViewAxis.Completed) ChangeView((int)ViewAxis.Completed);
                else Rebuild();
            }
            Window.Show();
            if (!P.FloatingWindow && !_popupActive) ShowPopup();
            var message = result.Tag is not null
                ? "共 " + result.Items.Count + " 条待办已添加到 QuickTodo。"
                : "“" + result.Items[0].Title + "”已添加到 QuickTodo。";
            try
            {
                InboxItems = await Sync.DismissInboxAsync(item.Id);
                Root.SetInboxCount(InboxItems.Count);
                message += " 已从收件箱移除。";
            }
            catch (Exception ex) { message += " 但未能从收件箱移除：" + ex.Message; }
            await Dialogs.Message(Window, result.Tag is not null ? "已导入标签 #" + result.Tag : "已导入待办", message, "好");
        }
        catch (Exception ex)
        {
            await Dialogs.Message(Window, "导入失败", ex.Message, "好");
        }
    }

    private async Task DismissInboxItemAsync(InboxItem item)
    {
        try
        {
            InboxItems = await Sync.DismissInboxAsync(item.Id);
            Root.SetInboxCount(InboxItems.Count);
            await Dialogs.Message(Window, "已忽略", "已从收件箱移除这份分享。", "好");
        }
        catch (Exception ex)
        {
            await Dialogs.Message(Window, "无法忽略", ex.Message, "好");
        }
    }

    private void OnRemoteInbox(List<InboxItem> items)
    {
        Dispatcher.UIThread.Post(() =>
        {
            InboxItems = items;
            Root.SetInboxCount(items.Count);
        });
    }

    // ---------- 设置 / 更新 ----------

    public void OpenSettings()
    {
        Sync.RequestSync();
        if (Settings is null)
        {
            Settings = new SettingsView(this);
        }
        Settings.Reopen();
        _settingsShowing = true;
        Window.ResetOpenAnimation();
        Settings.SyncFromController();
        Window.SetContent(Settings);
        // _settingsShowing 已置为 true，这里刷新配色可让设置页在弹窗模式下也保持不透明背景
        ApplyColors();
        if (P.FloatingWindow)
        {
            ApplyWindowShape(animated: false);
        }
        else
        {
            Window.SetPanelSize(420, 540, false);
        }
        Window.Show();
        Window.Activate();
    }

    public void CloseSettings()
    {
        if (!_settingsShowing) return;
        _settingsShowing = false;
        // 先提交输入框内容并进入关闭态，防止 SetContent 拆视觉树时失焦回调重入修改正在移除的控件
        Settings?.PrepareForClose();
        Window.SetContent(Root);
        ApplyColors();
        Root.Refresh();
        if (_modeChangedInSettings)
        {
            _modeChangedInSettings = false;
            ReconcileWindowMode(showPopupAfterSwitch: !P.FloatingWindow);
        }
        else if (P.FloatingWindow) SyncHoverAndShape();
        else
        {
            _popupActive = false;
            _temporaryVisible = false;
            _hovered = false;
            _suppressDeactivate = true;
            try { Window.Hide(); }
            finally { _suppressDeactivate = false; }
            Window.ResetOpenAnimation();
            Window.Topmost = P.Top;
        }
    }

    public void SetSettingsShowing(bool showing) => _settingsShowing = showing;
    public bool SettingsShowing => _settingsShowing;

    public async Task CheckForUpdates(bool manual)
    {
        try
        {
            var info = await UpdateService.CheckAsync(P.SyncURL);
            var latest = info.LatestWindowsVersion;
            if (UpdateService.IsNewer(latest, UpdateService.CurrentVersion))
            {
                var notes = string.IsNullOrWhiteSpace(info.Notes) ? "" : "\n\n" + info.Notes;
                var canUpdate = OperatingSystem.IsWindows() && !string.IsNullOrWhiteSpace(info.WindowsUpdate);
                if (canUpdate)
                {
                    var size = info.WindowsUpdateSize is > 0
                        ? "更新包约 " + (info.WindowsUpdateSize.Value / 1048576.0).ToString("0.0") + " MB（不含 .NET 运行时）"
                        : "只下载程序更新包（不含 .NET 运行时）";
                    var res = await Dialogs.Message(Window, "发现新版本 v" + latest,
                        "当前版本 v" + UpdateService.CurrentVersion + notes +
                        "\n\n" + size + "，更新完成后会自动重启。", "一键更新", "稍后");
                    if (res == 0)
                    {
                        var err = await UpdateService.DownloadAndApplyAsync(info, P.SyncURL);
                        if (err is null)
                        {
                            Diag.Log("update downloaded, exiting to apply");
                            Exit();
                        }
                        else
                        {
                            await Dialogs.Message(Window, "更新失败", err, "好");
                        }
                    }
                }
                else
                {
                    var res = await Dialogs.Message(Window, "发现新版本 v" + latest,
                        "当前版本 v" + UpdateService.CurrentVersion + notes +
                        "\n\nWindows 安装包请在官网下载：https://quicktodo.askhow.top/", "打开官网", "稍后");
                    if (res == 0) WindowsIntegration.OpenUrl("https://quicktodo.askhow.top/");
                }
            }
            else if (manual)
            {
                await Dialogs.Message(Window, "已是最新版本", "当前版本 v" + UpdateService.CurrentVersion, "好");
            }
        }
        catch (Exception ex)
        {
            if (manual) await Dialogs.Message(Window, "检查更新失败", ex.Message, "好");
        }
    }

    // ---------- 标签规则 ----------

    private void OnRemoteTagRules(List<TagRule> rules, double at)
    {
        Dispatcher.UIThread.Post(() =>
        {
            if (at > P.TagRulesUpdatedAt)
            {
                var next = ClonePrefs(P);
                next.TagRules = AutoTags.Normalize(rules);
                next.TagRulesUpdatedAt = at;
                ApplyPreferences(next);
                Settings?.SyncFromController();
                if (Store.ApplyTagRules(next.TagRules) > 0) Rebuild();
            }
            else if (P.TagRulesUpdatedAt > at)
            {
                Sync.PushTagRules(P.TagRules, P.TagRulesUpdatedAt);
            }
        });
    }

    // ---------- 首次用户名 ----------

    private async void PresentUsernameSetupIfNeeded()
    {
        if (P.SyncUser.Trim().Length > 0 || _didPresentUsernameSetup) return;
        _didPresentUsernameSetup = true;
        var name = await Dialogs.UsernameSetup(Window);
        if (name is null) { Exit(); return; }
        var next = ClonePrefs(P);
        next.SyncUser = name;
        if (string.IsNullOrWhiteSpace(next.SyncURL)) next.SyncURL = Prefs.DefaultSyncURL;
        ApplyPreferences(next);
    }

    // ---------- 深链 ----------

    public void HandleStartupDeepLinks()
    {
        foreach (var arg in App.StartupArgs)
        {
            if (arg.StartsWith("quicktodo://", StringComparison.OrdinalIgnoreCase)) _ = HandleDeepLink(arg);
        }
    }

    public async Task HandleDeepLink(string url)
    {
        var link = ParseImportLink(url);
        if (link is null)
        {
            await Dialogs.Message(Window, "无法导入分享", "链接格式无法识别", "好");
            return;
        }
        try
        {
            var result = await Sync.ImportShareLinkAsync(link);
            foreach (var item in result.Items) Store.Add(item);
            Store.ApplyTagRules(P.TagRules);
            var anyActive = result.Items.Any(i => !i.Done);
            if (anyActive)
            {
                if (Axis == ViewAxis.Completed || Axis == ViewAxis.Archived) ChangeView((int)ViewAxis.Deadline);
                else Rebuild();
            }
            else
            {
                if (Axis != ViewAxis.Completed) ChangeView((int)ViewAxis.Completed);
                else Rebuild();
            }
            Window.Show();
            if (!P.FloatingWindow && !_popupActive) ShowPopup();
            if (result.Tag is not null)
                await Dialogs.Message(Window, "已导入标签 #" + result.Tag, "共 " + result.Items.Count + " 条待办已添加到 QuickTodo。", "好");
            else if (result.Items.Count > 0)
                await Dialogs.Message(Window, "已导入待办", "“" + result.Items[0].Title + "”已添加到 QuickTodo。", "好");
        }
        catch (Exception ex)
        {
            await Dialogs.Message(Window, "导入失败", ex.Message, "好");
        }
    }

    private static string? ParseImportLink(string url)
    {
        if (string.IsNullOrWhiteSpace(url)) return null;
        var trimmed = url.Trim().Trim('"');
        if (!trimmed.StartsWith("quicktodo://import", StringComparison.OrdinalIgnoreCase)) return null;
        var q = trimmed.IndexOf('?');
        if (q < 0) return null;
        var query = trimmed[(q + 1)..];
        var hash = query.IndexOf('#');
        if (hash >= 0) query = query[..hash];
        foreach (var part in query.Split('&', StringSplitOptions.RemoveEmptyEntries))
        {
            var eq = part.IndexOf('=');
            if (eq <= 0 || !part[..eq].Equals("link", StringComparison.OrdinalIgnoreCase)) continue;
            var raw = part[(eq + 1)..];
            try { raw = Uri.UnescapeDataString(raw); } catch { }
            var link = raw.Trim();
            return link.Length == 0 ? null : link;
        }
        return null;
    }

    /// <summary>第二个实例经管道转来的命令（UI 线程上调用）。</summary>
    public void OnIpcCommand(string command)
    {
        if (command.StartsWith("import|", StringComparison.Ordinal))
        {
            _ = HandleIpcImport(command["import|".Length..]);
            return;
        }
        if (!Window.IsVisible)
        {
            if (P.FloatingWindow) ShowFloating(reposition: false); else ShowPopup();
        }
        Window.Activate();
    }

    private async Task HandleIpcImport(string url)
    {
        if (!Window.IsVisible)
        {
            if (P.FloatingWindow) ShowFloating(reposition: false); else ShowPopup();
        }
        await HandleDeepLink(url);
    }

    // ---------- 退出 ----------

    public void Exit()
    {
        if (_exiting) return;
        _exiting = true;
        _hoverGuard?.Stop();
        CancelPendingHover();
        StopHoverTransition(applyTarget: false);
        P.Save();
        _tray?.Dispose();
        _lifetime.Shutdown();
    }
}
