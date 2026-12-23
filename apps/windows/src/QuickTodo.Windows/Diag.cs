using System.Runtime.InteropServices;
using System.Text;

namespace QuickTodo.Windows;

/// <summary>启动诊断：写 %APPDATA%\QuickTodo\startup.log，致命错误弹 Win32 MessageBox。</summary>
public static class Diag
{
    public static string LogPath => Path.Combine(Store.DataDirectory, "startup.log");

    public static void Log(string message)
    {
        try
        {
            Directory.CreateDirectory(Store.DataDirectory);
            File.AppendAllText(LogPath, $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss.fff}] {message}\n", Encoding.UTF8);
        }
        catch
        {
        }
    }

    public static void Error(string context, Exception ex)
    {
        Log("ERROR [" + context + "] " + ex);
        ShowMessage("QuickTodo 出错（" + context + "）\n\n" + ex.Message + "\n\n日志：" + LogPath);
    }

    public static void ShowMessage(string text)
    {
        if (OperatingSystem.IsWindows())
        {
            try { MessageBoxW(IntPtr.Zero, text, "QuickTodo", 0x10); return; } catch { }
        }
        try { Console.Error.WriteLine(text); } catch { }
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int MessageBoxW(IntPtr hWnd, string text, string caption, uint type);
}
