using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Documents;
using Avalonia.Controls.Presenters;
using Avalonia.Controls.Primitives;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Styling;
using Avalonia.Threading;
using QuickTodo.Windows.Ui;

namespace QuickTodo.Windows;

/// <summary>设置页（Settings.swift 移植）：6 个标签页 + 预览卡 + 自动保存。</summary>
public sealed class SettingsView : Panel
{
    private readonly Controller _c;
    private readonly Segmented _tabs = new(new[] { "外观", "待办", "浮窗", "同步", "标签", "关于" }, 0, 12);
    private readonly Border _closeBtn = new();
    private readonly Border _preview = new();
    private readonly Panel[] _pages = { new StackPanel(), new StackPanel(), new StackPanel(), new StackPanel(), new StackPanel(), new StackPanel() };
    private readonly List<Action> _bindings = new();
    private readonly TextBlock _syncStatus = new() { FontSize = 11 };
    private readonly TextBlock _tagSummary = new() { FontSize = 11 };
    private readonly TextBlock _hint = new();
    private readonly Border _reset = new();
    private readonly TextBlock _previewSample = new() { Text = "整理会议纪要" };
    private readonly TextBlock _previewPriority = new() { Text = "中", FontSize = 12, FontWeight = FontWeight.SemiBold };
    private readonly TextBlock _previewDate = new() { Text = "今天", FontSize = 12 };
    private readonly Border _previewMark = new();
    private readonly StackPanel _tagList = new();
    private readonly List<TextBlock> _inkTexts = new();
    private readonly List<TextBlock> _mutedTexts = new();
    private readonly List<Border> _dividers = new();
    private readonly List<Segmented> _segments = new();
    private bool _updating;
    private bool _closing;
    private TextBox? _urlBox;
    private TextBox? _userBox;

    /// <summary>关闭设置页前：先提交还在编辑中的输入框内容，再进入关闭态阻止失焦触发的重入。</summary>
    public void PrepareForClose()
    {
        if (_urlBox is not null) CommitServer(_urlBox.Text, null);
        if (_userBox is not null) CommitServer(null, _userBox.Text);
        _closing = true;
    }

    public void Reopen() => _closing = false;

    public SettingsView(Controller c)
    {
        _c = c;
        ClipToBounds = true;

        _segments.Add(_tabs);
        _mutedTexts.Add(_syncStatus);
        _mutedTexts.Add(_tagSummary);
        _tabs.SelectionChanged += i => { if (_updating) return; ShowPage(i); };
        Children.Add(_tabs);

        _closeBtn.Child = new TextBlock { Text = "返回", FontSize = 12, VerticalAlignment = VerticalAlignment.Center };
        _closeBtn.Background = Pal.Alpha(Prefs.Ink(false), 0.06);
        _closeBtn.CornerRadius = new CornerRadius(6);
        _closeBtn.Cursor = new Avalonia.Input.Cursor(Avalonia.Input.StandardCursorType.Hand);
        ToolTip.SetTip(_closeBtn, "返回待办");
        _closeBtn.PointerPressed += (_, e) => { e.Handled = true; _c.CloseSettings(); };
        Children.Add(_closeBtn);

        BuildPreview();
        BuildAppearancePage((StackPanel)_pages[0]);
        BuildTaskPage((StackPanel)_pages[1]);
        BuildWindowPage((StackPanel)_pages[2]);
        BuildSyncPage((StackPanel)_pages[3]);
        BuildTagPage((StackPanel)_pages[4]);
        BuildAboutPage((StackPanel)_pages[5]);
        foreach (var p in _pages) { p.IsVisible = false; Children.Add(p); }

        _hint.Text = "更改会自动保存";
        _hint.FontSize = 12;
        Children.Add(_hint);

        _reset.Child = new TextBlock { Text = "恢复默认设置", FontSize = 12 };
        _reset.Background = Pal.Alpha(Prefs.Ink(false), 0.06);
        _reset.CornerRadius = new CornerRadius(8);
        _reset.Cursor = new Avalonia.Input.Cursor(Avalonia.Input.StandardCursorType.Hand);
        _reset.PointerPressed += (_, e) => { e.Handled = true; RestoreDefaults(); };
        Children.Add(_reset);

        ShowPage(0);
        if (int.TryParse(Environment.GetEnvironmentVariable("QT_DEV_TAB"), out var devTab))
        {
            _tabs.SelectedIndex = devTab;
            ShowPage(devTab);
        }
    }

