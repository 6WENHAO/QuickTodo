using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;

namespace QuickTodo.Windows.Ui;

/// <summary>待办主界面（RootView.swift 移植）：坐标、字号、颜色与原版一致。</summary>
public sealed class RootView : Panel
{
    private readonly Controller _c;

    private readonly Viewbox _mark;
    private readonly TextBlock _heading = new();
    private readonly TextBlock _count = new();
    private readonly Border _settingsBtn = new();
    private readonly Border _pinBtn = new();
    private readonly Border _submit = new();
    private readonly Border _cancel = new();
    private readonly Border _composer = new();
    private readonly TextBox _titleField = new();
    private readonly Segmented _impSeg = new(new[] { "高", "中", "低" }, 1, 11.5);
    private readonly Segmented _dlSeg = new(new[] { "无", "今天", "明天", "一周" }, 1, 11.5);
    private readonly Segmented _viewSeg = new(new[] { "截止", "重要", "时间", "完成", "标签", "归档" }, 0, 11);
    private readonly CheckBox _hasDate = new() { Content = "截止" };
    private readonly DateBox _deadlinePicker = new();
    private readonly Border _divider = new();
    private readonly Border _clearBtn = new();
    private readonly Border _inboxBtn = new();
    private readonly TextBlock _inboxText = new();
    private readonly ScrollViewer _scroll = new();
    private readonly StackPanel _doc = new();
    private readonly TextBlock _empty = new();
    private readonly Viewbox _pinIcon;
    private readonly Viewbox _submitIcon;
    private bool _updating;
    private bool _editing;
    private bool _chromeVisible;

    public StackPanel Doc => _doc;

    public int ImpIndex => _impSeg.SelectedIndex;
    public int DlIndex => _dlSeg.SelectedIndex;
    public bool HasDateChecked => _hasDate.IsChecked == true;
    public DateTime PickedDate => _deadlinePicker.Value ?? DateTime.Today;
    public string TitleText => _titleField.Text?.Trim() ?? string.Empty;

