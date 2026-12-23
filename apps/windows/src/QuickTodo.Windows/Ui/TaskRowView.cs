using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;

namespace QuickTodo.Windows.Ui;

public sealed class RowCallbacks
{
    public Action<string> ToggleDone = _ => { };
    public Action<string> ToggleExpand = _ => { };
    public Action<string, Control> More = (_, _) => { };
    public Action<string, string> ToggleStep = (_, _) => { };
    public Action<string, string> DeleteStep = (_, _) => { };
    public Action<string, string> AddStep = (_, _) => { };
}

/// <summary>任务行（Rows.swift 的 RowView 移植）：自绘布局，坐标与 mac 版一致。</summary>
public sealed class TaskRowView : Border
{
    private readonly RowLayout _layout;

    public TaskRowView(TodoItem item, Prefs prefs, bool dark, bool detailed, bool highlighted, bool expanded,
        RowCallbacks cb)
    {
        _layout = new RowLayout(item, prefs, dark, detailed, highlighted, expanded, cb);
        Child = _layout;
        CornerRadius = new CornerRadius(prefs.Compact ? 8 : 11);
        BorderBrush = Pal.B(prefs.Tint(dark));
        BorderThickness = new Thickness(detailed && highlighted ? 1.5 : 0);
        Background = detailed ? Pal.B(Prefs.Card(dark)) : Brushes.Transparent;
        ClipToBounds = false;
    }
}

public sealed class RowLayout : Panel
{
    private readonly TodoItem _item;
    private readonly Prefs _prefs;
    private readonly bool _dark;
    private readonly bool _detailed;
    private readonly bool _expanded;
    private readonly RowCallbacks _cb;
    private readonly TextBlock _title = new() { TextWrapping = TextWrapping.Wrap };
    private readonly Border _check = new();
    private readonly Border _more = new();
    private readonly Border? _priority;
    private readonly TextBlock? _date;
    private readonly TextBlock? _tags;
    private readonly TextBlock? _progress;
    private double _titleHeight;
    private double _titleWidth;
    private double _titleLeft;
    private double _titleRight;

    public RowLayout(TodoItem item, Prefs prefs, bool dark, bool detailed, bool highlighted, bool expanded,
        RowCallbacks cb)
    {
        _item = item;
        _prefs = prefs;
        _dark = dark;
        _detailed = detailed;
        _expanded = expanded;
        _cb = cb;
        ClipToBounds = false;

        _title.Text = item.Title;
        _title.FontSize = prefs.FontSize;
        _title.FontWeight = prefs.Bold ? FontWeight.SemiBold : FontWeight.Medium;
        _title.TextWrapping = TextWrapping.Wrap;
        _title.TextDecorations = item.Done ? TextDecorations.Strikethrough : null;
        _title.Foreground = Pal.B(item.Done ? Prefs.Muted(dark) : Prefs.Ink(dark));
        ToolTip.SetTip(_title, expanded ? "点击收起进度，拖动标题可移动窗口" : "点击展开进度，拖动标题可移动窗口");
        _title.PointerPressed += (_, e) => { e.Handled = true; _cb.ToggleExpand(item.Id); };
        Children.Add(_title);

        _check.Child = Icons.Make(item.Done ? "check-circle" : "circle", 22,
            Pal.B(item.Done ? prefs.Tint(dark) : Prefs.Muted(dark)));
        _check.Background = Brushes.Transparent;
        _check.Cursor = new Cursor(StandardCursorType.Hand);
        ToolTip.SetTip(_check, (item.Done ? "取消完成" : "标为完成") + "：" + item.Title);
        _check.PointerPressed += (_, e) => { e.Handled = true; _cb.ToggleDone(item.Id); };
        Children.Add(_check);

        _more.Child = Icons.Make("ellipsis", 20, Pal.B(Prefs.Muted(dark)));
        _more.Background = Brushes.Transparent;
        _more.Cursor = new Cursor(StandardCursorType.Hand);
        ToolTip.SetTip(_more, "更多操作");
        _more.PointerPressed += (_, e) => { e.Handled = true; _cb.More(item.Id, _more); };
        Children.Add(_more);

        if (prefs.ShowPriority)
        {
            var lab = new TextBlock
            {
                Text = item.ImportanceLabel, FontSize = 11, FontWeight = FontWeight.SemiBold,
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
                Foreground = Pal.B(Prefs.Ink(dark)),
            };
            _priority = new Border
            {
                Child = lab,
                CornerRadius = new CornerRadius(5),
                Background = Pal.Alpha(Pal.ImportanceColor(item.Importance), 0.2),
                Cursor = new Cursor(StandardCursorType.Hand),
                IsVisible = detailed,
            };
            ToolTip.SetTip(_priority, item.ImportanceLabel + "优先级");
            _priority.PointerPressed += (_, e) => { e.Handled = true; _cb.ToggleExpand(item.Id); };
            Children.Add(_priority);
        }

        if (prefs.ShowDates)
        {
            if (item.Done && item.CompletedAt is not null)
            {
                _date = new TextBlock
                {
                    Text = QtText.CompletionTime(item.CompletedAt), FontSize = 11, FontWeight = FontWeight.SemiBold,
                    Foreground = Pal.B(Prefs.Muted(dark)), HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                };
                ToolTip.SetTip(_date, "完成于 " + QtTime.ToDateTime(item.CompletedAt).ToString("g"));
                Children.Add(_date);
            }
            else if (item.Deadline is not null)
            {
                var dl = QtTime.ToDateTime(item.Deadline);
                var today = dl.Date == DateTime.Today;
                var overdue = !item.Done && QtTime.IsOverdue(item.Deadline);
                var text = today ? "今天" : dl.Date == DateTime.Today.AddDays(1) ? "明天" : QtText.DeadlineText(item.Deadline);
                _date = new TextBlock
                {
                    Text = text, FontSize = 11, FontWeight = FontWeight.SemiBold,
                    HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
                    Foreground = Pal.B(overdue ? Color.Parse("#FF3B30") : (today && !item.Done ? prefs.Tint(dark) : Prefs.Muted(dark))),
                };
                ToolTip.SetTip(_date, (overdue ? "已逾期：" : "截止：") + dl.ToString("d"));
                Children.Add(_date);
            }
        }

        if (item.Tags.Count > 0)
        {
            _tags = new TextBlock
            {
                Text = string.Join(" ", item.Tags.Select(t => "#" + t)),
                FontSize = 11, FontWeight = FontWeight.Medium, Foreground = Pal.B(prefs.Tint(dark)),
                TextTrimming = TextTrimming.CharacterEllipsis, MaxLines = 1,
            };
            Children.Add(_tags);
        }

        if (item.Progress.Count > 0)
        {
            var total = item.Progress.Count;
            var finished = item.Progress.Count(s => s.Done);
            var pct = (int)Math.Round(finished * 100.0 / total);
            _progress = new TextBlock
            {
                Text = $"进度 {finished}/{total} · {pct}%", FontSize = 11, FontWeight = FontWeight.Medium,
                Foreground = Pal.B(Prefs.Muted(dark)),
            };
            ToolTip.SetTip(_progress, $"已完成 {finished} / {total} 个进度项");
            Children.Add(_progress);
        }
    }

