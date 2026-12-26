using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Path = Avalonia.Controls.Shapes.Path;
using Ellipse = Avalonia.Controls.Shapes.Ellipse;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.Immutable;

namespace QuickTodo.Windows.Ui;

public static class Pal
{
    public static IBrush B(Color c) => new SolidColorBrush(c);
    public static Color AColor(Color c, double a) =>
        Color.FromArgb((byte)Math.Round(Math.Clamp(a, 0, 1) * 255), c.R, c.G, c.B);
    public static IBrush Alpha(Color c, double a) =>
        new SolidColorBrush(Color.FromArgb((byte)Math.Round(Math.Clamp(a, 0, 1) * 255), c.R, c.G, c.B));

    public static readonly string[] AccentNames = { "青绿", "蓝色", "紫色", "橙色" };
    public static readonly string[] ImportanceLabels = { "高", "中", "低" };

    public static Color ImportanceColor(int importance) => importance switch
    {
        0 => Color.Parse("#FF3B30"),
        1 => Color.Parse("#FF9500"),
        _ => Color.Parse("#007AFF"),
    };

    public static FontWeight Weight(bool bold) => bold ? FontWeight.SemiBold : FontWeight.Medium;
    public static readonly FontWeight SemiBold = FontWeight.SemiBold;
    public static readonly FontWeight Bold = FontWeight.Bold;
}

/// <summary>用矢量图形画的图标（对应 mac 版的 SF Symbols）。</summary>
public static class Icons
{
    private static Control Wrap(Canvas c, double size) => new Viewbox
    {
        Width = size, Height = size, Stretch = Stretch.Uniform, Child = c, VerticalAlignment = VerticalAlignment.Center,
    };

    private static Path P(string data, IBrush brush, IBrush? fill = null, double strokeWidth = 1.8) => new()
    {
        Data = Geometry.Parse(data), Stroke = brush, Fill = fill, StrokeThickness = strokeWidth,
        StrokeLineCap = PenLineCap.Round, StrokeJoin = PenLineJoin.Round,
    };

    public static Control Make(string kind, double size, IBrush brush)
    {
        var c = new Canvas { Width = 24, Height = 24 };
        switch (kind)
        {
            case "circle":
                c.Children.Add(new Ellipse { Width = 20, Height = 20, Margin = new Thickness(2), Stroke = brush, StrokeThickness = 1.7, Fill = Brushes.Transparent });
                break;
            case "check-circle":
            {
                c.Children.Add(new Ellipse { Width = 20, Height = 20, Margin = new Thickness(2), Fill = brush });
                var chk = P("M7.5 12.2 L10.6 15.2 L16.6 8.9", Brushes.White, null, 2.0);
                c.Children.Add(chk);
                break;
            }
            case "check-circle-outline":
            {
                c.Children.Add(new Ellipse { Width = 20, Height = 20, Margin = new Thickness(2), Stroke = brush, StrokeThickness = 1.6, Fill = Brushes.Transparent });
                c.Children.Add(P("M7.5 12.2 L10.6 15.2 L16.6 8.9", brush, null, 1.8));
                break;
            }
            case "plus-circle":
            {
                c.Children.Add(new Ellipse { Width = 20, Height = 20, Margin = new Thickness(2), Fill = brush });
                c.Children.Add(P("M12 8 L12 16", Brushes.White, null, 2.0));
                c.Children.Add(P("M8 12 L16 12", Brushes.White, null, 2.0));
                break;
            }
            case "xmark":
                c.Children.Add(P("M6.5 6.5 L17.5 17.5 M17.5 6.5 L6.5 17.5", brush, null, 1.9));
                break;
            case "ellipsis":
                for (int i = 0; i < 3; i++)
                {
                    var dot = new Ellipse { Width = 3.4, Height = 3.4, Fill = brush };
                    Canvas.SetLeft(dot, 5.4 + i * 5);
                    Canvas.SetTop(dot, 10.3);
                    c.Children.Add(dot);
                }
                break;
            case "gear":
                c.Children.Add(P("M12 15.5 A3.5 3.5 0 1 0 12 8.5 A3.5 3.5 0 1 0 12 15.5 Z", brush, null, 1.7));
                c.Children.Add(P("M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1 0 2.83 2 2 0 0 1-2.83 0l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-2 2 2 2 0 0 1-2-2v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83 0 2 2 0 0 1 0-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1-2-2 2 2 0 0 1 2-2h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 0-2.83 2 2 0 0 1 2.83 0l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 2-2 2 2 0 0 1 2 2v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 0 2 2 0 0 1 0 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 2 2 2 2 0 0 1-2 2h-.09a1.65 1.65 0 0 0-1.51 1z", brush, null, 1.5));
                break;
            case "pin":
                c.Children.Add(P("M12 17v5 M9 10.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V16a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-.76a2 2 0 0 0-1.11-1.79l-1.78-.9A2 2 0 0 1 15 10.76V7a1 1 0 0 1 1-1 2 2 0 0 0 0-4H8a2 2 0 0 0 0 4 1 1 0 0 1 1 1z", brush, null, 1.6));
                break;
            case "pin-fill":
                c.Children.Add(P("M15 4H9a1 1 0 0 0-.4 1.9A2 2 0 0 0 10 8v2.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 6 15.24V16a1 1 0 0 0 1 1h4v5h2v-5h4a1 1 0 0 0 1-1v-.76a2 2 0 0 0-1.11-1.79l-1.78-.9A2 2 0 0 1 14 10.76V8a2 2 0 0 0 1.4-2.1A1 1 0 0 0 15 4z", brush, brush, 1.2));
                break;
            case "checkmark":
                c.Children.Add(P("M5 12.5 L9.5 17 L19 7", brush, null, 2.0));
                break;
            case "chevron-right":
                c.Children.Add(P("M9 6 L15 12 L9 18", brush, null, 1.8));
                break;
            default:
                c.Children.Add(new Ellipse { Width = 18, Height = 18, Margin = new Thickness(3), Fill = brush });
                break;
        }
        return Wrap(c, size);
    }
}