    private sealed class PreviewLayout : Panel
    {
        public Control Mark = null!, Sample = null!, Priority = null!, Date = null!;
        protected override Size MeasureOverride(Size availableSize) => availableSize;
        protected override Size ArrangeOverride(Size finalSize)
        {
            var w = finalSize.Width; var h = finalSize.Height;
            Mark.Arrange(new Rect(14, 21, 26, 26));
            Sample.Measure(Size.Infinity);
            var sw = Sample.DesiredSize.Width;
            var sh = Sample.DesiredSize.Height;
            Sample.Arrange(new Rect(49, (h - sh) / 2, sw, sh));
            Priority.Arrange(new Rect(49 + sw + 10, 25, 30, 18));
            Date.Arrange(new Rect(w - 87, 25, 70, 18));
            return finalSize;
        }
    }

    private void ShowPage(int i)
    {
        for (int k = 0; k < _pages.Length; k++) _pages[k].IsVisible = k == i;
    }

    // ---------- 布局 ----------

    protected override Size MeasureOverride(Size availableSize) => availableSize;

    protected override Size ArrangeOverride(Size finalSize)
    {
        var w = finalSize.Width;
        var h = finalSize.Height;
        Place(_tabs, 18, 15, 326, 30);
        Place(_closeBtn, 350, 15, w - 350 - 18, 30);
        Place(_preview, 20, 59, w - 40, 68);
        foreach (var p in _pages) Place(p, 20, 143, w - 40, 337);
        Place(_hint, 22, h - 43, 200, 20);
        Place(_reset, w - 144, h - 48, 124, 32);
        return finalSize;
    }

    private static void Place(Control c, double x, double y, double w, double h) =>
        c.Arrange(new Rect(x, y, Math.Max(0, w), Math.Max(0, h)));

    private void BuildPreview()
    {
        _preview.CornerRadius = new CornerRadius(14);
        _preview.BorderThickness = new Thickness(1);
        _preview.ClipToBounds = true;
        var grid = new PreviewLayout
        {
            Mark = _previewMark, Sample = _previewSample, Priority = _previewPriority, Date = _previewDate,
        };
        _previewMark.Width = 26; _previewMark.Height = 26;
        _previewMark.Child = Icons.Make("check-circle", 22, Pal.B(Prefs.accent(false, 0)));
        grid.Children.Add(_previewMark);
        grid.Children.Add(_previewSample);
        grid.Children.Add(_previewPriority);
        grid.Children.Add(_previewDate);
        _preview.Child = grid;
        Children.Add(_preview);
    }

    private TextBlock InkText(TextBlock tb) { _inkTexts.Add(tb); return tb; }
    private TextBlock MutedText(TextBlock tb) { _mutedTexts.Add(tb); return tb; }

    private Border Divider()
    {
        var b = new Border { Height = 1, Background = Pal.Alpha(Prefs.Ink(false), 0.08), Margin = new Thickness(15, 0, 15, 0) };
        _dividers.Add(b);
        return b;
    }

    private StackPanel Group(string title, params Control[] rows)
    {
        var sp = new StackPanel { Margin = new Thickness(0, 0, 0, 14) };
        sp.Children.Add(InkText(new TextBlock { Text = title, FontSize = 13, FontWeight = FontWeight.SemiBold, Margin = new Thickness(3, 0, 0, 6) }));
        var card = new Border { CornerRadius = new CornerRadius(13), Padding = new Thickness(0, 4, 0, 4) };
        var inner = new StackPanel();
        for (int i = 0; i < rows.Length; i++)
        {
            if (i > 0) inner.Children.Add(Divider());
            inner.Children.Add(rows[i]);
        }
        card.Child = inner;
        sp.Children.Add(card);
        return sp;
    }

    private Grid Row(string title, Control control, double height = 44)
    {
        var grid = new Grid { Height = height, ColumnDefinitions = new ColumnDefinitions("*,Auto") };
        grid.Children.Add(InkText(new TextBlock { Text = title, FontSize = 12.5, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(15, 0, 8, 0) }));
        control.VerticalAlignment = VerticalAlignment.Center;
        control.Margin = new Thickness(0, 0, 14, 0);
        Grid.SetColumn(control, 1);
        grid.Children.Add(control);
        return grid;
    }

    private void ToggleRow(StackPanel page, string title, Func<Prefs, bool> get, Action<Prefs, bool> set)
    {
    }

