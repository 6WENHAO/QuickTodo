using System.Drawing;
using System.Reflection;

namespace QuickTodo.Windows;

internal static class AppIcon
{
    private static Icon? _cached;

    /// <summary>从内嵌资源加载应用图标（exe、窗口、托盘共用）。</summary>
    public static Icon? Load()
    {
        if (_cached is not null) return _cached;
        try
        {
            var stream = typeof(AppIcon).Assembly.GetManifestResourceStream("AppIcon.ico");
            if (stream is null) return null;
            _cached = new Icon(stream);
        }
        catch
        {
        }
        return _cached;
    }
}
