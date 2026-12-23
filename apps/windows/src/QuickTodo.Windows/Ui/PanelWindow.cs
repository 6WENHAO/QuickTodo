using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;

namespace QuickTodo.Windows.Ui;

public static class Anim
{
    public static void Run(double seconds, Action<double> onTick, Action? onDone = null)
    {
        var start = DateTime.UtcNow;
        var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(16) };
        timer.Tick += (_, _) =>
        {
            var t = Math.Min(1, (DateTime.UtcNow - start).TotalSeconds / Math.Max(0.001, seconds));
            onTick(t);
            if (t < 1) return;
            timer.Stop();
            onDone?.Invoke();
        };
        timer.Start();
    }

    public static double Ease(double t) => t * t * (3 - 2 * t);
}

/// <summary>弹窗顶部中央指向托盘图标的小尖（StatusPopupArrowView 的移植）。</summary>
public sealed class PopupArrow : Control
{
    public Color FillColor { get; set; } = Colors.White;
    public Color StrokeColor { get; set; } = Color.FromArgb(30, 0, 0, 0);

    public override void Render(DrawingContext context)
    {
        var w = Bounds.Width;
        var h = Bounds.Height;
        if (w <= 1 || h <= 1) return;
        var mid = w / 2;
        var top = Math.Min(12, h);
        var half = w / 2 - 1;
        var shape = new StreamGeometry();
        using (var g = shape.Open())
        {
            g.BeginFigure(new Point(mid - half, top), true);
            g.CubicBezierTo(new Point(mid - half * 0.52, top), new Point(mid - half * 0.22, 4), new Point(mid, 0));
            g.CubicBezierTo(new Point(mid + half * 0.22, 4), new Point(mid + half * 0.52, top), new Point(mid + half, top));
            g.LineTo(new Point(mid + half, h));
            g.LineTo(new Point(mid - half, h));
            g.EndFigure(true);
        }
        context.DrawGeometry(new SolidColorBrush(FillColor), null, shape);

        var edge = new StreamGeometry();
        using (var g = edge.Open())
        {
            g.BeginFigure(new Point(mid - half, top), false);
            g.CubicBezierTo(new Point(mid - half * 0.52, top), new Point(mid - half * 0.22, 4), new Point(mid, 0));
            g.CubicBezierTo(new Point(mid + half * 0.22, 4), new Point(mid + half * 0.52, top), new Point(mid + half, top));
            g.EndFigure(false);
        }
        context.DrawGeometry(null, new Pen(new SolidColorBrush(StrokeColor), 1), edge);
    }
}

/// <summary>主窗口：透明无边框圆角面板；浮窗态（右上角常驻）/ 图标弹窗态（带尖角、缩放动画）。</summary>
public sealed class PanelWindow : Window
{
    private readonly Controller _c;
    private readonly Grid _grid = new();
    private readonly Border _surface = new();
    private readonly ContentControl _host = new();
    private readonly PopupArrow _arrow = new();
    private readonly RowDefinition _arrowRow = new(new GridLength(0));
    private Control? _current;
    private double _animW, _animH;
    private DispatcherTimer? _sizeTimer;
    private bool _animatingOpen;

    public Control? Current => _current;
    public Border Surface => _surface;

    public PanelWindow(Controller c)
    {
        _c = c;
        Title = "快速待办";
        SystemDecorations = SystemDecorations.None;
        CanResize = false;
        ShowInTaskbar = false;
        WindowStartupLocation = WindowStartupLocation.Manual;
        Background = Brushes.Transparent;
        TransparencyLevelHint = new[] { WindowTransparencyLevel.Transparent };
        ExtendClientAreaToDecorationsHint = false;
        Width = 420; Height = 540;

        _surface.CornerRadius = new CornerRadius(19);
        _surface.ClipToBounds = true;
        _surface.BorderThickness = new Thickness(1);
        _surface.Child = _host;

        _grid.RowDefinitions.Add(_arrowRow);
        _grid.RowDefinitions.Add(new RowDefinition(1, GridUnitType.Star));
        _arrow.IsVisible = false;
        Grid.SetRow(_arrow, 0);
        Grid.SetRow(_surface, 1);
        _grid.Children.Add(_arrow);
        _grid.Children.Add(_surface);
        Content = _grid;

        PointerEntered += (_, _) => _c.SetHovered(true);
        PointerExited += (_, _) => _c.SetHovered(false);
        PointerPressed += (_, e) =>
        {
            if (e.Handled) return;
            if (e.GetCurrentPoint(this).Properties.PointerUpdateKind == PointerUpdateKind.LeftButtonPressed)
            {
                try { BeginMoveDrag(e); } catch { }
            }
        };
        Deactivated += (_, _) => _c.OnWindowDeactivated();
    }

    public void SetContent(Control content)
    {
        _current = content;
        _host.Content = content;
    }

    // ---------- 尺寸 ----------

