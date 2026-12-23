using System.Text.Json;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace QuickTodo.Windows;

/// <summary>
/// 主窗口：承载 WebView2 网页工作台。
/// - 点托盘图标弹出/收起（对齐 mac 版点菜单栏图标的弹窗行为）
/// - 点 × 不退出，收进托盘（退出走托盘右键菜单）
/// - 可选：窗口失去焦点自动收起（对齐 mac「切到别的应用会自动收起」）
/// </summary>
internal sealed class PopupForm : Form
{
    private readonly Settings _settings;
    private readonly MiniHttpServer _server;
    private readonly WebView2 _webview;
    private readonly List<string> _pendingImports = new();
    private System.Windows.Forms.Timer? _boundsTimer;
    private bool _webViewReady;
    private bool _ignoreDeactivate;
    private bool _shuttingDown;
    private readonly DateTime _graceUntil = DateTime.UtcNow.AddSeconds(1.5);

    public PopupForm(Settings settings, MiniHttpServer server)
    {
        _settings = settings;
        _server = server;

        Text = "QuickTodo";
        var icon = AppIcon.Load();
        if (icon is not null) Icon = icon;
        StartPosition = FormStartPosition.Manual;
        BackColor = Color.FromArgb(238, 242, 237);
        MinimumSize = new Size(430, 500);
        if (settings.PopupBounds is { } saved && saved.Width > 0 && saved.Height > 0)
        {
            Size = new Size(saved.Width, saved.Height);
            Location = new Point(saved.X, saved.Y);
        }
        else
        {
            Size = new Size(980, 720);
        }

        _webview = new WebView2 { Dock = DockStyle.Fill };
        Controls.Add(_webview);

        FormClosing += OnFormClosing;
        Deactivate += OnDeactivate;
        Move += (_, _) => SaveBoundsLater();
        Resize += (_, _) => SaveBoundsLater();

        _ = InitializeWebViewAsync();
    }

    /// <summary>页面报告当前用户名（登录/切换/退出时触发），供托盘等展示。</summary>
    public event Action<string>? UserChanged
    {
        add { _userChanged += value; }
        remove { _userChanged -= value; }
    }
    private event Action<string>? _userChanged;

    // ---------- 窗口行为 ----------

    /// <summary>显示窗口：优先用上次的位置，否则贴在任务栏通知区域上方（mac 弹窗的对应位置）。</summary>
    public void ShowNearTray()
    {
        if (!Visible)
        {
            Rectangle target = Rectangle.Empty;
            if (_settings.PopupBounds is { } saved)
            {
                target = Rectangle.FromLTRB(saved.X, saved.Y, saved.X + saved.Width, saved.Y + saved.Height);
                bool onScreen = false;
                foreach (var s in Screen.AllScreens)
                {
                    if (target.IntersectsWith(s.Bounds)) { onScreen = true; break; }
                }
                if (!onScreen) target = Rectangle.Empty;
            }
            if (target.IsEmpty)
            {
                var wa = Screen.FromPoint(Cursor.Position).WorkingArea;
                target = new Rectangle(
                    Math.Max(wa.Left, wa.Right - Width - 16),
                    Math.Max(wa.Top, wa.Bottom - Height - 10),
                    Width, Height);
            }
            Bounds = target;
            Show();
        }
        WindowState = FormWindowState.Normal;
        Activate();
    }

    public void HideAndSave()
    {
        SaveBounds();
        Hide();
    }

    private void OnFormClosing(object? sender, FormClosingEventArgs e)
    {
        if (_shuttingDown) return;
        // 点 × = 收进托盘而不是退出（对齐 mac 常驻菜单栏的行为），退出走托盘菜单
        e.Cancel = true;
        HideAndSave();
    }

    private void OnDeactivate(object? sender, EventArgs e)
    {
        if (_shuttingDown || _ignoreDeactivate || !Visible) return;
        if (!_settings.AutoHideOnBlur) return;
        // 启动初期给一个宽限期，避免刚显示就被别的窗口挤掉
        if (DateTime.UtcNow < _graceUntil) return;
        HideAndSave();
    }

    /// <summary>弹窗期间显示子窗体（设置等）时临时禁止失焦收起。</summary>
    public void WithDeactivateIgnored(Action action)
    {
        _ignoreDeactivate = true;
        try { action(); }
        finally { _ignoreDeactivate = false; }
    }

