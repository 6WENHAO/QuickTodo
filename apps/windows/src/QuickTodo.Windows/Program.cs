using System.Text.Json;

namespace QuickTodo.Windows;

internal static class Program
{
    private const string DeepLinkPrefix = "quicktodo://";

    [STAThread]
    private static int Main(string[] args)
    {
        // 分享页「导入到 QuickTodo」会通过 quicktodo://import?link=… 唤起本进程
        string? deepLinkArg = null;
        foreach (var arg in args)
        {
            if (!string.IsNullOrWhiteSpace(arg) && arg.StartsWith(DeepLinkPrefix, StringComparison.OrdinalIgnoreCase))
            {
                deepLinkArg = arg.Trim();
                break;
            }
        }

        // 单实例：已在运行时，把「显示弹窗 / 导入分享」命令经命名管道转给第一个实例后退出
        using var mutex = new Mutex(true, "QuickTodo.Windows.SingleInstance", out bool createdNew);
        if (!createdNew)
        {
            SingleInstance.SendCommand(deepLinkArg is null ? "show" : "import|" + deepLinkArg);
            return 0;
        }

        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        try { Application.SetHighDpiMode(HighDpiMode.PerMonitorV2); } catch { /* 老系统忽略 */ }

        var settings = Settings.Load();
        DeepLink.RegisterProtocol();

        byte[] appHtml;
        try
        {
            appHtml = LoadAppHtml();
        }
        catch (Exception ex)
        {
            MessageBox.Show("无法加载内置网页工作台：" + ex.Message, "QuickTodo", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }

        MiniHttpServer server;
        try
        {
            server = MiniHttpServer.Start(() => settings.ServerUrl, appHtml);
        }
        catch (Exception ex)
        {
            MessageBox.Show("无法启动本地服务：" + ex.Message, "QuickTodo", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }

        var app = new QuickTodoApp(settings, server);
        SingleInstance.Listen(app.OnIpcCommand);
        if (deepLinkArg is not null) app.HandleDeepLinkArg(deepLinkArg);

        try
        {
            Application.Run(app);
        }
        finally
        {
            server.Dispose();
            try { mutex.ReleaseMutex(); } catch { }
        }
        return 0;
    }

    private static byte[] LoadAppHtml()
    {
        using var stream = typeof(Program).Assembly.GetManifestResourceStream("app.html")
            ?? throw new InvalidOperationException("缺少内嵌资源 app.html");
        using var ms = new MemoryStream();
        stream.CopyTo(ms);
        return ms.ToArray();
    }
}
