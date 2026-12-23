using System.Text.Json;

namespace QuickTodo.Windows;

public sealed class UpdateInfo
{
    public string Version { get; set; } = "";
    public string Url { get; set; } = "";
    public string? Sha256 { get; set; }
    public string? Notes { get; set; }
}

/// <summary>检查更新（mac 版 UpdateManager 的移植）。Windows 的安装包暂通过官网手动下载，这里只做版本提示。</summary>
public static class UpdateService
{
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(15) };

    public static string CurrentVersion =>
        System.Reflection.Assembly.GetExecutingAssembly().GetName().Version?.ToString(3) ?? "1.4.0";

    public static string Build => "1";

    public static string NormalizedBase(string raw)
    {
        var b = (raw ?? string.Empty).Trim().TrimEnd('/');
        if (b.EndsWith("/api/sync", StringComparison.Ordinal)) b = b[..^"/api/sync".Length];
        return b;
    }

    public static bool IsNewer(string candidate, string current)
    {
        var a = Parts(candidate);
        var b = Parts(current);
        for (int i = 0; i < Math.Max(a.Length, b.Length); i++)
        {
            var x = i < a.Length ? a[i] : 0;
            var y = i < b.Length ? b[i] : 0;
            if (x != y) return x > y;
        }
        return false;
    }

    private static int[] Parts(string value)
    {
        return (value ?? string.Empty).Trim().TrimStart('v', 'V').Split('.')
            .Take(3).Select(s => int.TryParse(s, out var n) ? n : 0).ToArray();
    }

    public static async Task<UpdateInfo> CheckAsync(string baseURL)
    {
        var b = NormalizedBase(baseURL);
        if (b.Length == 0) throw new Exception("尚未配置同步服务端地址");
        try
        {
            using var req = new HttpRequestMessage(HttpMethod.Get, b + "/api/update");
            req.Headers.TryAddWithoutValidation("Cache-Control", "no-cache");
            using var resp = await Http.SendAsync(req);
            var body = await resp.Content.ReadAsStringAsync();
            if (!resp.IsSuccessStatusCode)
            {
                string? detail = null;
                try { using var doc = JsonDocument.Parse(body); if (doc.RootElement.TryGetProperty("error", out var e)) detail = e.GetString(); } catch { }
                throw new Exception(detail ?? ("更新服务返回 " + (int)resp.StatusCode));
            }
            var info = JsonSerializer.Deserialize<UpdateInfo>(body, JsonOpts.Camel);
            if (info is null || string.IsNullOrEmpty(info.Version)) throw new Exception("更新信息无法识别");
            return info;
        }
        catch (Exception ex) when (ex is not JsonException)
        {
            throw new Exception(ex.Message.StartsWith("尚未配置") || ex.Message.StartsWith("更新服务") || ex.Message.StartsWith("更新信息")
                ? ex.Message : "无法连接更新服务：" + ex.Message);
        }
    }
}