    // ---------- 外观 ----------

    private void BuildAppearancePage(StackPanel page)
    {
        var theme = new Segmented(new[] { "跟随系统", "浅色", "深色" }, 0, 11.5) { Width = 254 };
        _segments.Add(theme);
        theme.SelectionChanged += i => { if (_updating) return; var p = Clone(); p.Theme = i; Commit(p); };
        _bindings.Add(() => theme.SelectedIndex = _c.P.Theme);

        var accent = new Segmented(Pal.AccentNames, 0, 11.5) { Width = 254 };
        _segments.Add(accent);
        accent.SelectionChanged += i => { if (_updating) return; var p = Clone(); p.Accent = i; Commit(p); };
        _bindings.Add(() => accent.SelectedIndex = _c.P.Accent);

        var fontSlider = new Slider { Minimum = 13, Maximum = 20, Width = 190, TickFrequency = 1, IsSnapToTickEnabled = true };
        var fontValue = new TextBlock { FontSize = 12, Width = 48, TextAlignment = TextAlignment.Right };
        InkText(fontValue);
        fontSlider.ValueChanged += (_, _) => { if (_updating) return; var p = Clone(); p.FontSize = (int)Math.Round(fontSlider.Value); Commit(p); };
        _bindings.Add(() => { _updating = true; fontSlider.Value = _c.P.FontSize; fontValue.Text = _c.P.FontSize + " pt"; _updating = false; });
        var fontRow = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto,Auto") };
        fontRow.Children.Add(InkText(new TextBlock { Text = "字号", VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(15, 0, 8, 0), FontSize = 12.5 }));
        Grid.SetColumn(fontSlider, 1); fontRow.Children.Add(fontSlider);
        Grid.SetColumn(fontValue, 2); fontRow.Children.Add(fontValue);
        fontValue.Margin = new Thickness(0, 0, 14, 0); fontValue.VerticalAlignment = VerticalAlignment.Center;

        var bold = new Switch(); bold.Toggled += v => { if (_updating) return; var p = Clone(); p.Bold = v; Commit(p); };
        _bindings.Add(() => bold.IsOn = _c.P.Bold);
        var compact = new Switch(); compact.Toggled += v => { if (_updating) return; var p = Clone(); p.Compact = v; Commit(p); };
        _bindings.Add(() => compact.IsOn = _c.P.Compact);

        page.Children.Add(Group("配色", Row("主题", theme), Row("强调色", accent)));
        page.Children.Add(Group("列表样式", fontRow, Row("加粗待办文字", bold), Row("紧凑行距", compact)));
    }

    // ---------- 待办 ----------

    private void BuildTaskPage(StackPanel page)
    {
        var imp = new Segmented(new[] { "高", "中", "低" }, 1, 11.5) { Width = 254 };
        _segments.Add(imp);
        imp.SelectionChanged += i => { if (_updating) return; var p = Clone(); p.Importance = i; Commit(p); };
        _bindings.Add(() => imp.SelectedIndex = _c.P.Importance);

        var dl = new Segmented(new[] { "无", "今天", "明天", "一周后" }, 1, 11.5) { Width = 254 };
        _segments.Add(dl);
        dl.SelectionChanged += i => { if (_updating) return; var p = Clone(); p.Deadline = i; Commit(p); };
        _bindings.Add(() => dl.SelectedIndex = _c.P.Deadline);

        var showDates = new Switch(); showDates.Toggled += v => { if (_updating) return; var p = Clone(); p.ShowDates = v; Commit(p); };
        _bindings.Add(() => showDates.IsOn = _c.P.ShowDates);
        var showPriority = new Switch(); showPriority.Toggled += v => { if (_updating) return; var p = Clone(); p.ShowPriority = v; Commit(p); };
        _bindings.Add(() => showPriority.IsOn = _c.P.ShowPriority);

        page.Children.Add(Group("新建待办的默认值", Row("重要程度", imp), Row("截止日期", dl)));
        page.Children.Add(Group("列表显示", Row("显示截止日期", showDates), Row("显示重要程度", showPriority)));
        page.Children.Add(MutedText(new TextBlock { Text = "已完成只显示在「完成」视图中，其它分类不再混入。", FontSize = 12, Margin = new Thickness(3, 0, 0, 0) }));
    }

    // ---------- 浮窗 ----------