    public RootView(Controller c)
    {
        _c = c;
        ClipToBounds = false;

        _mark = (Viewbox)Icons.Make("check-circle", 22, Pal.B(Prefs.accent(false, 0)));
        Children.Add(_mark);
        _heading.Text = "我的待办";
        _heading.FontSize = 19; _heading.FontWeight = FontWeight.Bold;
        Children.Add(_heading);
        _count.FontSize = 12; _count.FontWeight = FontWeight.SemiBold;
        Children.Add(_count);

        _settingsBtn.Child = Icons.Make("gear", 18, Pal.B(Prefs.Muted(false)));
        _settingsBtn.Background = Brushes.Transparent; _settingsBtn.Cursor = new Cursor(StandardCursorType.Hand);
        ToolTip.SetTip(_settingsBtn, "设置");
        _settingsBtn.PointerPressed += (_, e) => { e.Handled = true; _c.OpenSettings(); };
        Children.Add(_settingsBtn);

        _pinIcon = (Viewbox)Icons.Make("pin-fill", 18, Pal.B(Prefs.accent(false, 0)));
        _pinBtn.Child = _pinIcon;
        _pinBtn.Background = Brushes.Transparent; _pinBtn.Cursor = new Cursor(StandardCursorType.Hand);
        ToolTip.SetTip(_pinBtn, "总在最前");
        _pinBtn.PointerPressed += (_, e) => { e.Handled = true; _c.ToggleTop(); };
        Children.Add(_pinBtn);

        _composer.CornerRadius = new CornerRadius(13);
        _composer.BorderThickness = new Thickness(1);
        Children.Add(_composer);

        _titleField.Background = Brushes.Transparent;
        _titleField.BorderThickness = new Thickness(0);
        _titleField.Padding = new Thickness(0);
        _titleField.MinHeight = 23;
        _titleField.Watermark = "添加待办，按回车保存";
        _titleField.KeyDown += (_, e) =>
        {
            if (e.Key == Key.Enter) { e.Handled = true; _c.SubmitComposer(); }
            else if (e.Key == Key.Escape) { e.Handled = true; _c.CancelEdit(); }
        };
        Children.Add(_titleField);

        _submitIcon = (Viewbox)Icons.Make("plus-circle", 24, Pal.B(Prefs.accent(false, 0)));
        _submit.Child = _submitIcon;
        _submit.Background = Brushes.Transparent; _submit.Cursor = new Cursor(StandardCursorType.Hand);
        ToolTip.SetTip(_submit, "添加待办");
        _submit.PointerPressed += (_, e) => { e.Handled = true; _c.SubmitComposer(); };
        Children.Add(_submit);

        _cancel.Child = Icons.Make("xmark", 16, Pal.B(Prefs.Muted(false)));
        _cancel.Background = Brushes.Transparent; _cancel.Cursor = new Cursor(StandardCursorType.Hand);
        ToolTip.SetTip(_cancel, "取消编辑 · Esc");
        _cancel.PointerPressed += (_, e) => { e.Handled = true; _c.CancelEdit(); };
        Children.Add(_cancel);

        _impSeg.SelectionChanged += i => { if (_updating) return; _c.ComposerDefaultsChanged(); };
        _dlSeg.SelectionChanged += i => { if (_updating) return; _c.ComposerDefaultsChanged(); };
        _viewSeg.SelectionChanged += i => { if (_updating) return; _c.ChangeView(i); };
        Children.Add(_impSeg);
        Children.Add(_dlSeg);
        Children.Add(_viewSeg);

        _hasDate.FontSize = 12;
        _hasDate.Padding = new Thickness(0);
        _hasDate.IsCheckedChanged += (_, _) => { if (_updating) return; _deadlinePicker.IsEnabled = _hasDate.IsChecked == true; };
        Children.Add(_hasDate);
        Children.Add(_deadlinePicker);

        _divider.Height = 1; _divider.CornerRadius = new CornerRadius(1);
        Children.Add(_divider);

        _clearBtn.Child = new TextBlock { Text = "归档已完成", FontSize = 12, FontWeight = FontWeight.Medium };
        _clearBtn.Background = Brushes.Transparent; _clearBtn.Cursor = new Cursor(StandardCursorType.Hand);
        _clearBtn.PointerPressed += (_, e) => { if (_clearBtn.IsEnabled) { e.Handled = true; _c.ArchiveDone(); } };
        Children.Add(_clearBtn);

        _inboxText.Text = "收件箱"; _inboxText.FontSize = 11.5; _inboxText.FontWeight = FontWeight.Medium;
        _inboxBtn.Child = _inboxText;
        _inboxBtn.Background = Brushes.Transparent; _inboxBtn.Cursor = new Cursor(StandardCursorType.Hand);
        ToolTip.SetTip(_inboxBtn, "收到的分享");
        _inboxBtn.PointerPressed += (_, e) => { e.Handled = true; _ = _c.ShowInbox(); };
        Children.Add(_inboxBtn);

        _scroll.Background = Brushes.Transparent;
        _scroll.HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled;
        _scroll.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
        _scroll.Content = _doc;
        _scroll.Padding = new Thickness(0);
        Children.Add(_scroll);

        _empty.TextAlignment = TextAlignment.Center; _empty.FontSize = 13;
        Children.Add(_empty);

        LayoutUpdated += (_, _) => { };
    }

    // ---------- 状态同步 ----------

    public void SetComposerValues(int importance, int deadline)
    {
        _updating = true;
        _impSeg.SelectedIndex = Math.Clamp(importance, 0, 2);
        _dlSeg.SelectedIndex = Math.Clamp(deadline, 0, 3);
        _updating = false;
    }

    public void BeginEdit(TodoItem item)
    {
        _updating = true;
        _titleField.Text = QtText.TitleWithTags(item);
        _titleField.Watermark = "回车保存修改 · Esc 取消";
        _impSeg.SelectedIndex = Math.Clamp(item.Importance, 0, 2);
        _hasDate.IsChecked = item.Deadline is not null;
        _deadlinePicker.IsEnabled = item.Deadline is not null;
        _deadlinePicker.Value = QtTime.ToDateTime(item.Deadline) is { } dt && item.Deadline is not null ? dt : DateTime.Today;
        _updating = false;
        _editing = true;
    }

    public void EndEdit(string restoreTitle, int imp, int dl)
    {
        _updating = true;
        _editing = false;
        _titleField.Text = restoreTitle;
        _titleField.Watermark = "添加待办，按回车保存";
        _impSeg.SelectedIndex = imp;
        _dlSeg.SelectedIndex = dl;
        _updating = false;
    }

    public void ClearTitle() => _titleField.Text = string.Empty;
    public void FocusTitle() => _titleField.Focus();

    public void SetEditingFlag(bool editing) { _editing = editing; }
    public void SetChromeVisible(bool visible) { _chromeVisible = visible; }