    private double TitleHeightFor(double width)
    {
        var left = _detailed ? 33.0 : 6.0;
        var right = 6.0;
        if (_detailed)
        {
            right = 31.0 + (_priority is null ? 0 : 25.0) + (_date is null ? 0 : 42.0);
        }
        _titleLeft = left;
        _titleRight = right;
        _titleWidth = Math.Max(20, width - left - right);
        _title.MaxWidth = _titleWidth;
        _title.Width = _titleWidth;
        _title.Measure(new Size(_titleWidth, double.PositiveInfinity));
        _titleHeight = Math.Ceiling(_title.DesiredSize.Height);
        return _titleHeight;
    }

    public double HeightFor(double width)
    {
        var text = TitleHeightFor(width);
        var progressExtra = _progress is null ? 0.0 : 17.0;
        if (!_detailed) return text + progressExtra + (_prefs.Compact ? 2 : 4);
        var tagExtra = _tags is null ? 0.0 : 16.0;
        return Math.Max(_prefs.Compact ? 30 : 38, text + tagExtra + progressExtra + (_prefs.Compact ? 8 : 14));
    }

    protected override Size MeasureOverride(Size availableSize)
    {
        var w = double.IsInfinity(availableSize.Width) ? 394 : availableSize.Width;
        return new Size(w, HeightFor(w));
    }

    protected override Size ArrangeOverride(Size finalSize)
    {
        var w = finalSize.Width;
        var h = finalSize.Height;
        var textH = _titleHeight;
        var tagSpace = _detailed && _tags is not null ? 16.0 : 0.0;
        var progressSpace = _progress is null ? 0.0 : 17.0;
        var total = textH + tagSpace + progressSpace;
        var contentTop = Math.Floor((h - total) / 2);
        var cursor = contentTop;
        _title.Arrange(new Rect(_titleLeft, cursor, _titleWidth, textH));
        cursor += textH;
        if (progressSpace > 0 && _progress is not null)
        {
            cursor += 1;
            _progress.Arrange(new Rect(_titleLeft, cursor, _titleWidth, 16));
            cursor += 16;
        }
        if (tagSpace > 0 && _tags is not null)
        {
            cursor += 1;
            _tags.Arrange(new Rect(_titleLeft, cursor, _titleWidth, 15));
        }
        if (_detailed)
        {
            _check.Arrange(new Rect(4, Math.Floor((h - 26) / 2), 28, 26));
            _more.Arrange(new Rect(w - 29, Math.Floor((h - 26) / 2), 24, 26));
            if (_priority is not null) _priority.Arrange(new Rect(w - 54, Math.Floor((h - 17) / 2), 20, 17));
            if (_date is not null) _date.Arrange(new Rect(_titleLeft + _titleWidth, Math.Floor((h - 16) / 2), 42, 16));
        }
        return finalSize;
    }
}

