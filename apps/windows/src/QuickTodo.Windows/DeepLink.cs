using Microsoft.Win32;

namespace QuickTodo.Windows;

/// <summary>
/// 注册 quicktodo:// 协议（写 HKCU，无需管理员权限），让分享页上的
/// 「导入到 QuickTodo」按钮能唤起客户端，与 mac 版的 URL scheme 入口一致。
/// </summary>
internal static class DeepLink
{
    public const string Scheme = "quicktodo";

    public static void RegisterProtocol()
    {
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
        catch
        {
            // 注册失败（受限环境等）不影响其它功能
        }
    }

    /// <summary>从 quicktodo://import?link=… 中取出分享链接；格式不符返回 null。</summary>
    public static string? ParseImportLink(string arg)
    {
        if (string.IsNullOrWhiteSpace(arg)) return null;
        if (!arg.StartsWith(Scheme + "://import", StringComparison.OrdinalIgnoreCase)) return null;
        var idx = arg.IndexOf("link=", StringComparison.OrdinalIgnoreCase);
        if (idx < 0) return null;
        var raw = arg[(idx + "link=".Length)..];
        var amp = raw.IndexOf('&');
        if (amp >= 0) raw = raw[..amp];
        try { raw = Uri.UnescapeDataString(raw); } catch { }
        raw = raw.Trim();
        return raw.Length == 0 ? null : raw;
    }
}
