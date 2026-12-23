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
        Sync.StatusChanged += () => { Settings?.RefreshSyncStatus(); };
        Sync.RemoteMerged += () => Dispatcher.UIThread.Post(() => Rebuild(syncAfter: false));
        Sync.RemoteTagRules += OnRemoteTagRules;
        Sync.RemoteInbox += OnRemoteInbox;
        Store.Changed += () => { if (!_applying) Sync.RequestSync(); };
    }

    private bool _applying;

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
        if (!_settingsShowing)
        {
            if (!P.FloatingWindow)
            {
                if (old.FloatingWindow) { HidePopup(); }
            }
            else if (!initial && !old.FloatingWindow)
            {
                HidePopup();
                ShowFloating();
            }
        }
    }

    public void ApplyColors()
    {
        var surfaceColor = ChromeVisible ? Prefs.Surface(Dark) : Pal.AColor(Prefs.Surface(Dark), P.Opacity / 100.0);
        Window.Surface.Background = Pal.B(surfaceColor);
        Window.Surface.BorderBrush = Pal.Alpha(Prefs.Ink(Dark), ChromeVisible ? 0.12 : 0.05);
        Window.SetArrowColors(Prefs.Surface(Dark), Pal.AColor(Prefs.Ink(Dark), 0.12));
    }

    // ---------- 悬停 / 浮窗 ----------

    public static readonly bool DevForceChrome = Environment.GetEnvironmentVariable("QT_DEV_FORCE_CHROME") == "1";

    public bool ChromeVisible => DevForceChrome || !P.AutoHide || _hovered || EditingId != null || _temporaryVisible;

    public void SetHovered(bool value)
    {
        if (_hovered == value) return;
        if (!value && _menuOpen) return; // 菜单弹出时鼠标会「离开」窗口，不能因此收起
        var before = ChromeVisible;
        _hovered = value;
        if (before == ChromeVisible) return;
        ApplyColors();
        Root.Refresh();
        ApplyWindowShape(animated: P.ShrinkOnExit && P.AnimateResize);
    }

    private void ApplyWindowShape(bool animated)
    {
        if (!P.FloatingWindow) return;
        if (ChromeVisible)
        {
            Window.SetPanelSize(420, 540, false);
            Window.PlaceTopRight(420, 540);
            return;
        }
        if (!P.ShrinkOnExit) { Window.SetPanelSize(420, 540, false); return; }
        var (w, h) = ComputeCollapsedSize();
        Window.SetPanelSize(w, h, animated);
        Window.PlaceTopRight(w, h);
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

    public void ShowFloating()
    {
        if (!P.FloatingWindow) return;
        Window.SetArrow(false);
        ApplyWindowShape(animated: false);
        if (!Window.IsVisible) Window.Show();
        if (Environment.GetEnvironmentVariable("QT_DEV_POS") == "center") Window.PlaceCenter();
        _hovered = Window.IsPointerOver;
        Root.Refresh();
        ApplyWindowShape(animated: false);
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
        ShowPopup();
    }

    public void ShowPopup()
    {
        if (P.FloatingWindow) return;
        _popupActive = true;
        _temporaryVisible = true;
        Window.SetArrow(true);
        Window.SetPanelSize(420, 540 + 12, false);
        Window.Hide();
        Window.Show();
        Window.PlacePopup(420, 540 + 12, _popupAnchorX);
        Window.Topmost = true;
        Window.PlayOpenAnimation();
        Root.Refresh();
        ApplyColors();
        Root.Refresh();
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
            Window.SetArrow(false);
            Window.Topmost = P.Top;
        });
    }

    public void OnWindowDeactivated()
    {
        if (_menuOpen) return; // 弹出菜单抢走了激活状态
        if (P.FloatingWindow) return;
        if (_popupActive && !_settingsShowing) HidePopup();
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
        _settingsShowing = true;
        Settings.SyncFromController();
        if (P.FloatingWindow)
        {
            Window.SetContent(Settings);
        }
        else
        {
            Window.SetContent(Settings);
            Window.SetPanelSize(420, 540 + 12, false);
        }
        Window.Show();
        Window.Activate();
    }

    public void CloseSettings()
    {
        if (!_settingsShowing) return;
        _settingsShowing = false;
        Window.SetContent(Root);
        Window.SetPanelSize(420, 540 + (P.FloatingWindow ? 0 : 12), false);
        if (P.FloatingWindow) Root.Refresh();
        else Root.Refresh();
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
        if (!url.StartsWith("quicktodo://import", StringComparison.OrdinalIgnoreCase)) return null;
        var idx = url.IndexOf("link=", StringComparison.OrdinalIgnoreCase);
        if (idx < 0) return null;
        var raw = url[(idx + 5)..];
        var amp = raw.IndexOf('&');
        if (amp >= 0) raw = raw[..amp];
        try { raw = Uri.UnescapeDataString(raw); } catch { }
        return raw.Trim().Length == 0 ? null : raw.Trim();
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
            if (P.FloatingWindow) ShowFloating(); else ShowPopup();
        }
        Window.Activate();
    }

    private async Task HandleIpcImport(string url)
    {
        if (!Window.IsVisible)
        {
            if (P.FloatingWindow) ShowFloating(); else ShowPopup();
        }
        await HandleDeepLink(url);
    }

    // ---------- 退出 ----------

    public void Exit()
    {
        if (_exiting) return;
        _exiting = true;
        P.Save();
        _tray?.Dispose();
        _lifetime.Shutdown();
    }
}