    private void BuildWindowPage(StackPanel page)
    {
        var rows = new List<Control>();
        Switch sw(string title, Func<Prefs, bool> get, Action<Prefs, bool> set)
        {
            var s = new Switch();
            s.Toggled += v => { if (_updating) return; var p = Clone(); set(p, v); Commit(p); };
            _bindings.Add(() => s.IsOn = get(_c.P));
            rows.Add(Row(title, s));
            return s;
        }

        sw("启用浮窗", p => p.FloatingWindow, (p, v) => p.FloatingWindow = v);
        sw("总在最前", p => p.Top, (p, v) => p.Top = v);
        sw("移出后只显示待办文字", p => p.AutoHide, (p, v) => p.AutoHide = v);
        sw("移出后缩成小浮窗", p => p.ShrinkOnExit, (p, v) => p.ShrinkOnExit = v);
        sw("展开与收起动画", p => p.AnimateResize, (p, v) => p.AnimateResize = v);

        var opSlider = new Slider { Minimum = 35, Maximum = 100, Width = 190, TickFrequency = 1, IsSnapToTickEnabled = true };
        var opValue = new TextBlock { FontSize = 12, Width = 48, TextAlignment = TextAlignment.Right };
        opSlider.ValueChanged += (_, _) => { if (_updating) return; var p = Clone(); p.Opacity = (int)Math.Round(opSlider.Value); Commit(p); };
        _bindings.Add(() => { _updating = true; opSlider.Value = _c.P.Opacity; opValue.Text = _c.P.Opacity + "%"; _updating = false; });
        var opRow = SliderRow("背景不透明度", opSlider, opValue);
        rows.Add(opRow);

        var cntSlider = new Slider { Minimum = 1, Maximum = 20, Width = 190, TickFrequency = 1, IsSnapToTickEnabled = true };
        var cntValue = new TextBlock { FontSize = 12, Width = 48, TextAlignment = TextAlignment.Right };
        cntSlider.ValueChanged += (_, _) => { if (_updating) return; var p = Clone(); p.CollapsedCount = (int)Math.Round(cntSlider.Value); Commit(p); };
        _bindings.Add(() => { _updating = true; cntSlider.Value = _c.P.CollapsedCount; cntValue.Text = _c.P.CollapsedCount + " 条"; _updating = false; });
        rows.Add(SliderRow("收起显示条数", cntSlider, cntValue));

        page.Children.Add(Group("浮窗与鼠标悬停", rows.ToArray()));
    }

    private Grid SliderRow(string title, Slider slider, TextBlock value)
    {
        var grid = new Grid { Height = 44, ColumnDefinitions = new ColumnDefinitions("*,Auto,Auto") };
        grid.Children.Add(InkText(new TextBlock { Text = title, FontSize = 12.5, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(15, 0, 8, 0) }));
        InkText(value);
        slider.VerticalAlignment = VerticalAlignment.Center;
        Grid.SetColumn(slider, 1); grid.Children.Add(slider);
        value.Margin = new Thickness(0, 0, 14, 0); value.VerticalAlignment = VerticalAlignment.Center; value.Width = 56; value.TextAlignment = TextAlignment.Right; value.FontSize = 12;
        Grid.SetColumn(value, 2); grid.Children.Add(value);
        return grid;
    }

    // ---------- 同步 ----------

    private void BuildSyncPage(StackPanel page)
    {
        var url = new TextBox { FontSize = 12, Width = 250, Watermark = "https://quicktodo.askhow.top" };
        url.LostFocus += (_, _) => { if (_closing) return; CommitServer(url.Text, null); };
        _bindings.Add(() => url.Text = _c.P.SyncURL);
        var user = new TextBox { FontSize = 12, Width = 250, Watermark = "自定义用户名（各设备保持一致）" };
        user.LostFocus += (_, _) => { if (_closing) return; CommitServer(null, user.Text); };
        _bindings.Add(() => user.Text = _c.P.SyncUser);
        _urlBox = url;
        _userBox = user;

        var auto = new Switch(); auto.Toggled += v => { if (_updating) return; var p = Clone(); p.AutoSync = v; Commit(p); };
        _bindings.Add(() => auto.IsOn = _c.P.AutoSync);

        var intervalSlider = new Slider { Minimum = 15, Maximum = 300, Width = 190, TickFrequency = 1, IsSnapToTickEnabled = true };
        var intervalValue = new TextBlock { FontSize = 12, Width = 48, TextAlignment = TextAlignment.Right };
        intervalSlider.ValueChanged += (_, _) => { if (_updating) return; var p = Clone(); p.SyncInterval = (int)Math.Round(intervalSlider.Value); Commit(p); };
        _bindings.Add(() => { _updating = true; intervalSlider.Value = _c.P.SyncInterval; intervalValue.Text = _c.P.SyncInterval + " 秒"; _updating = false; });

        page.Children.Add(Group("服务端同步", Row("服务端地址", url), Row("用户名", user)));
        page.Children.Add(Group("同步频率", Row("自动同步", auto), SliderRow("同步间隔", intervalSlider, intervalValue)));

        var buttons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Margin = new Thickness(3, 0, 0, 0) };
        var syncNow = new Button { Content = "立即同步", FontSize = 12 };
        syncNow.Click += (_, _) => _c.Sync.SyncNow();
        var guide = new Button { Content = "部署指南…", FontSize = 12 };
        guide.Click += async (_, _) => await ShowGuide();
        buttons.Children.Add(syncNow);
        buttons.Children.Add(guide);
        page.Children.Add(buttons);

