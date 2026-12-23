using System.Net.Http.Headers;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;

namespace QuickTodo.Windows;

/// <summary>
/// 服务端地址清洗：去尾部斜杠、去掉误粘贴的 /api/sync 后缀（与 mac 版 SyncManager 同规则）。
/// </summary>
internal static class SyncServer
{
    public static string NormalizeRemote(string? raw)
    {
        var s = (raw ?? string.Empty).Trim();
        while (s.EndsWith('/')) s = s[..^1];
        if (s.EndsWith("/api/sync", StringComparison.OrdinalIgnoreCase)) s = s[..^"/api/sync".Length];
        while (s.EndsWith('/')) s = s[..^1];
        return s;
    }
}

/// <summary>
/// 只绑定 127.0.0.1 的极简 HTTP 服务：
/// - GET / 或 /app → 返回内嵌的网页工作台（apps/web/app.html）
/// - /api/* 与 /share/* → 反向代理到用户配置的同步服务端
/// 这样 app.html 里的相对路径 fetch 全部可用，且服务端地址可以在设置里随时更换。
/// 直接用 TcpListener 实现，避免 HttpListener/http.sys 的权限与端口预留问题；
/// 代码不依赖 WinForms，macOS 上也可编译自测。
/// </summary>
internal sealed class MiniHttpServer : IDisposable
{
    private const int MaxHeaderBytes = 64 * 1024;
    private const int MaxBodyBytes = 20 * 1024 * 1024;

    private static readonly HttpClient Http = CreateHttp();

    private readonly TcpListener _listener;
    private readonly CancellationTokenSource _cts = new();
    private readonly Func<string> _remoteBase;
    private readonly byte[] _appHtml;

    public int Port { get; }
    public string LocalOrigin => "http://127.0.0.1:" + Port;

    private MiniHttpServer(TcpListener listener, int port, Func<string> remoteBase, byte[] appHtml)
    {
        _listener = listener;
        Port = port;
        _remoteBase = remoteBase;
        _appHtml = appHtml;
        _ = Task.Run(AcceptLoopAsync);
    }

    public static MiniHttpServer Start(Func<string> remoteBase, byte[] appHtml, int preferredPort = 18798)
    {
        SocketException? last = null;
        for (int port = preferredPort; port < preferredPort + 10; port++)
        {
            try
            {
                var listener = new TcpListener(System.Net.IPAddress.Loopback, port);
                listener.Start();
                return new MiniHttpServer(listener, port, remoteBase, appHtml);
            }
            catch (SocketException ex)
            {
                last = ex;
            }
        }
        throw new InvalidOperationException(
            "找不到可用的本地端口（已尝试 " + preferredPort + "–" + (preferredPort + 9) + "）：" + last?.Message);
    }

    private static HttpClient CreateHttp()
    {
        var client = new HttpClient(new SocketsHttpHandler
        {
            ConnectTimeout = TimeSpan.FromSeconds(10),
            PooledConnectionIdleTimeout = TimeSpan.FromMinutes(2),
        })
        {
            Timeout = TimeSpan.FromSeconds(30),
        };
        client.DefaultRequestHeaders.UserAgent.ParseAdd("QuickTodo-Windows/1.3.4");
        return client;
    }

    private async Task AcceptLoopAsync()
    {
        while (!_cts.IsCancellationRequested)
        {
            TcpClient client;
            try
            {
                client = await _listener.AcceptTcpClientAsync(_cts.Token);
            }
            catch
            {
                return;
            }
            _ = Task.Run(() => HandleClientAsync(client));
        }
    }

    private async Task HandleClientAsync(TcpClient client)
    {
        using (client)
        {
            client.NoDelay = true;
            try
            {
                using var stream = client.GetStream();
                await HandleRequestAsync(stream);
            }
            catch
            {
            }
        }
    }

