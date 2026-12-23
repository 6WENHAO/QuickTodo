using System.Runtime.InteropServices;
using Avalonia;

namespace QuickTodo.Windows;

internal static class Program
{
    [STAThread]
    public static int Main(string[] args)
    {
        App.StartupArgs = args;
        try
        {
            AppDomain.CurrentDomain.UnhandledException += (_, e) =>
                Diag.Log("UNHANDLED: " + e.ExceptionObject);
            TaskScheduler.UnobservedTaskException += (_, e) =>
            {
                Diag.Log("UNOBSERVED TASK: " + e.Exception);
                e.SetObserved();
            };

            Diag.Log("==== start " + UpdateService.CurrentVersion + " os=" + RuntimeInformation.OSDescription
                + " is64=" + Environment.Is64BitProcess + " args=[" + string.Join(" ", args) + "]");

            if (args.Any(a => a.Equals("--diagnose", StringComparison.OrdinalIgnoreCase)))
            {
                var info = "version=" + UpdateService.CurrentVersion + "\nos=" + RuntimeInformation.OSDescription
                    + "\n64bit=" + Environment.Is64BitProcess + "\nbase=" + AppContext.BaseDirectory
                    + "\ndata=" + Store.DataDirectory;
                try { File.WriteAllText(Path.Combine(Store.DataDirectory, "diagnose.txt"), info); } catch { }
                Diag.ShowMessage(info);
                return 0;
            }

            var deep = args.FirstOrDefault(a => a.StartsWith("quicktodo://", StringComparison.OrdinalIgnoreCase));

            // 单实例：第二次启动时把命令（显示窗口 / quicktodo:// 深链导入）经命名管道转发给第一个实例
            var first = WindowsIntegration.AcquireMutex();
            Diag.Log("mutex first=" + first);
            if (!first)
            {
                WindowsIntegration.SendCommand(deep is null ? "show" : "import|" + deep);
                return 0;
            }

            WindowsIntegration.RegisterProtocol();
            WindowsIntegration.Listen(cmd => App.ControllerInstance?.OnIpcCommand(cmd));

            BuildAvaloniaApp().StartWithClassicDesktopLifetime(args);
            Diag.Log("exit normally");
            return 0;
        }
        catch (Exception ex)
        {
            Diag.Error("Main", ex);
            return 1;
        }
    }

    public static AppBuilder BuildAvaloniaApp() =>
        AppBuilder.Configure<App>()
            .UsePlatformDetect()
            .LogToTrace();
}