    public void SetInboxCount(int count)
    {
        _inboxText.Text = count > 0 ? "收件箱 " + count : "收件箱";
        ToolTip.SetTip(_inboxBtn, count > 0 ? "收件箱 · " + count + " 条待处理" : "收件箱");
    }

    // ---------- 重建整个界面 ----------

    public void Refresh()
    {
        var p = _c.P;
        var dark = _c.Dark;
        var show = _c.ChromeVisible;
        var tint = p.Tint(dark);
        var ink = Prefs.Ink(dark);
        var muted = Prefs.Muted(dark);

        _heading.Text = _c.EditingId is null ? "我的待办" : "编辑待办";
        _heading.Foreground = Pal.B(ink);
        _count.Foreground = Pal.B(tint);
        _count.Text = _c.CountText;

        _mark.Opacity = show ? 1 : 0; _heading.IsVisible = show; _count.IsVisible = show;
        _settingsBtn.IsVisible = show; _pinBtn.IsVisible = show; _inboxBtn.IsVisible = show; _composer.IsVisible = show;
        _titleField.IsVisible = show; _submit.IsVisible = show; _impSeg.IsVisible = show;
        _divider.IsVisible = show; _viewSeg.IsVisible = show; _clearBtn.IsVisible = show;
        _dlSeg.IsVisible = show && !_editing;
        _cancel.IsVisible = _editing; _hasDate.IsVisible = _editing; _deadlinePicker.IsVisible = _editing;
        _scroll.IsVisible = true;
        // 收起的小浮窗只展示少量条目，不显示滚动条也不响应滚轮；展开后才允许滚动
        _scroll.VerticalScrollBarVisibility = show ? ScrollBarVisibility.Auto : ScrollBarVisibility.Disabled;
        _scroll.IsHitTestVisible = show;
        // 收起的小浮窗只展示少量条目，不显示滚动条也不响应滚轮；展开后才允许滚动
        _scroll.VerticalScrollBarVisibility = show ? ScrollBarVisibility.Auto : ScrollBarVisibility.Disabled;
        _scroll.IsHitTestVisible = show;

        _composer.Background = Pal.B(Prefs.Card(dark));
        _composer.BorderBrush = Pal.Alpha(tint, _editing ? 0.85 : 0.23);
        _divider.Background = Pal.Alpha(ink, 0.12);
        _titleField.FontSize = Math.Min(p.FontSize, 17);
        _titleField.Foreground = Pal.B(ink);
        _clearBtn.Opacity = _clearBtn.IsEnabled ? 1 : 0.45;
        ((TextBlock)_clearBtn.Child!).Foreground = Pal.B(muted);
        _inboxText.Foreground = Pal.B(muted);

        _impSeg.SetColors(dark); _dlSeg.SetColors(dark); _viewSeg.SetColors(dark);
        _updating = true;
        _viewSeg.SelectedIndex = (int)_c.Axis;
        _updating = false;

        var top = p.Top;
        _pinIcon.Child = Icons.Make(top ? "pin-fill" : "pin", 18, Pal.B(top ? tint : muted));
        _submitIcon.Child = Icons.Make(_editing ? "check-circle" : "plus-circle", 24, Pal.B(tint));
        ToolTip.SetTip(_submit, _editing ? "保存修改" : "添加待办");

        var clearSet = _c.CanArchiveDone;
        _clearBtn.IsEnabled = clearSet;

        RebuildDoc(show, dark, p, tint, ink, muted);
        InvalidateArrange();
    }

