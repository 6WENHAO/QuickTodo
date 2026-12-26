using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace QuickTodo.Windows;

public sealed class UpdateInfo
{
    public string Version { get; set; } = "";
    public string Url { get; set; } = "";
    public string? Sha256 { get; set; }
    public string? Notes { get; set; }
    public string? WindowsVersion { get; set; }
    public string? Windows { get; set; }
    public string? WindowsSha256 { get; set; }
    public string? WindowsUpdate { get; set; }
    public string? WindowsUpdateSha256 { get; set; }
    public long? WindowsUpdateSize { get; set; }

    public string LatestWindowsVersion => string.IsNullOrWhiteSpace(WindowsVersion) ? Version : WindowsVersion!;
}

/// <summary>
/// 检查更新 + Windows 分层更新。
/// 全量包（windows）含 .NET 运行时；更新包（windowsUpdate）只含 app 层文件（不含运行时），
/// 下载后走 PowerShell 脚本：等进程退出 → 覆盖安装目录的 app 文件 → 重启。
/// </summary>
public static class UpdateService
{
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(20) };
    private static readonly HttpClient DownloadHttp = new() { Timeout = TimeSpan.FromMinutes(10) };

    public static string CurrentVersion =>
        System.Reflection.Assembly.GetExecutingAssembly().GetName().Version?.ToString(3) ?? "1.6.1";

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

    private static string ResolveUrl(string serverUrl, string path)
    {
        if (Uri.TryCreate(path, UriKind.Absolute, out var absolute)) return absolute.ToString();
        var b = NormalizedBase(serverUrl);
        if (b.Length == 0) return path;
        return b.TrimEnd('/') + "/" + path.TrimStart('/');
    }

    /// <summary>
    /// 下载并应用 Windows 更新包（只含 app 层，不含 .NET 运行时）。
    /// 成功返回 null（已启动更新脚本，调用方应立刻退出进程）；失败返回中文错误。
    /// </summary>
    public static async Task<string?> DownloadAndApplyAsync(UpdateInfo info, string serverUrl)
    {
        try
        {
            if (string.IsNullOrWhiteSpace(info.WindowsUpdate)) return "这个版本没有提供 Windows 更新包";
            var url = ResolveUrl(serverUrl, info.WindowsUpdate);
            if (!Uri.TryCreate(url, UriKind.Absolute, out var uri)) return "更新包地址无效";

            var work = Path.Combine(Path.GetTempPath(), "QuickTodoUpdate-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(work);
            var zip = Path.Combine(work, "update.zip");

            using (var resp = await DownloadHttp.GetAsync(uri, HttpCompletionOption.ResponseHeadersRead))
            {
                if (!resp.IsSuccessStatusCode) return "下载更新失败：服务器返回 " + (int)resp.StatusCode;
                await using var src = await resp.Content.ReadAsStreamAsync();
                await using var dst = File.Create(zip);
                await src.CopyToAsync(dst);
            }

            if (!string.IsNullOrWhiteSpace(info.WindowsUpdateSha256))
            {
                await using var fs = File.OpenRead(zip);
                var hash = Convert.ToHexString(await SHA256.HashDataAsync(fs)).ToLowerInvariant();
                if (!hash.Equals(info.WindowsUpdateSha256.Trim(), StringComparison.OrdinalIgnoreCase))
                    return "更新包校验失败（SHA-256 不一致）";
            }

            var extract = Path.Combine(work, "files");
            ZipFile.ExtractToDirectory(zip, extract);

            var installDir = AppContext.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
            if (!File.Exists(Path.Combine(installDir, "QuickTodo.dll")))
                return "当前是单文件安装，无法使用分层更新。请到官网下载完整包解压后使用。";

            var ps1 = Path.Combine(work, "apply-update.ps1");
            File.WriteAllText(ps1, ApplyScript, new UTF8Encoding(true));

            var exe = Path.Combine(installDir, "QuickTodo.exe");
            var psi = new System.Diagnostics.ProcessStartInfo
            {
                FileName = "powershell.exe",
                UseShellExecute = false,
                CreateNoWindow = true,
                WindowStyle = System.Diagnostics.ProcessWindowStyle.Hidden,
            };
            psi.ArgumentList.Add("-NoProfile");
            psi.ArgumentList.Add("-ExecutionPolicy");
            psi.ArgumentList.Add("Bypass");
            psi.ArgumentList.Add("-WindowStyle");
            psi.ArgumentList.Add("Hidden");
            psi.ArgumentList.Add("-File");
            psi.ArgumentList.Add(ps1);
            psi.ArgumentList.Add("-ProcId");
            psi.ArgumentList.Add(Environment.ProcessId.ToString());
            psi.ArgumentList.Add("-Src");
            psi.ArgumentList.Add(extract);
            psi.ArgumentList.Add("-Dst");
            psi.ArgumentList.Add(installDir);
            psi.ArgumentList.Add("-Exe");
            psi.ArgumentList.Add(exe);
            System.Diagnostics.Process.Start(psi);
            Diag.Log("update script started for v" + info.LatestWindowsVersion);
            return null;
        }
        catch (Exception ex)
        {
            Diag.Log("update failed: " + ex);
            return ex.Message;
        }
    }

    private const string ApplyScript = """
param([int]$ProcId, [string]$Src, [string]$Dst, [string]$Exe)
$ErrorActionPreference = 'Stop'
try {
  for ($i = 0; $i -lt 900; $i++) {
    if (-not (Get-Process -Id $ProcId -ErrorAction SilentlyContinue)) { break }
    Start-Sleep -Milliseconds 200
  }
  Start-Sleep -Milliseconds 300
  Copy-Item -Path (Join-Path $Src '*') -Destination $Dst -Recurse -Force
  Start-Process -FilePath $Exe -WorkingDirectory $Dst
} catch {
  try { $_.Exception.ToString() | Out-File -FilePath (Join-Path $Dst 'update-error.log') -Append -Encoding utf8 } catch {}
  try { Start-Process -FilePath $Exe -WorkingDirectory $Dst } catch {}
}
try { Remove-Item -Recurse -Force (Split-Path $Src -Parent) -ErrorAction SilentlyContinue } catch {}
""";
}