/// <summary>mac 版 NSSegmentedControl 的替身。</summary>
public sealed class Segmented : Border
{
    private readonly List<Border> _cells = new();
    private readonly List<TextBlock> _labels = new();
    private int _selected;
    public event Action<int>? SelectionChanged;

    public int SelectedIndex
    {
        get => _selected;
        set
        {
            var v = Math.Clamp(value, 0, Math.Max(0, _cells.Count - 1));
            if (v == _selected) return;
            _selected = v;
            Refresh();
        }
    }

    public Color Tint { get; set; } = Color.Parse("#007469");
    public Color Ink { get; set; } = Color.Parse("#112529");
    public Color Muted { get; set; } = Color.Parse("#52646A");
    public Color CardColor { get; set; } = Colors.White;

    public Segmented(string[] labels, int selected = 0, double fontSize = 12, double height = 26)
    {
        CornerRadius = new CornerRadius(7);
        Padding = new Thickness(2);
        Height = height;
        _selected = selected;
        var grid = new Grid();
        for (int i = 0; i < labels.Length; i++)
        {
            grid.ColumnDefinitions.Add(new ColumnDefinition(1, GridUnitType.Star));
            var tb = new TextBlock
            {
                Text = labels[i], FontSize = fontSize, TextAlignment = TextAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center,
            };
            var cell = new Border { Child = tb, CornerRadius = new CornerRadius(5), Margin = new Thickness(1) };
            Grid.SetColumn(cell, i);
            var index = i;
            cell.PointerPressed += (_, e) => { e.Handled = true; Pick(index); };
            grid.Children.Add(cell);
            _cells.Add(cell);
            _labels.Add(tb);
        }
        Child = grid;
        Refresh();
    }

    private void Pick(int index)
    {
        if (_selected == index) return;
        _selected = index;
        Refresh();
        SelectionChanged?.Invoke(index);
    }

    public void SetColors(bool dark)
    {
        Ink = Prefs.Ink(dark);
        Muted = Prefs.Muted(dark);
        CardColor = Prefs.Card(dark);
        Background = Pal.B(dark ? Color.Parse("#2C393E") : Color.Parse("#E4EAE8"));
        Refresh();
    }

    public void Refresh()
    {
        for (int i = 0; i < _cells.Count; i++)
        {
            var sel = i == _selected;
            _cells[i].Background = sel ? Pal.B(CardColor) : Brushes.Transparent;
            _labels[i].Foreground = Pal.B(sel ? Ink : Muted);
            _labels[i].FontWeight = sel ? FontWeight.SemiBold : FontWeight.Normal;
        }
        if (Background is null) Background = Pal.B(Color.Parse("#E4EAE8"));
    }
}

/// <summary>mac 版 NSSwitch 的替身。</summary>
public sealed class Switch : Border
{
    private readonly Border _thumb = new();
    private bool _on;
    public event Action<bool>? Toggled;
    public Color Tint { get; set; } = Color.Parse("#007469");
    public Color Muted { get; set; } = Color.Parse("#52646A");

    public bool IsOn
    {
        get => _on;
        set { _on = value; Refresh(); }
    }

    public bool EnabledState { get; set; } = true;

    public Switch(bool on = false)
    {
        _on = on;
        Width = 38; Height = 22; CornerRadius = new CornerRadius(11);
        _thumb.Width = 18; _thumb.Height = 18; _thumb.CornerRadius = new CornerRadius(9);
        _thumb.Background = Brushes.White;
        _thumb.HorizontalAlignment = HorizontalAlignment.Left;
        _thumb.Margin = new Thickness(2, 0, 0, 0);
        _thumb.VerticalAlignment = VerticalAlignment.Center;
        Child = _thumb;
        PointerPressed += (_, e) => { e.Handled = true; if (!EnabledState) return; _on = !_on; Refresh(); Toggled?.Invoke(_on); };
        Refresh();
    }

    public void Refresh()
    {
        Background = Pal.B(_on ? Tint : Color.Parse("#9AA7A5"));
        Opacity = EnabledState ? 1 : 0.4;
        _thumb.HorizontalAlignment = _on ? HorizontalAlignment.Right : HorizontalAlignment.Left;
        _thumb.Margin = new Thickness(_on ? 0 : 2, 0, _on ? 2 : 0, 0);
    }
}