/// <summary>展开的进度清单（Rows.swift 的 ProgressDetailView 移植）。</summary>
public sealed class ProgressDetailView : Border
{
    public sealed class D : Panel
    {
        private readonly TodoItem _item;
        private readonly Prefs _prefs;
        private readonly bool _dark;
        private readonly RowCallbacks _cb;
        private readonly List<Control> _checkboxes = new();
        private readonly List<Control> _deletes = new();
        private readonly TextBox _add;

        public D(TodoItem item, Prefs prefs, bool dark, RowCallbacks cb)
        {
            _item = item; _prefs = prefs; _dark = dark; _cb = cb;
            foreach (var step in item.Progress)
            {
                var tb = new TextBlock
                {
                    Text = step.Title, FontSize = 12,
                    Foreground = Pal.B(step.Done ? Prefs.Muted(dark) : Prefs.Ink(dark)),
                    TextDecorations = step.Done ? TextDecorations.Strikethrough : null,
                    VerticalAlignment = VerticalAlignment.Center, TextWrapping = TextWrapping.Wrap,
                };
                var chk = new CheckBox { IsChecked = step.Done, Content = tb, Tag = step.Id, Padding = new Thickness(0, 0, 0, 0), MaxHeight = 22 };
                chk.IsCheckedChanged += (_, _) => _cb.ToggleStep(item.Id, step.Id);
                _checkboxes.Add(chk);
                Children.Add(chk);

                var del = new TextBlock { Text = "×", FontSize = 14, Foreground = Pal.B(Prefs.Muted(dark)), VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center };
                var delBox = new Border { Child = del, Background = Brushes.Transparent, Cursor = new Cursor(StandardCursorType.Hand) };
                ToolTip.SetTip(delBox, "删除进度项");
                delBox.PointerPressed += (_, e) => { e.Handled = true; _cb.DeleteStep(item.Id, step.Id); };
                _deletes.Add(delBox);
                Children.Add(delBox);
            }
            _add = new TextBox
            {
                Watermark = item.Progress.Count == 0 ? "添加第一个进度项，回车保存" : "继续添加进度项，回车保存",
                FontSize = 12, BorderThickness = new Thickness(1), MinHeight = 22, Padding = new Thickness(4, 1, 4, 1),
            };
            _add.KeyDown += (_, e) =>
            {
                if (e.Key != Key.Enter) return;
                e.Handled = true;
                var v = _add.Text?.Trim() ?? string.Empty;
                if (v.Length == 0) return;
                _add.Text = string.Empty;
                _cb.AddStep(item.Id, v);
            };
            Children.Add(_add);
        }

        public double NeedHeight => _item.Progress.Count * 25 + 34;

        protected override Size MeasureOverride(Size availableSize)
        {
            var w = double.IsInfinity(availableSize.Width) ? 394 : availableSize.Width;
            return new Size(w, NeedHeight);
        }

        protected override Size ArrangeOverride(Size finalSize)
        {
            var w = finalSize.Width;
            var y = 3.0;
            for (int i = 0; i < _checkboxes.Count; i++)
            {
                _checkboxes[i].Arrange(new Rect(30, y, Math.Max(20, w - 60), 22));
                _deletes[i].Arrange(new Rect(w - 27, y, 20, 22));
                y += 25;
            }
            _add.Arrange(new Rect(30, y + 1, Math.Max(20, w - 37), 22));
            return finalSize;
        }
    }

    public ProgressDetailView(TodoItem item, Prefs prefs, bool dark, RowCallbacks cb)
    {
        CornerRadius = new CornerRadius(9);
        Background = Pal.Alpha(Prefs.Card(dark), 0.45);
        Child = new D(item, prefs, dark, cb);
    }
}

public sealed class SectionSpec
{
    public required string Title { get; init; }
    public required List<TodoItem> Items { get; init; }
    public bool Collapsed { get; init; }
    public bool Toggleable { get; init; }
    public string? Tag { get; init; }
}