    public void SetPanelSize(double w, double h, bool animated)
    {
        if (Math.Abs(Width - w) < 0.5 && Math.Abs(Height - h) < 0.5) return;
        _sizeTimer?.Stop();
        if (!animated)
        {
            Width = w; Height = h;
            return;
        }
        var sw = Width; var sh = Height;
        var start = DateTime.UtcNow;
        _sizeTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(16) };
        _sizeTimer.Tick += (_, _) =>
        {
            var t = Math.Min(1, (DateTime.UtcNow - start).TotalSeconds / 0.20);
            var e = Anim.Ease(t);
            Width = sw + (w - sw) * e;
            Height = sh + (h - sh) * e;
            if (t < 1) return;
            _sizeTimer?.Stop();
            Width = w; Height = h;
        };
        _sizeTimer.Start();
    }

    // ---------- 弹窗尖角 ----------

    public void SetArrow(bool visible)
    {
        _arrow.IsVisible = visible;
        _arrowRow.Height = visible ? new GridLength(12) : new GridLength(0);
    }

    public void SetArrowColors(Color fill, Color stroke)
    {
        _arrow.FillColor = fill;
        _arrow.StrokeColor = stroke;
        _arrow.InvalidateVisual();
    }

    // ---------- 定位 ----------

    public (double X, double Y, double W, double H) WorkArea()
    {
        var screen = Screens.ScreenFromWindow(this) ?? Screens.Primary ?? Screens.All.FirstOrDefault();
        if (screen is null) return (0, 0, 1920, 1080);
        var wa = screen.WorkingArea;
        var s = screen.Scaling;
        return (wa.X / s, wa.Y / s, wa.Width / s, wa.Height / s);
    }

    public void PlaceTopRight(double w, double h)
    {
        var screen = Screens.ScreenFromWindow(this) ?? Screens.Primary ?? Screens.All.FirstOrDefault();
        if (screen is null) return;
        var s = screen.Scaling;
        var wa = screen.WorkingArea;
        var x = (int)Math.Round(wa.X + wa.Width - (w + 16) * s);
        var y = (int)Math.Round(wa.Y + 4 * s);
        Position = new PixelPoint(x, y);
    }


    public void PlaceCenter()
    {
        var screen = Screens.Primary ?? Screens.All.FirstOrDefault();
        if (screen is null) return;
        var s = screen.Scaling;
        var wa = screen.WorkingArea;
        var x = wa.X + (wa.Width - Width * s) / 2;
        var y = wa.Y + (wa.Height - Height * s) / 2;
        Position = new PixelPoint((int)Math.Round(x), (int)Math.Round(y));
    }

    public void PlacePopup(double w, double h, int? anchorX = null)
    {
        var screen = Screens.ScreenFromWindow(this) ?? Screens.Primary ?? Screens.All.FirstOrDefault();
        if (screen is null) return;
        var s = screen.Scaling;
        var wa = screen.WorkingArea;
        double anchor = anchorX ?? (wa.X + wa.Width * s * 0.85);
        var x = Math.Min(Math.Max(anchor - w * s / 2, wa.X + 8 * s), wa.X + wa.Width - w * s - 8 * s);
        var y = Math.Max(wa.Y + 8 * s, wa.Y + wa.Height - (h + 6) * s);
        Position = new PixelPoint((int)Math.Round(x), (int)Math.Round(y));
    }

    // ---------- 打开/关闭动画 ----------

    public void PlayOpenAnimation()
    {
        _animatingOpen = true;
        var scale = new ScaleTransform(0.10, 0.10);
        _host.RenderTransformOrigin = new RelativePoint(0.5, 0, RelativeUnit.Relative);
        _host.RenderTransform = scale;
        _host.Opacity = 0;
        var start = DateTime.UtcNow;
        Anim.Run(0.24, t =>
        {
            var e = 1 - Math.Pow(1 - t, 3);
            scale.ScaleX = 0.10 + 0.90 * e;
            scale.ScaleY = 0.10 + 0.90 * e;
            _host.Opacity = e;
        }, () => { _animatingOpen = false; });
    }

    public void ResetOpenAnimation()
    {
        _animatingOpen = false;
        if (_host.RenderTransform is ScaleTransform s) { s.ScaleX = 1; s.ScaleY = 1; }
        _host.RenderTransform = null;
        _host.Opacity = 1;
    }

    public void PlayCloseAnimation(Action onDone)
    {
        var scale = _host.RenderTransform as ScaleTransform;
        var from = scale?.ScaleX ?? 1;
        var fromOpacity = _host.Opacity;
        if (_host.RenderTransform is not ScaleTransform sc)
        {
            sc = new ScaleTransform(1, 1);
            _host.RenderTransformOrigin = new RelativePoint(0.5, 0, RelativeUnit.Relative);
            _host.RenderTransform = sc;
        }
        var start = DateTime.UtcNow;
        Anim.Run(0.18, t =>
        {
            var e = t * t;
            sc.ScaleX = from + (0.10 - from) * e;
            sc.ScaleY = from + (0.10 - from) * e;
            _host.Opacity = fromOpacity * (1 - e);
        }, () =>
        {
            ResetOpenAnimation();
            onDone();
        });
    }
}