    public void Shutdown()
    {
        _shuttingDown = true;
        SaveBounds();
    }

    private void SaveBoundsLater()
    {
        if (_boundsTimer is null)
        {
            _boundsTimer = new System.Windows.Forms.Timer { Interval = 600 };
            _boundsTimer.Tick += (_, _) => { _boundsTimer!.Stop(); SaveBounds(); };
        }
        _boundsTimer.Stop();
        _boundsTimer.Start();
    }

    private void SaveBounds()
    {
        if (WindowState != FormWindowState.Normal) return;
        _settings.PopupBounds = new PopupBounds
        {
            X = Bounds.X,
            Y = Bounds.Y,
            Width = Bounds.Width,
            Height = Bounds.Height,
        };
        _settings.Save();
    }

    // ---------- WebView2 ----------

    private async Task InitializeWebViewAsync()
    {
        try
        {
            var userFolder = Path.Combine(Settings.DirectoryPath, "WebView2");
            var env = await CoreWebView2Environment.CreateAsync(browserExecutableFolder: null, userDataFolder: userFolder);
            await _webview.EnsureCoreWebView2Async(env);
            var core = _webview.CoreWebView2;
            core.Settings.AreDevToolsEnabled = false;
            core.Settings.AreDefaultContextMenusEnabled = true;
            AddShareBaseScript();
            core.WebMessageReceived += OnWebMessageReceived;
            core.NavigationCompleted += (_, _) => FlushPendingImports();
            _webview.Source = new Uri(_server.LocalOrigin + "/app");
            _webViewReady = true;
            FlushPendingImports();
        }
        catch (Exception ex)
        {
            _webViewReady = false;
            MessageBox.Show(this,
                "无法启动 WebView2 运行时，工作台暂时无法显示。\n\n" +
                "请安装 Microsoft Edge WebView2 Runtime（Windows 10/11 通常已预装）后重试：\n" +
                "https://developer.microsoft.com/microsoft-edge/webview2/\n\n" + ex.Message,
                "QuickTodo", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
    }

    private void AddShareBaseScript()
    {
        var core = _webview.CoreWebView2;
        if (core is null) return;
        var remote = SyncServer.NormalizeRemote(_settings.ServerUrl);
        if (remote.Length == 0) return;
        // 生成分享链接时使用真实服务端地址而不是本地 127.0.0.1，
        // 发给别人的链接才能正常打开（对齐 mac 版行为）。
        _ = core.AddScriptToExecuteOnDocumentCreatedAsync(
            "window.__qtShareBase = " + JsonSerializer.Serialize(remote) + ";");
    }

    /// <summary>设置里改了服务端地址后：重新注入分享基址并重载页面。</summary>
    public void ReloadWithNewServer()
    {
        AddShareBaseScript();
        try { _webview.CoreWebView2?.Navigate(_server.LocalOrigin + "/app"); }
        catch { }
    }

    private void OnWebMessageReceived(object? sender, CoreWebView2WebMessageReceivedEventArgs e)
    {
        try
        {
            using var doc = JsonDocument.Parse(e.WebMessageAsJson);
            if (doc.RootElement.ValueKind != JsonValueKind.Object) return;
            if (!doc.RootElement.TryGetProperty("source", out var source) || source.GetString() != "quicktodo-web") return;
            if (!doc.RootElement.TryGetProperty("type", out var type) || type.GetString() != "state") return;
            var user = doc.RootElement.TryGetProperty("user", out var u) ? u.GetString() ?? string.Empty : string.Empty;
            _userChanged?.Invoke(user);
        }
        catch
        {
        }
    }

    // ---------- 分享导入（quicktodo:// 深链） ----------

    public void QueueImport(string link)
    {
        if (_webViewReady && _webview.CoreWebView2 is not null) PostImport(link);
        else _pendingImports.Add(link);
    }

    private void FlushPendingImports()
    {
        if (_pendingImports.Count == 0) return;
        var links = _pendingImports.ToList();
        _pendingImports.Clear();
        foreach (var link in links) PostImport(link);
    }

    private void PostImport(string link)
    {
        try
        {
            _webview.CoreWebView2?.PostWebMessageAsJson(JsonSerializer.Serialize(new
            {
                source = "quicktodo-desktop",
                type = "import",
                link,
            }));
        }
        catch
        {
        }
    }
}