    private void RebuildDoc(bool show, bool dark, Prefs p, Color tint, Color ink, Color muted)
    {
        _doc.Children.Clear();
        _doc.Margin = new Thickness(0, 2, 0, 2);
        var specs = _c.CurrentSpecs;
        var collapsedIds = _c.CollapsedIds;
        var anyRow = false;
        var gap = p.Compact ? 3.0 : 5.0;
        var headH = p.Compact ? 22.0 : 26.0;

        if (!show)
        {
            // 收起态：只保留最近创建的若干条未完成项（无分组标题）
            foreach (var spec in specs)
            {
                foreach (var item in spec.Items)
                {
                    if (!collapsedIds.Contains(item.Id)) continue;
                    anyRow = true;
                    var row = MakeRow(item, dark, p, detailed: false, show);
                    row.Margin = new Thickness(7, 0, 7, gap);
                    _doc.Children.Add(row);
                }
            }
        }
        else
        {
            foreach (var spec in specs)
            {
                _doc.Children.Add(MakeHeader(spec, p, tint, muted, headH));
                foreach (var item in spec.Items)
                {
                    anyRow = true;
                    var row = MakeRow(item, dark, p, detailed: true, show);
                    row.Margin = new Thickness(7, 0, 7, 0);
                    _doc.Children.Add(row);
                    if (_c.ExpandedId == item.Id)
                    {
                        var detail = new ProgressDetailView(item, p, dark, _c.RowCb);
                        detail.Margin = new Thickness(7, 0, 7, 0);
                        _doc.Children.Add(detail);
                    }
                    // 行与行之间留 gap（用后续间隔容器实现）
                    _doc.Children.Add(new Border { Height = gap, Background = Brushes.Transparent });
                }
            }
        }

        _empty.IsVisible = !anyRow;
        _empty.Text = show ? "暂无待办，在上方输入后按回车添加" : "暂无未完成待办";
        _empty.Foreground = Pal.B(muted);
        _empty.Margin = new Thickness(8, 0, 8, 0);
    }

    private Control MakeHeader(SectionSpec spec, Prefs p, Color tint, Color muted, double headH)
    {
        var name = spec.Title == "高" || spec.Title == "中" || spec.Title == "低" ? spec.Title + "优先级" : spec.Title;
        var prefix = spec.Toggleable ? (spec.Collapsed ? "▸ " : "▾ ") : "";
        var panel = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(10, 0, 0, 0) };
        panel.Children.Add(new TextBlock { Text = prefix + name, FontSize = 12, FontWeight = FontWeight.SemiBold, Foreground = Pal.B(tint) });
        panel.Children.Add(new TextBlock { Text = "   " + spec.Items.Count, FontSize = 11, FontWeight = FontWeight.Medium, Foreground = Pal.B(muted) });
        var grid = new Grid { Height = headH };
        grid.Children.Add(panel);
        if (!spec.Toggleable && spec.Tag is not null)
        {
            var share = new Border
            {
                Child = new TextBlock { Text = "分享", FontSize = 10.5, Foreground = Pal.B(muted) },
                BorderBrush = Pal.B(muted), BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(5),
                Padding = new Thickness(7, 1), HorizontalAlignment = HorizontalAlignment.Right,
                VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 10, 0),
                Cursor = new Cursor(StandardCursorType.Hand), Background = Brushes.Transparent,
            };
            ToolTip.SetTip(share, "分享整个标签 #" + spec.Tag);
            var tag = spec.Tag;
            share.PointerPressed += (_, e) => { e.Handled = true; _ = _c.ShareTag(tag); };
            grid.Children.Add(share);
        }
        if (spec.Toggleable)
        {
            grid.Cursor = new Cursor(StandardCursorType.Hand);
            ToolTip.SetTip(grid, spec.Collapsed ? "点击展开这天的已完成" : "点击折叠");
            var title = spec.Title;
            grid.PointerPressed += (_, e) => { e.Handled = true; _c.ToggleSection(title); };
        }
        return grid;
    }

    private TaskRowView MakeRow(TodoItem item, bool dark, Prefs p, bool detailed, bool show)
    {
        return new TaskRowView(item, p, dark, detailed, item.Id == _c.EditingId, _c.ExpandedId == item.Id, _c.RowCb);
    }

    // ---------- 布局（逐项对齐 RootView.swift 的 frame 常量） ----------

    protected override Size MeasureOverride(Size availableSize)
    {
        // 手动 Arrange 布局：必须在这里把子控件按当前宽度 measure。
        // 否则窗口宽度变化（如收起 60 → 展开 420）后，子控件仍用旧约束 → 标题会被按 20px 宽换行（一字一行）。
        var w = double.IsInfinity(availableSize.Width) ? 420 : availableSize.Width;
        var h = double.IsInfinity(availableSize.Height) ? 540 : availableSize.Height;
        var show = _c.ChromeVisible;
        foreach (var child in Children)
        {
            if (ReferenceEquals(child, _scroll)) continue;
            if (!child.IsVisible) continue;
            child.Measure(new Size(w, h));
        }
        _scroll.Measure(new Size(Math.Max(0, w - 12), Math.Max(1, h - (show ? 192 : 12))));
        return new Size(w, h);
    }

    protected override Size ArrangeOverride(Size finalSize)
    {
        var w = finalSize.Width;
        var h = finalSize.Height;
        var show = _c.ChromeVisible;
        var editing = _c.EditingId is not null;

        if (show)
        {
            Place(_mark, 16, 14, 26, 26);
            Place(_heading, 47, 14, 89, 26);
            Place(_count, 140, 19, Math.Max(0, w - 280), 18);
            Place(_settingsBtn, w - 45, 12, 32, 30);
            Place(_pinBtn, w - 79, 12, 32, 30);
            Place(_inboxBtn, w - 135, 17, 50, 24);
            Place(_composer, 13, 53, w - 26, 82);
            Place(_titleField, 25, 65, editing ? w - 105 : w - 78, 23);
            Place(_submit, w - 51, 59, 32, 32);
            Place(_cancel, w - 79, 60, 28, 30);
            Place(_impSeg, 23, 98, 101, 26);
            Place(_dlSeg, w - 203, 98, 180, 26);
            Place(_hasDate, w - 210, 99, 56, 23);
            Place(_deadlinePicker, w - 151, 98, 126, 25);
            Place(_divider, 16, h - 47, Math.Max(0, w - 32), 1);
            Place(_viewSeg, 15, h - 37, Math.Min(258, Math.Max(170, w - 132)), 26);
            Place(_clearBtn, w - 108, h - 36, 95, 24);
        }
        Place(_scroll, 6, show ? 142 : 6, Math.Max(0, w - 12), Math.Max(1, h - (show ? 192 : 12)));
        if (_empty.IsVisible) Place(_empty, 8, show ? 200 : 40, Math.Max(0, w - 16), 20);
        return finalSize;
    }

    private static void Place(Control c, double x, double y, double w, double h)
    {
        c.Arrange(new Rect(x, y, Math.Max(0, w), Math.Max(0, h)));
    }
}

