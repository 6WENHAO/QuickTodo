using System.IO.Pipes;
using System.Text;
using Avalonia.Threading;
using Microsoft.Win32;

namespace QuickTodo.Windows;

public static class WindowsIntegration
{
    private const string PipeName = "QuickTodo.Windows.Ipc";
    private const string MutexName = "QuickTodo.Windows.SingleInstance";
    public static bool IsFirstInstance { get; private set; }
    private static Mutex? _mutex;

    public static bool AcquireMutex()
    {
        _mutex = new Mutex(true, MutexName, out var created);
        IsFirstInstance = created;
        return created;
    }

    public static bool SendCommand(string command)
    {
        for (int attempt = 0; attempt < 2; attempt++)
        {
            try
            {
                using var client = new NamedPipeClientStream(".", PipeName, PipeDirection.Out);
                client.Connect(2000);
                using var writer = new StreamWriter(client, Encoding.UTF8);
                writer.Write(command);
                writer.Flush();
                return true;
            }
            catch
            {
                if (attempt == 0) Thread.Sleep(400);
            }
        }
        return false;
    }

    public static void Listen(Action<string> onCommand)
    {
        if (!OperatingSystem.IsWindows()) return;
        _ = Task.Run(async () =>
        {
            if (!OperatingSystem.IsWindows()) return;
            while (true)
            {
                try
                {
                    using var server = new NamedPipeServerStream(PipeName, PipeDirection.In, 1, PipeTransmissionMode.Message, PipeOptions.Asynchronous);
                    await server.WaitForConnectionAsync().ConfigureAwait(false);
                    using var reader = new StreamReader(server, Encoding.UTF8);
                    var cmd = await reader.ReadToEndAsync().ConfigureAwait(false);
                    if (!string.IsNullOrEmpty(cmd)) Dispatcher.UIThread.Post(() => onCommand(cmd));
                }
                catch { return; }
            }
        });
    }

    public static void RegisterProtocol()
    {
        if (!OperatingSystem.IsWindows()) return;
        try
        {
            var exe = Environment.ProcessPath;
            if (string.IsNullOrEmpty(exe)) return;
            using var key = Registry.CurrentUser.CreateSubKey(@"Software\Classes\quicktodo");
            if (key is null) return;
            key.SetValue("", "URL:QuickTodo");
            key.SetValue("URL Protocol", string.Empty);
            using var command = key.CreateSubKey(@"shell\open\command");
            command?.SetValue("", "\"" + exe + "\" \"%1\"");
        }
        catch { }
    }

    public static void SetLaunchOnStartup(bool enabled)
    {
        if (!OperatingSystem.IsWindows()) return;
        try
        {
            const string runKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
            using var key = Registry.CurrentUser.OpenSubKey(runKey, writable: true) ?? Registry.CurrentUser.CreateSubKey(runKey);
            if (key is null) return;
            if (enabled)
            {
                var exe = Environment.ProcessPath;
                if (!string.IsNullOrEmpty(exe)) key.SetValue("QuickTodo", "\"" + exe + "\"");
            }
            else key.DeleteValue("QuickTodo", throwOnMissingValue: false);
        }
        catch { }
    }

    public static bool OpenUrl(string url)
    {
        try
        {
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(url) { UseShellExecute = true });
            return true;
        }
        catch { return false; }
    }
}