        _syncStatus.Margin = new Thickness(3, 6, 0, 0);
        page.Children.Add(_syncStatus);
        _syncStatus.Text = _c.Sync.Status;
    }

    private async Task ShowGuide()
    {
        await Dialogs.Message(Window.GetTopLevel(this) as Window ?? _c.Window, "部署指南",
            "QuickTodo 的同步服务端是 server/sync_server.py（Python 3 标准库，单文件）。\n\n" +
            "1. 把 server/sync_server.py 上传到服务器\n" +
            "2. python3 sync_server.py --host 127.0.0.1 --port 18787 --data ./data\n" +
            "3. 用 Nginx 反代到该端口\n" +
            "4. 设置里填上你的服务端地址即可\n\n" +
            "完整文档：https://6wenhao.github.io/QuickTodo/", "打开文档", "好");
    }

    private void CommitServer(string? urlText, string? userText)
    {
        if (_closing) return;
        var p = Clone();
        if (urlText is not null) p.SyncURL = string.IsNullOrWhiteSpace(urlText) ? Prefs.DefaultSyncURL : urlText.Trim();
        if (userText is not null) p.SyncUser = userText.Trim();
        // 值没变化就不提交，避免关闭设置时失焦触发无谓的重建
        if (p.SyncURL == _c.P.SyncURL && p.SyncUser == _c.P.SyncUser) return;
        Commit(p);
    }

    // ---------- 标签 ----------

    private void BuildTagPage(StackPanel page)
    {
        page.Children.Add(InkText(new TextBlock { Text = "自动标签", FontSize = 13, FontWeight = FontWeight.SemiBold, Margin = new Thickness(3, 0, 0, 0) }));
        page.Children.Add(MutedText(new TextBlock { Text = "录入标签和匹配词，保存待办时自动补标签。匹配词不区分大小写；匹配位置可多选。", FontSize = 12, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(3, 4, 0, 6) }));

        var scroll = new ScrollViewer { Height = 186, Content = _tagList };
        page.Children.Add(scroll);

        var buttons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6, Margin = new Thickness(0, 6, 0, 0) };
        var addBtn = new Button { Content = "＋ 添加规则…", FontSize = 12 };
        addBtn.Click += async (_, _) => await AddTagRule();
        var applyBtn = new Button { Content = "应用到现有待办", FontSize = 12 };
        applyBtn.Click += (_, _) =>
        {
            var added = _c.Store.ApplyTagRules(_c.P.TagRules);
            _tagSummary.Text = added > 0 ? $"已为 {added} 条待办补上自动标签。" : "现有待办都已经匹配完成。";
            _c.Rebuild();
        };
        buttons.Children.Add(addBtn); buttons.Children.Add(applyBtn);
        page.Children.Add(buttons);

        _tagSummary.Margin = new Thickness(3, 4, 0, 0);
        page.Children.Add(_tagSummary);
        page.Children.Add(MutedText(new TextBlock { Text = "规则随用户名同步。删除规则不会移除已加到待办上的标签。", FontSize = 11, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(3, 4, 0, 0) }));

        RefreshTagList();
    }

    private void RefreshTagList()
    {
        _tagList.Children.Clear();
        var dark = _c.Dark;
        var ink = Prefs.Ink(dark); var muted = Prefs.Muted(dark);
        var rules = _c.P.TagRules;
        if (rules.Count == 0)
        {
            _tagList.Children.Add(new TextBlock { Text = "还没有规则。点「添加规则…」录入第一个自动标签。", FontSize = 12, Margin = new Thickness(3, 4, 0, 0), Foreground = Pal.B(muted) });
            return;
        }
        for (int i = 0; i < rules.Count; i++)
        {
            var rule = rules[i];
            var idx = i;
            var sp = new StackPanel { Margin = new Thickness(0, 0, 0, 6) };
            var top = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto,Auto") };
            top.Children.Add(new TextBlock { Text = "#" + rule.Tag, FontSize = 13, FontWeight = FontWeight.SemiBold, VerticalAlignment = VerticalAlignment.Center, Foreground = Pal.B(ink) });
            var edit = new Button { Content = "编辑", FontSize = 11 };
            edit.Click += async (_, _) => await EditTagRule(idx);
            var del = new Button { Content = "删除", FontSize = 11, Margin = new Thickness(4, 0, 0, 0) };
            del.Click += async (_, _) => await DeleteTagRule(idx);
            Grid.SetColumn(edit, 1); top.Children.Add(edit);
            Grid.SetColumn(del, 2); top.Children.Add(del);
            sp.Children.Add(top);
            var fname = (rule.Fields.Contains("title") ? "标题" : "") + (rule.Fields.Contains("title") && rule.Fields.Contains("progress") ? " + " : "") + (rule.Fields.Contains("progress") ? "步骤" : "");
            sp.Children.Add(new TextBlock { Text = string.Join("、", rule.Terms) + "  ·  " + fname, FontSize = 11, Foreground = Pal.B(muted) });
            sp.Children.Add(Divider());
            _tagList.Children.Add(sp);
        }
    }

    private async Task AddTagRule()
    {
        var rule = await Dialogs.EditTagRule(_c.Window, null);
        if (rule is null) return;
        if (_c.P.TagRules.Any(r => r.Tag.Equals(rule.Tag, StringComparison.OrdinalIgnoreCase)))
        {
            await Dialogs.Message(_c.Window, "自动标签规则", "已经有同名标签「" + rule.Tag + "」的规则了。", "好");
            return;
        }
        var next = Clone();
        var rules = next.TagRules.ToList();
        rules.Add(rule);
        next.TagRules = AutoTags.Normalize(rules);
        next.TagRulesUpdatedAt = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        Commit(next);
        var added = _c.Store.ApplyTagRules(next.TagRules);
        _tagSummary.Text = added > 0 ? $"已保存并应用：为 {added} 条待办补上标签。" : "已保存规则。";
        _c.Rebuild();
    }

    private async Task EditTagRule(int index)
    {
        if (index < 0 || index >= _c.P.TagRules.Count) return;
        var rule = await Dialogs.EditTagRule(_c.Window, _c.P.TagRules[index]);
        if (rule is null) return;
        var next = Clone();
        var rules = next.TagRules.ToList();
        rules[index] = rule;
        next.TagRules = AutoTags.Normalize(rules);
        next.TagRulesUpdatedAt = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        Commit(next);
        var added = _c.Store.ApplyTagRules(next.TagRules);
        _tagSummary.Text = added > 0 ? $"已保存并应用：为 {added} 条待办补上标签。" : "已保存规则。";
        _c.Rebuild();
    }

    private async Task DeleteTagRule(int index)
    {
        if (index < 0 || index >= _c.P.TagRules.Count) return;
        var rule = _c.P.TagRules[index];
        var res = await Dialogs.Message(_c.Window, "删除自动标签规则？", "规则「#" + rule.Tag + "」将被删除；已经加到待办上的标签不会移除。", "删除", "取消");
        if (res != 0) return;
        var next = Clone();
        var rules = next.TagRules.ToList();
        rules.RemoveAt(index);
        next.TagRules = rules;
        next.TagRulesUpdatedAt = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        Commit(next);
        _tagSummary.Text = "已删除规则「#" + rule.Tag + "」。";
        _c.Rebuild();
    }

    // ---------- 关于 ----------

    private void BuildAboutPage(StackPanel page)
    {
        var info = new StackPanel { Margin = new Thickness(3, 0, 0, 4) };
        info.Children.Add(InkText(new TextBlock { Text = "基本信息", FontSize = 13, FontWeight = FontWeight.SemiBold, Margin = new Thickness(0, 0, 0, 6) }));
        info.Children.Add(InkText(new TextBlock { Text = "应用    QuickTodo · 快速待办", FontSize = 12, Margin = new Thickness(0, 2, 0, 2) }));
        info.Children.Add(InkText(new TextBlock { Text = "版本    v" + UpdateService.CurrentVersion, FontSize = 12, Margin = new Thickness(0, 2, 0, 2) }));
        var links = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Margin = new Thickness(0, 6, 0, 0) };
        var docs = new Button { Content = "打开完整文档 ↗", FontSize = 12 };
        docs.Click += (_, _) => WindowsIntegration.OpenUrl("https://6wenhao.github.io/QuickTodo/");
        var github = new Button { Content = "GitHub 仓库 ↗", FontSize = 12 };
        github.Click += (_, _) => WindowsIntegration.OpenUrl("https://github.com/6WENHAO/QuickTodo");
        links.Children.Add(docs); links.Children.Add(github);
        info.Children.Add(links);
        page.Children.Add(info);

        var upd = new Button { Content = "检查更新…", FontSize = 12, Margin = new Thickness(0, 8, 0, 0), HorizontalAlignment = HorizontalAlignment.Left };
        upd.Click += async (_, _) => await _c.CheckForUpdates(true);
        page.Children.Add(upd);
        page.Children.Add(MutedText(new TextBlock { Text = "数据：%APPDATA%\\QuickTodo\\tasks.json", FontSize = 11, Margin = new Thickness(3, 12, 0, 0) }));
    }

    // ---------- 状态 ----------

    private Prefs Clone() => Controller.ClonePrefsPublic(_c.P);

    private void Commit(Prefs next)
    {
        if (_closing) return;
        _c.ApplyPreferences(next);
        SyncFromController();
    }

    private void RestoreDefaults()
    {
        var next = new Prefs();
        next.TagRules = _c.P.TagRules;
        next.TagRulesUpdatedAt = _c.P.TagRulesUpdatedAt;
        Commit(next);
    }

    public void SyncFromController()
    {
        _updating = true;
        foreach (var b in _bindings) b();
        _updating = false;
        RefreshTagList();
        RefreshSyncStatus();
        ApplyColors();
    }

    public void RefreshSyncStatus()
    {
        _syncStatus.Text = _c.Sync.Status;
    }

    /// <summary>给设置页里的 Button / TextBox 按当前深浅主题上色（应用固定浅色 Fluent 主题，深色下默认控件会黑字黑底）。</summary>
    private void ApplyControlStyles(bool dark)
    {
        var ink = Prefs.Ink(dark);
        var btnBg = Pal.AColor(ink, dark ? 0.09 : 0.06);
        var hoverBg = dark ? Color.Parse("#2E3D42") : Color.Parse("#EAF0EF");
        var pressBg = dark ? Color.Parse("#3A4B51") : Color.Parse("#DFE7E5");
        var inputBg = dark ? Color.Parse("#202D31") : Colors.White;
        var inputBorder = dark ? Pal.AColor(ink, 0.18) : Color.Parse("#D2DCDA");

        Styles.Clear();

        void Add(Func<Selector?, Selector> selector, params (AvaloniaProperty Prop, object Value)[] setters)
        {
            var style = new Style(selector);
            foreach (var (prop, value) in setters) style.Setters.Add(new Setter(prop, value));
            Styles.Add(style);
        }

        Add(x => x.OfType<Button>(),
            (Button.ForegroundProperty, Pal.B(ink)),
            (Button.BackgroundProperty, Pal.B(btnBg)),
            (Button.BorderBrushProperty, Pal.B(Pal.AColor(ink, dark ? 0.16 : 0.08))));
        Add(x => x.OfType<Button>().Class(":pointerover").Template().OfType<ContentPresenter>().Name("PART_ContentPresenter"),
            (ContentPresenter.BackgroundProperty, Pal.B(hoverBg)),
            (ContentPresenter.ForegroundProperty, Pal.B(ink)),
            (ContentPresenter.BorderBrushProperty, Pal.B(Pal.AColor(ink, 0.20))));
        Add(x => x.OfType<Button>().Class(":pressed").Template().OfType<ContentPresenter>().Name("PART_ContentPresenter"),
            (ContentPresenter.BackgroundProperty, Pal.B(pressBg)),
            (ContentPresenter.ForegroundProperty, Pal.B(ink)));

        Add(x => x.OfType<TextBox>(),
            (TextBox.ForegroundProperty, Pal.B(ink)),
            (TextBox.BackgroundProperty, Pal.B(inputBg)),
            (TextBox.BorderBrushProperty, Pal.B(inputBorder)),
            (TextBox.CaretBrushProperty, Pal.B(ink)));
        // Fluent 主题在 :focus / :pointerover 下会给文本呈现器单独的深色前景（固定浅色主题），
        // 深色设置页里必须一并覆写，否则聚焦输入时文字几乎看不见
        Add(x => x.OfType<TextBox>().Template().OfType<TextPresenter>(),
            (TextElement.ForegroundProperty, Pal.B(ink)));
        Add(x => x.OfType<TextBox>().Class(":pointerover").Template().OfType<TextPresenter>(),
            (TextElement.ForegroundProperty, Pal.B(ink)));
        Add(x => x.OfType<TextBox>().Class(":focus").Template().OfType<TextPresenter>(),
            (TextElement.ForegroundProperty, Pal.B(ink)));
        Add(x => x.OfType<TextBox>().Class(":pointerover"),
            (TextBox.ForegroundProperty, Pal.B(ink)),
            (TextBox.BackgroundProperty, Pal.B(inputBg)),
            (TextBox.BorderBrushProperty, Pal.B(Pal.AColor(ink, 0.35))));
        Add(x => x.OfType<TextBox>().Class(":focus"),
            (TextBox.ForegroundProperty, Pal.B(ink)),
            (TextBox.BackgroundProperty, Pal.B(inputBg)),
            (TextBox.BorderBrushProperty, Pal.B(Pal.AColor(_c.P.Tint(dark), 0.85))));
        Add(x => x.OfType<TextBox>().Class(":pointerover").Template().OfType<Border>().Name("PART_BorderElement"),
            (Border.BackgroundProperty, Pal.B(inputBg)),
            (Border.BorderBrushProperty, Pal.B(Pal.AColor(ink, 0.35))));
        Add(x => x.OfType<TextBox>().Class(":focus").Template().OfType<Border>().Name("PART_BorderElement"),
            (Border.BackgroundProperty, Pal.B(inputBg)),
            (Border.BorderBrushProperty, Pal.B(Pal.AColor(_c.P.Tint(dark), 0.85))));
    }

    private void ApplyColors()
    {
        var dark = _c.Dark;
        var ink = Prefs.Ink(dark); var muted = Prefs.Muted(dark);
        ApplyControlStyles(dark);
        // 深浅色主题下统一给设置页文字上色：默认 Fluent 浅色主题的深色文字在深色面板上会看不清
        foreach (var tb in _inkTexts) tb.Foreground = Pal.B(ink);
        foreach (var tb in _mutedTexts) tb.Foreground = Pal.B(muted);
        foreach (var d in _dividers) d.Background = Pal.Alpha(ink, dark ? 0.12 : 0.08);
        foreach (var seg in _segments) seg.SetColors(dark);
        _hint.Foreground = Pal.B(muted); _syncStatus.Foreground = Pal.B(muted);
        _preview.Background = Pal.Alpha(_c.P.Tint(dark), 0.08);
        _preview.BorderBrush = Pal.Alpha(_c.P.Tint(dark), 0.18);
        _previewSample.Foreground = Pal.B(ink);
        _previewSample.FontSize = _c.P.FontSize;
        _previewDate.Foreground = Pal.B(_c.P.Tint(dark));
        _previewPriority.Foreground = Pal.B(Pal.ImportanceColor(_c.P.Importance));
        _previewPriority.Text = Pal.ImportanceLabels[_c.P.Importance];
        _previewDate.Text = new[] { "", "今天", "明天", "一周后" }[_c.P.Deadline];
        _previewDate.IsVisible = _c.P.ShowDates;
        _previewPriority.IsVisible = _c.P.ShowPriority;
        _previewMark.Child = Icons.Make("check-circle", 22, Pal.B(_c.P.Tint(dark)));
        _closeBtn.Background = Pal.Alpha(ink, 0.06);
        ((TextBlock)_closeBtn.Child!).Foreground = Pal.B(ink);
        _reset.Background = Pal.Alpha(ink, 0.06);
        ((TextBlock)_reset.Child!).Foreground = Pal.B(ink);
        _reset.IsEnabled = false;
        _reset.Opacity = 0.45;
    }
}