/// <summary>编辑态日期选择：文本框 + 下拉日历。</summary>
public sealed class DateBox : Border
{
    private readonly TextBox _box = new();
    private DateTime? _value;
    private readonly Border _arrow = new();
    private Popup? _popup;

    public event Action? Changed;

    public DateTime? Value
    {
        get => _value;
        set
        {
            _value = value;
            _box.Text = value is null ? "" : value.Value.ToString("yyyy/M/d");
        }
    }

    public DateBox()
    {
        CornerRadius = new CornerRadius(6);
        BorderThickness = new Thickness(1);
        ClipToBounds = true;
        var grid = new Grid { ColumnDefinitions = new ColumnDefinitions("*,22") };
        _box.BorderThickness = new Thickness(0); _box.Background = Brushes.Transparent; _box.FontSize = 12;
        _box.Padding = new Thickness(4, 4, 2, 2); _box.MinHeight = 22;
        _box.Watermark = "yyyy/M/d";
        _box.KeyDown += (_, e) =>
        {
            if (e.Key == Key.Enter)
            {
                e.Handled = true;
                Commit();
                Changed?.Invoke();
            }
        };
        grid.Children.Add(_box);
        _arrow.Child = new TextBlock { Text = "▾", FontSize = 10, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        _arrow.Background = Brushes.Transparent;
        _arrow.Cursor = new Cursor(StandardCursorType.Hand);
        Grid.SetColumn(_arrow, 1);
        _arrow.PointerPressed += (_, e) => { e.Handled = true; OpenCalendar(); };
        grid.Children.Add(_arrow);
        Child = grid;
    }

    private void Commit()
    {
        if (DateTime.TryParse(_box.Text, out var dt)) _value = dt.Date;
    }

    private void OpenCalendar()
    {
        Commit();
        var cal = new Calendar { SelectedDate = _value ?? DateTime.Today };
        var pop = new Popup { PlacementTarget = this, Placement = PlacementMode.BottomEdgeAlignedRight, Child = new Border { Background = Brushes.White, Padding = new Thickness(4), Child = cal } };
        cal.SelectedDatesChanged += (_, _) =>
        {
            if (cal.SelectedDate is { } d)
            {
                _value = d.Date; _box.Text = d.Date.ToString("yyyy/M/d");
                pop.IsOpen = false;
                Changed?.Invoke();
            }
        };
        _popup = pop;
        pop.IsOpen = true;
    }

    public void ApplyTheme(bool dark)
    {
        BorderBrush = Pal.Alpha(Prefs.Ink(dark), 0.15);
        Background = Pal.B(Prefs.Card(dark));
        _box.Foreground = Pal.B(Prefs.Ink(dark));
        _arrow.Child!.SetValue(TextBlock.ForegroundProperty, Pal.B(Prefs.Muted(dark)));
    }
}
