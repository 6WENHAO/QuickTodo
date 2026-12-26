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
    /// <summary>返回定时器句柄，调用方可在新动画开始前停止旧动画，避免多个动画同时改写同一属性。</summary>
    public static DispatcherTimer Run(double seconds, Action<double> onTick, Action? onDone = null)
    {
        var start = DateTime.UtcNow;
        var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(16) };
        timer.Tick += (_, _) =>
        {
            try
            {
                var t = Math.Min(1, (DateTime.UtcNow - start).TotalSeconds / Math.Max(0.001, seconds));
                onTick(t);
                if (t < 1) return;
                timer.Stop();
                onDone?.Invoke();
            }
            catch (ObjectDisposedException) { timer.Stop(); }
        };
        timer.Start();
        return timer;
    }

    public static double Ease(double t) => t * t * (3 - 2 * t);

    /// <summary>快速起步的缓出曲线：用于文字淡入/淡出，让文字尽快清晰出现或干净消失，减少半透明重影时间。</summary>
    public static double EaseOut(double t) => 1 - Math.Pow(1 - t, 3);
}

/// <summary>主窗口：透明无边框圆角面板；浮窗态（右上角常驻）/ 图标弹窗态（任务栏上方弹出、缩放动画）。</summary>
public sealed class PanelWindow : Window
{
    private readonly Controller _c;
    private readonly Border _surface = new();
    private readonly ContentControl _host = new();
    private Control? _current;
    private DispatcherTimer? _sizeTimer;
    private DispatcherTimer? _animTimer;

    public Control? Current => _current;
    public Border Surface => _surface;

    /// <summary>内容层透明度：浮窗展开/收起时用于文字渐隐渐显（与弹窗整体 _surface.Opacity 分开）。</summary>
    public double ContentOpacity
    {
        get => _host.Opacity;
        set => _host.Opacity = Math.Clamp(value, 0, 1);
    }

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
        try
        {
            using var iconStream = System.Reflection.Assembly.GetExecutingAssembly().GetManifestResourceStream("AppIcon.ico");
            if (iconStream is not null) Icon = new WindowIcon(iconStream);
        }
        catch { }

        _surface.CornerRadius = new CornerRadius(19);
        _surface.ClipToBounds = true;
        _surface.BorderThickness = new Thickness(1);
        _surface.Child = _host;
        Content = _surface;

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

    /// <summary>尺寸动画是否正在进行（悬停防抖定时器据此跳过静默校正，避免打断渐变动画）。</summary>
    public bool IsAnimatingSize => _sizeTimer is { IsEnabled: true };

