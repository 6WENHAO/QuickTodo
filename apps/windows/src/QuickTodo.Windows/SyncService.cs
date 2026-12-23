using System.Net.Http;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using Avalonia.Threading;

namespace QuickTodo.Windows;

/// <summary>同步服务（mac 版 SyncManager 的移植）：/api/sync 合并、/api/settings 标签规则、/api/share 分享与导入。</summary>
public sealed class SyncService
{
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(15) };

    private readonly Store _store;
    private string _syncUrl = "";
    private string _username = "";
    private bool _auto = true;
    private int _interval = 60;
    private bool _applyingRemote;
    private CancellationTokenSource? _debounce;
    private System.Threading.Timer? _periodic;

    public SyncService(Store store) { _store = store; }

    public string Status { get; private set; } = "未配置同步服务端";
    public bool IsSyncing { get; private set; }
    public int RequestCount { get; private set; }

    public event Action? StatusChanged;
    public event Action? RemoteMerged;
    public event Action<List<TagRule>, double>? RemoteTagRules;
    public event Action<List<InboxItem>>? RemoteInbox;

    public void SetStatus(string value)
    {
        Status = value;
        StatusChanged?.Invoke();
    }

    public void Configure(Prefs p)
    {
        var oldIdentity = _syncUrl + "\n" + _username;
        _syncUrl = p.SyncURL;
        _username = p.SyncUser;
        _auto = p.AutoSync;
        _interval = Math.Max(10, p.SyncInterval);
        _periodic?.Dispose();
        _periodic = null;

        var trimmed = _syncUrl.Trim();
        if (trimmed.Length == 0) { SetStatus("未配置同步服务端"); return; }
        if (_username.Trim().Length == 0) { SetStatus("请设置用户名"); return; }
        if (!_auto) return;
        _periodic = new System.Threading.Timer(_ => Dispatcher.UIThread.Post(SyncNow), null,
            TimeSpan.FromSeconds(_interval), TimeSpan.FromSeconds(_interval));
        if (trimmed + "\n" + _username != oldIdentity) RequestSync();
    }

    /// <summary>任意界面操作都调用这里；短时间多次操作合并成一次同步。</summary>
    public async void RequestSync(double delay = 0.35)
    {
        if (_applyingRemote || IsSyncing) return;
        RequestCount++;
        _debounce?.Cancel();
        var cts = new CancellationTokenSource();
        _debounce = cts;
        try { await Task.Delay((int)(delay * 1000), cts.Token); }
        catch (TaskCanceledException) { return; }
        if (_debounce != cts) return;
        _debounce = null;
        SyncNow();
    }

    public async void SyncNow()
    {
        _debounce?.Cancel();
        _debounce = null;
        var baseUrl = _syncUrl.Trim();
        var user = _username.Trim();
        if (baseUrl.Length == 0) { SetStatus("未配置同步服务端"); return; }
        if (user.Length == 0) { SetStatus("请设置用户名"); return; }
        if (IsSyncing) return;

        var path = baseUrl.TrimEnd('/');
        if (!path.EndsWith("/api/sync", StringComparison.Ordinal)) path += "/api/sync";
        if (!Uri.TryCreate(path, UriKind.Absolute, out var uri)) { SetStatus("服务端地址无效"); return; }

        IsSyncing = true;
        SetStatus("正在同步…");
        try
        {
            var payload = new SyncPayload { User = user, Tasks = _store.Items.ToList() };
            var json = JsonSerializer.Serialize(payload, JsonOpts.Camel);
            using var content = new StringContent(json, Encoding.UTF8, "application/json");
            using var resp = await Http.PostAsync(uri, content);
            var body = await resp.Content.ReadAsStringAsync();
            if (!resp.IsSuccessStatusCode)
            {
                SetStatus("同步失败：服务器返回 " + (int)resp.StatusCode);
                return;
            }
            SyncAnswer? answer = null;
            try { answer = JsonSerializer.Deserialize<SyncAnswer>(body, JsonOpts.Camel); } catch { }
            if (answer?.Tasks is null) { SetStatus("同步失败：服务器返回内容无法识别"); return; }

            _applyingRemote = true;
            bool changed;
            try { changed = _store.MergeRemote(answer.Tasks); }
            finally { _applyingRemote = false; }

            SetStatus($"已同步 {DateTime.Now:HH:mm} · {user} · {_store.Items.Count} 条");
            if (changed) RemoteMerged?.Invoke();
            PullTagRules();
            PullInbox();
        }
        catch (Exception ex)
        {
            SetStatus("同步失败：" + ex.Message);
        }
        finally
        {
            IsSyncing = false;
        }
    }

    private async void PullInbox()
    {
        try { RemoteInbox?.Invoke(await LoadInboxAsync()); } catch { }
    }

    private string? SettingsBaseUrl()
    {
        var b = _syncUrl.Trim().TrimEnd('/');
        if (b.EndsWith("/api/sync", StringComparison.Ordinal)) b = b[..^"/api/sync".Length];
        if (b.EndsWith("/api/settings", StringComparison.Ordinal)) b = b[..^"/api/settings".Length];
        return b.Length == 0 ? null : b;
    }

    private async void PullTagRules()
    {
        var user = _username.Trim();
        if (user.Length == 0) return;
        var b = SettingsBaseUrl();
        if (b is null) return;
        try
        {
            var url = b + "/api/settings?user=" + Uri.EscapeDataString(user);
            using var resp = await Http.GetAsync(url);
            if (!resp.IsSuccessStatusCode) return;
            var body = await resp.Content.ReadAsStringAsync();
            var answer = JsonSerializer.Deserialize<TagSettingsAnswer>(body, JsonOpts.Camel);
            if (answer is null) return;
            RemoteTagRules?.Invoke(answer.TagRules ?? new List<TagRule>(), answer.UpdatedAt);
        }
        catch
        {
        }
    }

    /// <summary>把本地规则推送给服务端。服务端按 updatedAt 决定是否采用，并返回当前权威规则。</summary>
    public async void PushTagRules(List<TagRule> rules, double updatedAt)
    {
        var user = _username.Trim();
        if (user.Length == 0) return;
        var b = SettingsBaseUrl();
        if (b is null) return;
        try
        {
            var payload = JsonSerializer.Serialize(new TagSettingsPayload
            {
                User = user, TagRules = rules, UpdatedAt = updatedAt,
            }, JsonOpts.Camel);
            using var content = new StringContent(payload, Encoding.UTF8, "application/json");
            using var resp = await Http.PostAsync(b + "/api/settings", content);
            if (!resp.IsSuccessStatusCode) return;
            var body = await resp.Content.ReadAsStringAsync();
            var answer = JsonSerializer.Deserialize<TagSettingsAnswer>(body, JsonOpts.Camel);
            if (answer is not null) RemoteTagRules?.Invoke(answer.TagRules ?? new List<TagRule>(), answer.UpdatedAt);
        }
        catch
        {
        }
    }

    /// <summary>读取当前用户的分享收件箱。</summary>
    public async Task<List<InboxItem>> LoadInboxAsync()
    {
        var b = SettingsBaseUrl();
        var user = _username.Trim();
        if (b is null || user.Length == 0) throw new ShareError("请先配置同步服务端和用户名");
        try
        {
            using var resp = await Http.GetAsync(b + "/api/inbox?user=" + Uri.EscapeDataString(user));
            var body = await resp.Content.ReadAsStringAsync();
            if (!resp.IsSuccessStatusCode) throw new ShareError(TryErrorMessage(body) ?? ("服务端返回 " + (int)resp.StatusCode));
            var answer = JsonSerializer.Deserialize<InboxAnswer>(body, JsonOpts.Camel);
            return answer?.Inbox ?? new List<InboxItem>();
        }
        catch (ShareError) { throw; }
        catch (Exception ex) { throw new ShareError("无法连接服务器：" + ex.Message); }
    }

    /// <summary>把只读分享 token 直接投递给其他 QuickTodo 用户名；返回值表示对方收件箱是否已有同一分享。</summary>
    public async Task<bool> DeliverShareAsync(string token, string recipient)
    {
        var from = _username.Trim();
        var to = recipient.Trim();
        var b = SettingsBaseUrl();
        if (b is null || from.Length == 0) throw new ShareError("请先配置同步服务端和用户名");
        if (to.Length == 0) throw new ShareError("请输入对方用户名");
        try
        {
            var payload = JsonSerializer.Serialize(new ShareDeliverPayload { From = from, To = to, Token = token }, JsonOpts.Camel);
            using var content = new StringContent(payload, Encoding.UTF8, "application/json");
            using var resp = await Http.PostAsync(b + "/api/share/deliver", content);
            var body = await resp.Content.ReadAsStringAsync();
            if (!resp.IsSuccessStatusCode) throw new ShareError(TryErrorMessage(body) ?? ("服务端返回 " + (int)resp.StatusCode));
            var answer = JsonSerializer.Deserialize<ShareDeliverAnswer>(body, JsonOpts.Camel);
            return answer?.Already ?? false;
        }
        catch (ShareError) { throw; }
        catch (Exception ex) { throw new ShareError("无法连接服务器：" + ex.Message); }
    }

    /// <summary>从收件箱移除一条分享（导入后或忽略时）。</summary>
    public async Task<List<InboxItem>> DismissInboxAsync(string id)
    {
        var b = SettingsBaseUrl();
        var user = _username.Trim();
        if (b is null || user.Length == 0) throw new ShareError("请先配置同步服务端和用户名");
        try
        {
            var payload = JsonSerializer.Serialize(new InboxDismissPayload { User = user, Id = id }, JsonOpts.Camel);
            using var content = new StringContent(payload, Encoding.UTF8, "application/json");
            using var resp = await Http.PostAsync(b + "/api/inbox/dismiss", content);
            var body = await resp.Content.ReadAsStringAsync();
            if (!resp.IsSuccessStatusCode) throw new ShareError(TryErrorMessage(body) ?? ("服务端返回 " + (int)resp.StatusCode));
            var answer = JsonSerializer.Deserialize<InboxAnswer>(body, JsonOpts.Camel);
            return answer?.Inbox ?? new List<InboxItem>();
        }
        catch (ShareError) { throw; }
        catch (Exception ex) { throw new ShareError("无法连接服务器：" + ex.Message); }
    }

    public Uri? ShareWebUri(string token)
    {
        var b = SettingsBaseUrl();
        if (b is null) return null;
        return Uri.TryCreate(b + "/share/" + Uri.EscapeDataString(token), UriKind.Absolute, out var uri) ? uri : null;
    }

    // ---------- 分享 ----------

    public sealed class ShareError : Exception
    {
        public ShareError(string message) : base(message) { }
    }

    public sealed class ShareImportResult
    {
        public List<TodoItem> Items { get; init; } = new();
        public string? Tag { get; init; }
    }

    private static string ShareDate(double? apple, bool withTime) =>
        QtTime.ToDateTime(apple).ToString(withTime ? "yyyy-MM-dd HH:mm" : "yyyy-MM-dd");

    private static ShareSnapshot SnapshotOf(TodoItem item) => new()
    {
        Title = item.Title,
        Done = item.Done,
        Importance = item.ImportanceLabel,
        Deadline = item.Deadline is null ? null : ShareDate(item.Deadline, false),
        DeadlineOverdue = !item.Done && QtTime.IsOverdue(item.Deadline),
        CompletedAt = item.Done && item.CompletedAt is not null ? ShareDate(item.CompletedAt, true) : null,
        Tags = item.Tags.ToList(),
        Progress = item.Progress.Select(s => new ShareStep { Title = s.Title, Done = s.Done }).ToList(),
    };

    /// <summary>生成只读分享链接：只发送任务快照，不包含同步用户名；链接 7 天后失效。</summary>
    public async Task<string> CreateShareLinkAsync(TodoItem item)
    {
        var baseUrl = _syncUrl.Trim().TrimEnd('/');
        if (baseUrl.EndsWith("/api/sync", StringComparison.Ordinal)) baseUrl = baseUrl[..^"/api/sync".Length];
        if (baseUrl.Length == 0) throw new ShareError("请先在设置里填写同步服务端地址");
        if (!Uri.TryCreate(baseUrl + "/api/share", UriKind.Absolute, out var url)) throw new ShareError("服务端地址无效");
        try
        {
            var payload = JsonSerializer.Serialize(new SharePayload
            {
                Task = SnapshotOf(item), ExpiresInDays = 7,
            }, JsonOpts.Camel);
            using var content = new StringContent(payload, Encoding.UTF8, "application/json");
            using var resp = await Http.PostAsync(url, content);
            var body = await resp.Content.ReadAsStringAsync();
            if (!resp.IsSuccessStatusCode)
            {
                var detail = TryErrorMessage(body);
                throw new ShareError(detail ?? ("服务端返回 " + (int)resp.StatusCode));
            }
            var answer = JsonSerializer.Deserialize<ShareAnswer>(body, JsonOpts.Camel);
            if (answer is null) throw new ShareError("服务器返回内容无法识别");
            var path = answer.Path ?? ("/share/" + answer.Token);
            return baseUrl + path;
        }
        catch (ShareError) { throw; }
        catch (Exception ex) { throw new ShareError("无法连接服务器：" + ex.Message); }
    }

    private static string? TryErrorMessage(string body)
    {
        try
        {
            using var doc = JsonDocument.Parse(body);
            if (doc.RootElement.TryGetProperty("error", out var e)) return e.GetString();
        }
        catch { }
        return null;
    }

    /// <summary>从只读分享链接读取快照，重建为待办（旧格式 1 条；标签分享可多条）。不覆盖已有任务。</summary>
    public async Task<ShareImportResult> ImportShareLinkAsync(string link)
    {
        if (!Uri.TryCreate(link, UriKind.Absolute, out var uri)) throw new ShareError("分享链接无效");
        var path = uri.AbsolutePath;
        var idx = path.LastIndexOf("/share/", StringComparison.Ordinal);
        if (idx < 0) throw new ShareError("分享链接无效");
        var token = path[(idx + "/share/".Length)..];
        if (token.Length == 0 || token.Contains('/')) throw new ShareError("分享链接无效");
        var apiPath = path[..idx] + "/api/share/" + token;
        Uri apiUri;
        try
        {
            var b = new UriBuilder(uri) { Path = apiPath, Query = string.Empty, Fragment = string.Empty };
            apiUri = b.Uri;
        }
        catch
        {
            throw new ShareError("分享链接无效");
        }
        try
        {
            using var resp = await Http.GetAsync(apiUri);
            var body = await resp.Content.ReadAsStringAsync();
            if (!resp.IsSuccessStatusCode)
                throw new ShareError(TryErrorMessage(body) ?? ("分享链接已失效（" + (int)resp.StatusCode + "）"));
            var answer = JsonSerializer.Deserialize<ShareImportAnswer>(body, JsonOpts.Camel);
            var snaps = new List<ShareSnapshot>();
            string? tag = null;
            if (answer?.Kind == "tag")
            {
                tag = answer.Tag;
                if (answer.Tasks is not null) snaps.AddRange(answer.Tasks);
            }
            else if (answer?.Task is not null)
            {
                snaps.Add(answer.Task);
            }
            if (answer is null || snaps.Count == 0) throw new ShareError("分享内容无法识别");
            return new ShareImportResult { Items = snaps.Select(TodoItemFromSnapshot).ToList(), Tag = tag };
        }
        catch (ShareError) { throw; }
        catch (Exception ex) { throw new ShareError("无法连接服务器：" + ex.Message); }
    }

    private static TodoItem TodoItemFromSnapshot(ShareSnapshot snap)
    {
        var imp = snap.Importance == "高" ? 0 : snap.Importance == "低" ? 2 : 1;
        double? deadline = null;
        if (!string.IsNullOrWhiteSpace(snap.Deadline) &&
            DateTime.TryParseExact(snap.Deadline, "yyyy-MM-dd", null, System.Globalization.DateTimeStyles.None, out var dl))
            deadline = QtTime.FromDateTime(dl.Date);
        double? completed = null;
        if (snap.Done && !string.IsNullOrWhiteSpace(snap.CompletedAt) &&
            DateTime.TryParseExact(snap.CompletedAt, "yyyy-MM-dd HH:mm", null, System.Globalization.DateTimeStyles.None, out var cp))
            completed = QtTime.FromDateTime(cp);
        return new TodoItem
        {
            Title = snap.Title,
            Deadline = deadline,
            Importance = imp,
            Done = snap.Done,
            CompletedAt = completed,
            Tags = snap.Tags?.ToList() ?? new List<string>(),
            Progress = (snap.Progress ?? new List<ShareStep>())
                .Select(s => new ProgressStep { Title = s.Title, Done = s.Done }).ToList(),
        };
    }

    /// <summary>生成整个标签的只读分享链接：发送该标签下的任务快照，不含同步用户名；7 天后失效。</summary>
    public async Task<string> CreateTagShareLinkAsync(string tag, IReadOnlyList<TodoItem> items)
    {
        var baseUrl = _syncUrl.Trim().TrimEnd('/');
        if (baseUrl.EndsWith("/api/sync", StringComparison.Ordinal)) baseUrl = baseUrl[..^"/api/sync".Length];
        if (baseUrl.Length == 0) throw new ShareError("请先在设置里填写同步服务端地址");
        if (items.Count == 0) throw new ShareError("该标签下没有可分享的未完成待办");
        if (!Uri.TryCreate(baseUrl + "/api/share", UriKind.Absolute, out var url)) throw new ShareError("服务端地址无效");
        try
        {
            var payload = JsonSerializer.Serialize(new TagSharePayload
            {
                Tag = tag, Tasks = items.Select(SnapshotOf).ToList(), ExpiresInDays = 7,
            }, JsonOpts.Camel);
            using var content = new StringContent(payload, Encoding.UTF8, "application/json");
            using var resp = await Http.PostAsync(url, content);
            var body = await resp.Content.ReadAsStringAsync();
            if (!resp.IsSuccessStatusCode)
                throw new ShareError(TryErrorMessage(body) ?? ("服务端返回 " + (int)resp.StatusCode));
            var answer = JsonSerializer.Deserialize<ShareAnswer>(body, JsonOpts.Camel) ?? throw new ShareError("服务器返回内容无法识别");
            return baseUrl + (answer.Path ?? ("/share/" + answer.Token));
        }
        catch (ShareError) { throw; }
        catch (Exception ex) { throw new ShareError("无法连接服务器：" + ex.Message); }
    }

    // ---------- DTO ----------

    private sealed class SyncPayload
    {
        public string User { get; set; } = "";
        public List<TodoItem> Tasks { get; set; } = new();
    }

    private sealed class SyncAnswer
    {
        public List<TodoItem>? Tasks { get; set; }
        public int? Revision { get; set; }
    }

    private sealed class TagSettingsPayload
    {
        public string User { get; set; } = "";
        public List<TagRule> TagRules { get; set; } = new();
        public double UpdatedAt { get; set; }
    }

    private sealed class TagSettingsAnswer
    {
        public List<TagRule>? TagRules { get; set; }
        public double UpdatedAt { get; set; }
    }

    private sealed class ShareStep
    {
        public string Title { get; set; } = "";
        public bool Done { get; set; }
    }

    private sealed class ShareSnapshot
    {
        public string Title { get; set; } = "";
        public bool Done { get; set; }
        public string Importance { get; set; } = "";
        public string? Deadline { get; set; }
        public bool DeadlineOverdue { get; set; }
        public string? CompletedAt { get; set; }
        public List<string>? Tags { get; set; }
        public List<ShareStep>? Progress { get; set; }
    }

    private sealed class SharePayload
    {
        public ShareSnapshot Task { get; set; } = new();
        public int ExpiresInDays { get; set; } = 7;
    }

    private sealed class TagSharePayload
    {
        public string Kind { get; set; } = "tag";
        public string Tag { get; set; } = "";
        public List<ShareSnapshot> Tasks { get; set; } = new();
        public int ExpiresInDays { get; set; } = 7;
    }

    private sealed class ShareAnswer
    {
        public string Token { get; set; } = "";
        public string? Path { get; set; }
        public long? ExpiresAt { get; set; }
    }

    private sealed class ShareImportAnswer
    {
        public string? Kind { get; set; }
        public ShareSnapshot? Task { get; set; }
        public string? Tag { get; set; }
        public List<ShareSnapshot>? Tasks { get; set; }
        public long? ExpiresAt { get; set; }
    }

    private sealed class InboxAnswer
    {
        public List<InboxItem>? Inbox { get; set; }
    }

    private sealed class ShareDeliverPayload
    {
        public string From { get; set; } = "";
        public string To { get; set; } = "";
        public string Token { get; set; } = "";
    }

    private sealed class ShareDeliverAnswer
    {
        public string? Id { get; set; }
        public bool? Already { get; set; }
    }

    private sealed class InboxDismissPayload
    {
        public string User { get; set; } = "";
        public string Id { get; set; } = "";
    }
}

public sealed class InboxItem
{
    public string Id { get; set; } = "";
    public string Token { get; set; } = "";
    public string From { get; set; } = "";
    public string Kind { get; set; } = "";
    public string Title { get; set; } = "";
    public string Tag { get; set; } = "";
    public int Count { get; set; }
    public double At { get; set; }
    public long ExpiresAt { get; set; }
}
