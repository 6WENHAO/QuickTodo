using Avalonia;

namespace QuickTodo.Windows;

internal static class Program
{
    [STAThread]
    public static int Main(string[] args)
    {
        App.StartupArgs = args;
        var deep = args.FirstOrDefault(a => a.StartsWith("quicktodo://", StringComparison.OrdinalIgnoreCase));

        // 单实例：第二次启动时把命令（显示窗口 / quicktodo:// 深链导入）经命名管道转发给第一个实例
        if (!WindowsIntegration.AcquireMutex())
        {
            WindowsIntegration.SendCommand(deep is null ? "show" : "import|" + deep);
            return 0;
        }

        WindowsIntegration.RegisterProtocol();
        WindowsIntegration.Listen(cmd => App.ControllerInstance?.OnIpcCommand(cmd));

        BuildAvaloniaApp().StartWithClassicDesktopLifetime(args);
        return 0;
    }

    public static AppBuilder BuildAvaloniaApp() =>
        AppBuilder.Configure<App>()
            .UsePlatformDetect()
            .LogToTrace();
}
