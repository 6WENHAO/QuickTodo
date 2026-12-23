namespace QuickTodo.Windows;

/// <summary>
/// 应用上下文：把托盘、弹窗、设置、更新检查、单实例命令与深链串起来。
/// </summary>
internal sealed class QuickTodoApp : ApplicationContext
{
    private readonly Settings _settings;
    private readonly MiniHttpServer _server;
    private readonly PopupForm _popup;
    private readonly TrayIconManager _tray;
    private readonly System.Threading.Timer _updateTimer;
    private bool _exiting;

    public bool IsPopupVisible => _popup.Visible;

    public QuickTodoApp(Settings settings, MiniHttpServer server)
    {
        _settings = settings;
        _server = server;
        _popup = new PopupForm(settings, server);
        _tray = new TrayIconManager(this);
        _popup.UserChanged += user => _tray.SetUser(user);
        _popup.ShowNearTray();
        // 对齐 mac 版：启动后检查一次更新，之后每 6 小时一次（静默，仅气泡提示）
        _updateTimer = new System.Threading.Timer(
            async _ => { if (!_exiting) await AutoCheckUpdateAsync(); },
            null, TimeSpan.FromSeconds(30), TimeSpan.FromHours(6));
    }

    public void ShowPopup() => _popup.ShowNearTray();

    public void TogglePopup()
    {
        if (_popup.Visible) _popup.HideAndSave();
        else _popup.ShowNearTray();
    }

    public void OpenSettings()
    {
        using var form = new SettingsForm(_settings, OnServerUrlChanged);
        _popup.WithDeactivateIgnored(() => form.ShowDialog(_popup));
    }

    private void OnServerUrlChanged() => _popup.ReloadWithNewServer();

    public async void CheckForUpdatesManually()
    {
        var message = await UpdateChecker.BuildMessageAsync(_settings.ServerUrl);
        MessageBox.Show(_popup, message, "检查更新", MessageBoxButtons.OK, MessageBoxIcon.Information);
    }

    private async Task AutoCheckUpdateAsync()
    {
        var newer = await UpdateChecker.HasNewerVersionAsync(_settings.ServerUrl);
        if (newer && !_exiting) _tray.ShowUpdateBalloon();
    }

    /// <summary>处理命令行里的 quicktodo://import?link=… 深链（分享页「导入到 QuickTodo」）。</summary>
    public void HandleDeepLinkArg(string arg)
    {
        var link = DeepLink.ParseImportLink(arg);
        if (link is null)
        {
            MessageBox.Show("无法识别的链接格式：" + arg, "QuickTodo",
                MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return;
        }
        _popup.ShowNearTray();
        _popup.QueueImport(link);
    }

    /// <summary>第二个实例经命名管道转发来的命令（在 UI 线程外调用，需切回 UI 线程）。</summary>
    public void OnIpcCommand(string command)
    {
        if (_popup.IsDisposed) return;
        try
        {
            _popup.BeginInvoke(() =>
            {
                _popup.ShowNearTray();
                if (command.StartsWith("import|", StringComparison.Ordinal))
                {
                    _popup.QueueImport(command["import|".Length..]);
                }
            });
        }
        catch
        {
            // 窗口正在关闭，忽略
        }
    }

    public void ExitApp()
    {
        if (_exiting) return;
        _exiting = true;
        _updateTimer.Dispose();
        _popup.Shutdown();
        _tray.Dispose();
        ExitThread();
    }
}