    private async Task HandleRequestAsync(NetworkStream stream)
    {
        // 1. 读取请求头（到 \r\n\r\n 为止，上限 64KB）。
        // 注意：小请求的请求体会和请求头在同一个包里到达，
        // 这里把头部结束标记之后已读到的字节留着当请求体开头，避免二次 ReadAsync 阻塞。
        var ms = new MemoryStream();
        var buf = new byte[4096];
        int headerEndAt = -1;
        int scanned = 0;
        while (headerEndAt < 0)
        {
            int read = await stream.ReadAsync(buf, _cts.Token);
            if (read <= 0) return;
            ms.Write(buf, 0, read);
            if (ms.Length > MaxHeaderBytes) return;
            var arr = ms.GetBuffer();
            int start = Math.Max(0, scanned - 3);
            for (int i = start; i <= ms.Length - 4; i++)
            {
                if (arr[i] == 13 && arr[i + 1] == 10 && arr[i + 2] == 13 && arr[i + 3] == 10)
                {
                    headerEndAt = i;
                    break;
                }
            }
            scanned = (int)ms.Length;
        }

        var headerText = Encoding.ASCII.GetString(ms.GetBuffer(), 0, headerEndAt);
        var lines = headerText.Split("\r\n");
        if (lines.Length == 0) return;
        var requestLine = lines[0].Split(' ');
        if (requestLine.Length < 2) return;
        var method = requestLine[0].ToUpperInvariant();
        var target = requestLine[1];

        // 2. Content-Length 请求体
        long contentLength = 0;
        string? contentType = null;
        bool expectContinue = false;
        foreach (var line in lines.Skip(1))
        {
            var idx = line.IndexOf(':');
            if (idx <= 0) continue;
            var name = line[..idx].Trim().ToLowerInvariant();
            var value = line[(idx + 1)..].Trim();
            if (name == "content-length") long.TryParse(value, out contentLength);
            else if (name == "content-type") contentType = value;
            else if (name == "expect" && value.Contains("100-continue", StringComparison.OrdinalIgnoreCase)) expectContinue = true;
        }
        byte[]? body = null;
        if (contentLength > 0)
        {
            if (contentLength > MaxBodyBytes) return;
            if (expectContinue)
            {
                stream.Write(Encoding.ASCII.GetBytes("HTTP/1.1 100 Continue\r\n\r\n"));
                stream.Flush();
            }
            body = new byte[contentLength];
            // 先复用读请求头时已经带进来的字节（常见于 curl / WebView2 的同包小请求体）
            int got = 0;
            int extra = (int)(ms.Length - headerEndAt - 4);
            if (extra > 0)
            {
                int take = (int)Math.Min(extra, contentLength);
                Array.Copy(ms.GetBuffer(), headerEndAt + 4, body, 0, take);
                got = take;
            }
            while (got < contentLength)
            {
                int read = await stream.ReadAsync(body.AsMemory(got), _cts.Token);
                if (read <= 0) break;
                got += read;
            }
            if (got < contentLength) return;
        }

        // 3. 路由
        var path = target;
        var query = string.Empty;
        var qIdx = path.IndexOf('?');
        if (qIdx >= 0)
        {
            query = path[(qIdx + 1)..];
            path = path[..qIdx];
        }
        if (path.StartsWith("http://", StringComparison.OrdinalIgnoreCase) ||
            path.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
        {
            WriteJson(stream, 400, "{\"error\":\"bad request\"}");
            return;
        }

        if (method == "GET" && (path == "/" || path == "/app" || path == "/app/" || path == "/app.html"))
        {
            WriteResponse(stream, 200, "text/html; charset=utf-8", _appHtml);
            return;
        }

        if (path.StartsWith("/api/", StringComparison.OrdinalIgnoreCase) ||
            path.StartsWith("/share/", StringComparison.OrdinalIgnoreCase) ||
            path == "/health")
        {
            await ProxyAsync(stream, method, path, query, body, contentType);
            return;
        }

        WriteJson(stream, 404, "{\"error\":\"not found\"}");
    }

    private async Task ProxyAsync(NetworkStream stream, string method, string path, string query,
        byte[]? body, string? contentType)
    {
        var remote = SyncServer.NormalizeRemote(_remoteBase());
        if (remote.Length == 0)
        {
            WriteJson(stream, 502, "{\"error\":\"未配置同步服务端地址\"}");
            return;
        }
        var url = remote + path + (query.Length > 0 ? "?" + query : string.Empty);
        try
        {
            using var request = new HttpRequestMessage(new HttpMethod(method), url);
            if (body is not null && body.Length > 0)
            {
                request.Content = new ByteArrayContent(body);
                request.Content.Headers.ContentType = string.IsNullOrWhiteSpace(contentType)
                    ? MediaTypeHeaderValue.Parse("application/json")
                    : MediaTypeHeaderValue.Parse(contentType);
            }
            using var response = await Http.SendAsync(request, _cts.Token);
            var bytes = await response.Content.ReadAsByteArrayAsync(_cts.Token);
            var respType = response.Content.Headers.ContentType?.ToString() ?? "application/octet-stream";
            WriteResponse(stream, (int)response.StatusCode, respType, bytes);
        }
        catch (Exception ex)
        {
            WriteJson(stream, 502,
                JsonSerializer.Serialize(new { error = "无法连接同步服务端：" + ex.Message }));
        }
    }

    private static void WriteJson(NetworkStream stream, int status, string json)
    {
        WriteResponse(stream, status, "application/json; charset=utf-8", Encoding.UTF8.GetBytes(json));
    }

    private static void WriteResponse(NetworkStream stream, int status, string contentType, byte[] body)
    {
        var reason = status switch
        {
            200 => "OK",
            400 => "Bad Request",
            404 => "Not Found",
            502 => "Bad Gateway",
            _ => "Status",
        };
        var header = new StringBuilder();
        header.Append("HTTP/1.1 ").Append(status).Append(' ').Append(reason).Append("\r\n");
        header.Append("Content-Type: ").Append(contentType).Append("\r\n");
        header.Append("Content-Length: ").Append(body.Length).Append("\r\n");
        header.Append("Cache-Control: no-store\r\n");
        header.Append("Connection: close\r\n\r\n");
        stream.Write(Encoding.ASCII.GetBytes(header.ToString()));
        stream.Write(body);
        stream.Flush();
    }

    public void Dispose()
    {
        try { _cts.Cancel(); } catch { }
        try { _listener.Stop(); } catch { }
    }
}
