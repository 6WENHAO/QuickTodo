namespace QuickTodo.Windows;

/// <summary>
/// 系统托盘图标：左键点击弹出/收起待办窗口（对齐 mac 版点菜单栏图标的行为），
/// 右键菜单提供 显示/隐藏、设置、检查更新、退出。
/// </summary>
internal sealed class TrayIconManager : IDisposable
{
    private readonly NotifyIcon _icon;
    private readonly ToolStripMenuItem _toggleItem;
    private readonly QuickTodoApp _app;

    public TrayIconManager(QuickTodoApp app)
    {
        _app = app;

        var menu = new ContextMenuStrip();
        _toggleItem = new ToolStripMenuItem("显示待办");
        _toggleItem.Click += (_, _) => _app.TogglePopup();
        var settingsItem = new ToolStripMenuItem("设置…");
        settingsItem.Click += (_, _) => _app.OpenSettings();
        var updateItem = new ToolStripMenuItem("检查更新…");
        updateItem.Click += (_, _) => _app.CheckForUpdatesManually();
        var exitItem = new ToolStripMenuItem("退出");
        exitItem.Click += (_, _) => _app.ExitApp();
        menu.Items.Add(_toggleItem);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(settingsItem);
        menu.Items.Add(updateItem);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(exitItem);
        menu.Opening += (_, _) => _toggleItem.Text = _app.IsPopupVisible ? "隐藏待办" : "显示待办";

        _icon = new NotifyIcon
        {
            Icon = AppIcon.Load() ?? SystemIcons.Application,
            Text = "QuickTodo",
            Visible = true,
            ContextMenuStrip = menu,
        };

        // 左键点击托盘图标 = 弹出/收起，等同 mac 版点击菜单栏图标
        _icon.MouseClick += (_, e) =>
        {
            if (e.Button == MouseButtons.Left) _app.TogglePopup();
        };
    }

    /// <summary>页面报告当前用户名时，把它显示在托盘提示里。</summary>
    public void SetUser(string user)
    {
        try
        {
            var text = string.IsNullOrWhiteSpace(user) ? "QuickTodo" : "QuickTodo · " + user;
            _icon.Text = text.Length > 63 ? text[..63] : text;
        }
        catch
        {
        }
    }

    public void ShowUpdateBalloon()
    {
        try
        {
            _icon.ShowBalloonTip(8000, "QuickTodo",
                "发现新版本，右键托盘图标 → 检查更新… 查看详情。", ToolTipIcon.Info);
        }
        catch
        {
        }
    }

    public void Dispose()
    {
        _icon.Visible = false;
        _icon.Dispose();
    }
}