    public void SetPanelSize(double w, double h, bool animated)
    {
        try
        {
            if (Math.Abs(Width - w) < 0.5 && Math.Abs(Height - h) < 0.5) return;
            _sizeTimer?.Stop();
            _sizeTimer = null;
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
                try
                {
                    var t = Math.Min(1, (DateTime.UtcNow - start).TotalSeconds / 0.20);
                    var e = Anim.Ease(t);
                    Width = sw + (w - sw) * e;
                    Height = sh + (h - sh) * e;
                    if (t < 1) return;
                    _sizeTimer?.Stop();
                    _sizeTimer = null;
                    Width = w; Height = h;
                }
                catch (ObjectDisposedException) { _sizeTimer?.Stop(); _sizeTimer = null; }
            };
            _sizeTimer.Start();
        }
        catch (ObjectDisposedException) { }
    }

    // ---------- 定位 ----------

    /// <summary>Avalonia 的 Screen.WorkingArea 与 Window.Position 同样使用物理像素，不能再除以 Scaling。</summary>
    public (double X, double Y, double W, double H) WorkArea()
    {
        var screen = Screens.ScreenFromWindow(this) ?? Screens.Primary ?? Screens.All.FirstOrDefault();
        if (screen is null) return (0, 0, 1920, 1080);
        var wa = screen.WorkingArea;
        return (wa.X, wa.Y, wa.Width, wa.Height);
    }

    public void PlaceTopRight(double w, double h)
    {
        try
        {
            var screen = Screens.ScreenFromWindow(this) ?? Screens.Primary ?? Screens.All.FirstOrDefault();
            if (screen is null) return;
            var s = screen.Scaling;
            var (wx, wy, ww, _) = WorkArea();
            var x = (int)Math.Round(wx + ww - (w + 16) * s);
            var y = (int)Math.Round(wy + 4 * s);
            Position = new PixelPoint(x, y);
        }
        catch (ObjectDisposedException) { }
    }


    public void PlaceCenter()
    {
        try
        {
            var screen = Screens.Primary ?? Screens.All.FirstOrDefault();
            if (screen is null) return;
            var s = screen.Scaling;
            var (wx, wy, ww, wh) = WorkArea();
            var x = wx + (ww - Width * s) / 2;
            var y = wy + (wh - Height * s) / 2;
            Position = new PixelPoint((int)Math.Round(x), (int)Math.Round(y));
        }
        catch (ObjectDisposedException) { }
    }

    public void PlacePopup(double w, double h, int? anchorX = null)
    {
        try
        {
            var screen = Screens.ScreenFromWindow(this) ?? Screens.Primary ?? Screens.All.FirstOrDefault();
            if (screen is null) return;
            var s = screen.Scaling;
            // WorkArea() 与 anchorX（GetCursorPos）都是物理像素；只有窗口逻辑宽高需要乘 s
            var (wx, wy, ww, wh) = WorkArea();
            double anchor = anchorX ?? (wx + ww - 8 * s);
            var x = Math.Min(Math.Max(anchor - w * s / 2, wx + 8 * s), wx + ww - w * s - 8 * s);
            var y = Math.Max(wy + 8 * s, wy + wh - (h + 6) * s);
            Diag.Log($"placePopup wa={wx},{wy},{ww},{wh} s={s} anchor={anchor} -> {x},{y}");
            Position = new PixelPoint((int)Math.Round(x), (int)Math.Round(y));
        }
        catch (ObjectDisposedException) { }
    }

    // ---------- 打开/关闭动画 ----------
    // 动画作用于整个圆角面板，以底边中央为轴心（从任务栏方向展开），只做 RenderTransform，不改变布局。

    private void StopAnimation()
    {
        _animTimer?.Stop();
        _animTimer = null;
    }

    public void PlayOpenAnimation()
    {
        StopAnimation();
        var scale = new ScaleTransform(0.10, 0.10);
        _surface.RenderTransformOrigin = new RelativePoint(0.5, 1, RelativeUnit.Relative);
        _surface.RenderTransform = scale;
        _surface.Opacity = 0;
        _animTimer = Anim.Run(0.24, t =>
        {
            var e = 1 - Math.Pow(1 - t, 3);
            scale.ScaleX = 0.10 + 0.90 * e;
            scale.ScaleY = 0.10 + 0.90 * e;
            _surface.Opacity = e;
        });
    }

    public void ResetOpenAnimation()
    {
        StopAnimation();
        _surface.RenderTransform = null;
        _surface.Opacity = 1;
        _host.Opacity = 1;
    }

    public void PlayCloseAnimation(Action onDone)
    {
        StopAnimation();
        var sc = _surface.RenderTransform as ScaleTransform;
        var from = sc?.ScaleX ?? 1;
        var fromOpacity = _surface.Opacity;
        if (sc is null)
        {
            sc = new ScaleTransform(1, 1);
            _surface.RenderTransformOrigin = new RelativePoint(0.5, 1, RelativeUnit.Relative);
            _surface.RenderTransform = sc;
        }
        _animTimer = Anim.Run(0.18, t =>
        {
            var e = t * t;
            sc.ScaleX = from + (0.10 - from) * e;
            sc.ScaleY = from + (0.10 - from) * e;
            _surface.Opacity = fromOpacity * (1 - e);
        }, () =>
        {
            ResetOpenAnimation();
            onDone();
        });
    }
}
