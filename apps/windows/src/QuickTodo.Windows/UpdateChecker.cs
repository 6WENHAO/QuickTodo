using System.Text.Json;

namespace QuickTodo.Windows;

/// <summary>
/// 检查更新：读取同步服务端的 /api/update（与 mac 版同一清单）。
/// Windows 安装包暂通过官网手动下载，这里只做版本提示。
/// </summary>
internal static class UpdateChecker
{
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(10) };

    public static string CurrentVersion =>
        System.Reflection.Assembly.GetExecutingAssembly().GetName().Version?.ToString(3) ?? "1.0.0";

    public static async Task<string> BuildMessageAsync(string serverUrl)
    {
        try
        {
            var remote = SyncServer.NormalizeRemote(serverUrl);
            if (remote.Length == 0) return "尚未配置同步服务端地址";
            using var response = await Http.GetAsync(remote + "/api/update");
            response.EnsureSuccessStatusCode();
            var json = await response.Content.ReadAsStringAsync();
            using var doc = JsonDocument.Parse(json);
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object) return "更新清单格式无法识别";
            var version = root.TryGetProperty("version", out var v) ? v.GetString() : null;
            var notes = root.TryGetProperty("notes", out var n) ? n.GetString() : null;
            if (string.IsNullOrWhiteSpace(version)) return "更新清单里没有版本号";
            if (string.Equals(version, CurrentVersion, StringComparison.OrdinalIgnoreCase))
                return "已是最新版本：QuickTodo " + CurrentVersion;
            var message = "发现新版本：" + version + "\n当前版本：" + CurrentVersion;
            if (!string.IsNullOrWhiteSpace(notes)) message += "\n\n更新说明：" + notes;
            message += "\n\nWindows 安装包请在官网下载：https://quicktodo.askhow.top/";
            return message;
        }
        catch (Exception ex)
        {
            return "检查更新失败：" + ex.Message;
        }
    }

    public static async Task<bool> HasNewerVersionAsync(string serverUrl)
    {
        try
        {
            var remote = SyncServer.NormalizeRemote(serverUrl);
            if (remote.Length == 0) return false;
            using var response = await Http.GetAsync(remote + "/api/update");
            if (!response.IsSuccessStatusCode) return false;
            var json = await response.Content.ReadAsStringAsync();
            using var doc = JsonDocument.Parse(json);
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object) return false;
            if (!root.TryGetProperty("version", out var v)) return false;
            var version = v.GetString();
            return !string.IsNullOrWhiteSpace(version) &&
                !string.Equals(version, CurrentVersion, StringComparison.OrdinalIgnoreCase);
        }
        catch
        {
            return false;
        }
    }
}
