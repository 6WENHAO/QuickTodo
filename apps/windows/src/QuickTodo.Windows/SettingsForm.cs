namespace QuickTodo.Windows;

/// <summary>
/// 设置窗口：服务端地址、失焦收起、开机启动、关于与检查更新。
/// </summary>
internal sealed class SettingsForm : Form
{
    private readonly Settings _settings;
    private readonly Action _onServerChanged;
    private readonly TextBox _serverBox = new()
    {
        AutoCompleteMode = AutoCompleteMode.None,
        Dock = DockStyle.Fill,
    };
    private readonly CheckBox _autoHideBox = new() { AutoSize = true };
    private readonly CheckBox _startupBox = new() { AutoSize = true };
    private readonly Button _updateButton = new() { AutoSize = true, Text = "检查更新…" };

    public SettingsForm(Settings settings, Action onServerChanged)
    {
        _settings = settings;
        _onServerChanged = onServerChanged;

        Text = "QuickTodo 设置";
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.CenterParent;
        ClientSize = new Size(480, 360);
        var icon = AppIcon.Load();
        if (icon is not null) Icon = icon;

        var layout = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            Padding = new Padding(20, 16, 20, 12),
            ColumnCount = 2,
            RowCount = 0,
        };
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 96));
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));

        _serverBox.Text = _settings.ServerUrl;
        AddRow(layout, "服务端地址", _serverBox);
        AddTip(layout, "同步服务端（与 mac 版「设置 → 同步」相同），默认 https://quicktodo.askhow.top");

        _autoHideBox.Text = "鼠标移开自动收起（对齐 mac 版弹窗行为）";
        _autoHideBox.Checked = _settings.AutoHideOnBlur;
        AddRow(layout, "弹窗", _autoHideBox);

        _startupBox.Text = "开机时启动 QuickTodo";
        _startupBox.Checked = _settings.LaunchOnStartup;
        AddRow(layout, "启动", _startupBox);

        var about = new Label
        {
            AutoSize = true,
            Text = "版本 " + UpdateChecker.CurrentVersion + "\n数据与设置目录：\n" + Settings.DirectoryPath,
        };
        AddRow(layout, "关于", about);

        var links = new FlowLayoutPanel { AutoSize = true, WrapContents = false };
        links.Controls.Add(MakeLink("官网", "https://quicktodo.askhow.top/"));
        links.Controls.Add(MakeLink("文档", "https://6wenhao.github.io/QuickTodo/"));
        links.Controls.Add(MakeLink("GitHub", "https://github.com/6WENHAO/QuickTodo"));
        AddRow(layout, "", links);

        var buttons = new FlowLayoutPanel
        {
            Dock = DockStyle.Bottom,
            FlowDirection = FlowDirection.RightToLeft,
            Padding = new Padding(12, 6, 16, 12),
            Height = 48,
        };
        var closeBtn = new Button { AutoSize = true, Text = "关闭" };
        closeBtn.Click += (_, _) => Close();
        var saveBtn = new Button { AutoSize = true, Text = "保存" };
        saveBtn.Click += (_, _) => Save();
        _updateButton.Click += CheckUpdateClicked;
        buttons.Controls.Add(closeBtn);
        buttons.Controls.Add(saveBtn);
        buttons.Controls.Add(_updateButton);

        Controls.Add(layout);
        Controls.Add(buttons);
    }

    private static LinkLabel MakeLink(string text, string url)
    {
        var link = new LinkLabel { AutoSize = true, Text = text, Margin = new Padding(0, 6, 14, 0) };
        link.LinkClicked += (_, _) =>
        {
            try { OpenUrl(url); } catch { }
        };
        return link;
    }

    private static void OpenUrl(string url)
    {
        var psi = new System.Diagnostics.ProcessStartInfo(url) { UseShellExecute = true };
        System.Diagnostics.Process.Start(psi);
    }

    private void AddRow(TableLayoutPanel layout, string label, Control control)
    {
        int row = layout.RowCount++;
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.Controls.Add(new Label
        {
            Text = label,
            AutoSize = true,
            Anchor = AnchorStyles.Left,
            Margin = new Padding(0, 8, 0, 0),
        }, 0, row);
        control.Margin = new Padding(6, 5, 0, 0);
        layout.Controls.Add(control, 1, row);
    }

    private void AddTip(TableLayoutPanel layout, string tip)
    {
        int row = layout.RowCount++;
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.Controls.Add(new Label
        {
            Text = tip,
            AutoSize = true,
            ForeColor = SystemColors.GrayText,
            Margin = new Padding(0, 2, 0, 0),
        }, 1, row);
    }

    private void Save()
    {
        var server = _serverBox.Text.Trim();
        while (server.EndsWith('/')) server = server[..^1];
        if (server.Length == 0)
        {
            MessageBox.Show(this, "请填写同步服务端地址");
            return;
        }
        if (!Uri.TryCreate(server, UriKind.Absolute, out var uri) ||
            (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            MessageBox.Show(this, "服务端地址需要是 http(s) 地址，例如 https://quicktodo.askhow.top");
            return;
        }

        var changed = !string.Equals(
            SyncServer.NormalizeRemote(server),
            SyncServer.NormalizeRemote(_settings.ServerUrl),
            StringComparison.OrdinalIgnoreCase);

        _settings.ServerUrl = server;
        _settings.AutoHideOnBlur = _autoHideBox.Checked;
        _settings.LaunchOnStartup = _startupBox.Checked;
        _settings.Save();
        SetLaunchOnStartup(_startupBox.Checked);

        if (changed) _onServerChanged();
        MessageBox.Show(this, "设置已保存", "QuickTodo", MessageBoxButtons.OK, MessageBoxIcon.Information);
    }

    private async void CheckUpdateClicked(object? sender, EventArgs e)
    {
        _updateButton.Enabled = false;
        var message = await UpdateChecker.BuildMessageAsync(_serverBox.Text);
        _updateButton.Enabled = true;
        MessageBox.Show(this, message, "检查更新", MessageBoxButtons.OK, MessageBoxIcon.Information);
    }

    private static void SetLaunchOnStartup(bool enabled)
    {
        try
        {
            const string runKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
            using var key = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(runKey, writable: true)
                ?? Microsoft.Win32.Registry.CurrentUser.CreateSubKey(runKey);
            if (key is null) return;
            if (enabled)
            {
                var exe = Environment.ProcessPath;
                if (!string.IsNullOrEmpty(exe)) key.SetValue("QuickTodo", "\"" + exe + "\"");
            }
            else
            {
                key.DeleteValue("QuickTodo", throwOnMissingValue: false);
            }
        }
        catch
        {
        }
    }
}
