using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;

namespace QuickTodo.Windows;

public static class Dialogs
{
    private static Window BaseWindow(Window owner, string title, double width = 380)
    {
        return new Window
        {
            Title = title,
            Width = width,
            SizeToContent = SizeToContent.Height,
            CanResize = false,
            ShowInTaskbar = false,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            Background = Brushes.White,
            MinWidth = width,
            MaxWidth = width,
        };
    }

    private static StackPanel ButtonRow(out StackPanel row)
    {
        row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, HorizontalAlignment = HorizontalAlignment.Right };
        return row;
    }

    public static async Task<int> Message(Window owner, string title, string message, params string[] buttons)
    {
        if (buttons.Length == 0) buttons = new[] { "好" };
        var dialog = BaseWindow(owner, title);
        var root = new StackPanel { Margin = new Thickness(22, 18, 22, 16), Spacing = 10 };
        root.Children.Add(new TextBlock { Text = title, FontSize = 16, FontWeight = FontWeight.SemiBold, TextWrapping = TextWrapping.Wrap });
        root.Children.Add(new TextBlock { Text = message, FontSize = 13, TextWrapping = TextWrapping.Wrap, LineHeight = 20 });
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, HorizontalAlignment = HorizontalAlignment.Right };
        for (int i = 0; i < buttons.Length; i++)
        {
            var idx = i;
            var b = new Button { Content = buttons[i], MinWidth = 76, HorizontalContentAlignment = HorizontalAlignment.Center };
            if (i == 0) b.Classes.Add("accent");
            b.Click += (_, _) => dialog.Close(idx);
            row.Children.Add(b);
        }
        root.Children.Add(row);
        dialog.Content = root;
        var result = await dialog.ShowDialog<int>(owner);
        return result;
    }

    public static async Task<string?> UsernameSetup(Window owner)
    {
        var dialog = BaseWindow(owner, "QuickTodo 初始设置", 420);
        var note = new TextBlock
        {
            Text = "请输入一个用户名。其它设备填写相同的用户名，就能同步同一份待办。\n\n同步地址默认：https://quicktodo.askhow.top\n稍后可在「设置 → 同步」修改。",
            FontSize = 13, TextWrapping = TextWrapping.Wrap, LineHeight = 20,
        };
        var field = new TextBox { Watermark = "输入用户名", FontSize = 14 };
        var error = new TextBlock { FontSize = 12, Foreground = Brushes.Firebrick, IsVisible = false };
        var root = new StackPanel { Margin = new Thickness(22, 18, 22, 16), Spacing = 10 };
        root.Children.Add(new TextBlock { Text = "欢迎使用 QuickTodo", FontSize = 17, FontWeight = FontWeight.SemiBold });
        root.Children.Add(note);
        root.Children.Add(field);
        root.Children.Add(error);
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, HorizontalAlignment = HorizontalAlignment.Right };
        var start = new Button { Content = "开始使用", MinWidth = 90 };
        var exit = new Button { Content = "退出", MinWidth = 76 };
        start.Click += (_, _) =>
        {
            var name = field.Text?.Trim() ?? string.Empty;
            if (name.Length == 0)
            {
                error.Text = "用户名不能为空，请输入后再开始。";
                error.IsVisible = true;
                return;
            }
            dialog.Close(name);
        };
        exit.Click += (_, _) => dialog.Close(null);
        row.Children.Add(exit); row.Children.Add(start);
        root.Children.Add(row);
        dialog.Content = root;
        dialog.Opened += (_, _) => field.Focus();
        var result = await dialog.ShowDialog<string?>(owner);
        return string.IsNullOrWhiteSpace(result) ? null : result;
    }

    public static async Task<TagRule?> EditTagRule(Window owner, TagRule? existing)
    {
        var dialog = BaseWindow(owner, existing is null ? "添加自动标签" : "编辑自动标签", 440);
        var tagField = new TextBox { Watermark = "标签名（不需要 #）", Text = existing?.Tag ?? "", FontSize = 13 };
        var termsField = new TextBox { Watermark = "匹配词，例如：会议, 项目, 客户", Text = string.Join(", ", existing?.Terms ?? new List<string>()), FontSize = 13 };
        var titleCheck = new CheckBox { Content = "标题", IsChecked = existing?.Fields.Contains("title") ?? true };
        var stepsCheck = new CheckBox { Content = "进度步骤", IsChecked = existing?.Fields.Contains("progress") ?? true };
        var error = new TextBlock { FontSize = 12, Foreground = Brushes.Firebrick, IsVisible = false };
        var root = new StackPanel { Margin = new Thickness(22, 18, 22, 16), Spacing = 8 };
        root.Children.Add(new TextBlock { Text = existing is null ? "添加自动标签" : "编辑自动标签", FontSize = 16, FontWeight = FontWeight.SemiBold });
        root.Children.Add(new TextBlock { Text = "一个标签可以有多个匹配词（用逗号分隔，不区分大小写）。选择要匹配的字段。", FontSize = 12, TextWrapping = TextWrapping.Wrap });
        root.Children.Add(new TextBlock { Text = "标签名", FontSize = 11, Foreground = Brushes.Gray });
        root.Children.Add(tagField);
        root.Children.Add(new TextBlock { Text = "匹配词（逗号分隔）", FontSize = 11, Foreground = Brushes.Gray });
        root.Children.Add(termsField);
        var fields = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 16 };
        fields.Children.Add(titleCheck); fields.Children.Add(stepsCheck);
        root.Children.Add(fields);
        root.Children.Add(error);
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, HorizontalAlignment = HorizontalAlignment.Right };
        var cancel = new Button { Content = "取消", MinWidth = 76 };
        var save = new Button { Content = "保存", MinWidth = 76 };
        cancel.Click += (_, _) => dialog.Close(null);
        save.Click += (_, _) =>
        {
            var tag = AutoTags.CleanTag(tagField.Text);
            var terms = (termsField.Text ?? string.Empty)
                .Split(new[] { ',', '，', '、', ';', '；', '\n', '\r' }, StringSplitOptions.RemoveEmptyEntries)
                .Select(t => t.Trim()).Where(t => t.Length > 0).Distinct().ToList();
            var f = new List<string>();
            if (titleCheck.IsChecked == true) f.Add("title");
            if (stepsCheck.IsChecked == true) f.Add("progress");
            if (tag.Length == 0 || terms.Count == 0 || f.Count == 0)
            {
                error.Text = "请填写标签名、至少一个匹配词，并选择标题或进度步骤至少一个匹配位置。";
                error.IsVisible = true;
                return;
            }
            var rule = new TagRule
            {
                Id = existing?.Id ?? Guid.NewGuid().ToString(),
                Tag = tag, Terms = terms, Fields = f,
            };
            dialog.Close(rule);
        };
        row.Children.Add(cancel); row.Children.Add(save);
        root.Children.Add(row);
        dialog.Content = root;
        dialog.Opened += (_, _) => tagField.Focus();
        return await dialog.ShowDialog<TagRule?>(owner);
    }

    public static async Task<ShareRecipient?> AskShareRecipient(Window owner, IReadOnlyList<string> savedFriends)
    {
        var dialog = BaseWindow(owner, "发送给 QuickTodo 用户", 420);
        var field = new TextBox { Watermark = "对方的 QuickTodo 用户名", FontSize = 14 };
        var save = new CheckBox { Content = "保存为好友，下次可直接选择", IsChecked = true };
        var error = new TextBlock { FontSize = 12, Foreground = Brushes.Firebrick, IsVisible = false };
        var root = new StackPanel { Margin = new Thickness(22, 18, 22, 16), Spacing = 9 };
        root.Children.Add(new TextBlock { Text = "发送给 QuickTodo 用户", FontSize = 16, FontWeight = FontWeight.SemiBold });
        root.Children.Add(new TextBlock { Text = "对方下次同步后会在「收件箱」看到这条分享，不需要打开链接。", FontSize = 12, TextWrapping = TextWrapping.Wrap, LineHeight = 19 });
        if (savedFriends.Count > 0)
        {
            root.Children.Add(new TextBlock { Text = "已保存好友（点击填入）", FontSize = 11, Foreground = Brushes.Gray });
            var wrap = new WrapPanel();
            foreach (var name in savedFriends.Take(30))
            {
                var pick = new Button { Content = "@" + name, FontSize = 12, Padding = new Thickness(8, 4), Margin = new Thickness(0, 0, 6, 6) };
                pick.Click += (_, _) => { field.Text = name; field.Focus(); };
                wrap.Children.Add(pick);
            }
            var scroll = new ScrollViewer { MaxHeight = 110, Content = wrap };
            root.Children.Add(scroll);
        }
        root.Children.Add(new TextBlock { Text = "对方的 QuickTodo 用户名", FontSize = 11, Foreground = Brushes.Gray });
        root.Children.Add(field);
        root.Children.Add(save);
        root.Children.Add(error);
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, HorizontalAlignment = HorizontalAlignment.Right };
        var cancel = new Button { Content = "取消", MinWidth = 76 };
        var send = new Button { Content = "发送", MinWidth = 76 };
        send.Classes.Add("accent");
        cancel.Click += (_, _) => dialog.Close(null);
        send.Click += (_, _) =>
        {
            var name = (field.Text ?? string.Empty).Trim().TrimStart('@').Trim();
            if (name.Length == 0) { error.Text = "请输入对方用户名。"; error.IsVisible = true; return; }
            dialog.Close(new ShareRecipient(name, save.IsChecked == true));
        };
        row.Children.Add(cancel); row.Children.Add(send);
        root.Children.Add(row);
        dialog.Content = root;
        dialog.Opened += (_, _) => field.Focus();
        return await dialog.ShowDialog<ShareRecipient?>(owner);
    }

    public static async Task<InboxChoice?> PickInboxItem(Window owner, IReadOnlyList<InboxItem> items)
    {
        var dialog = BaseWindow(owner, "收到的分享", 480);
        var lines = items.Select(InboxLine).ToList();
        var combo = new ComboBox { ItemsSource = lines, SelectedIndex = 0, HorizontalAlignment = HorizontalAlignment.Stretch, MinHeight = 34 };
        var error = new TextBlock { FontSize = 12, Foreground = Brushes.Firebrick, IsVisible = false };
        var root = new StackPanel { Margin = new Thickness(22, 18, 22, 16), Spacing = 9 };
        root.Children.Add(new TextBlock { Text = "收到的分享", FontSize = 16, FontWeight = FontWeight.SemiBold });
        root.Children.Add(new TextBlock { Text = "共 " + items.Count + " 条待处理。选择一条，然后点「导入所选」；「忽略所选」只移除这条收件箱记录。", FontSize = 12, TextWrapping = TextWrapping.Wrap, LineHeight = 19 });
        root.Children.Add(combo);
        root.Children.Add(error);
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, HorizontalAlignment = HorizontalAlignment.Right };
        var close = new Button { Content = "关闭", MinWidth = 70 };
        var ignore = new Button { Content = "忽略所选", MinWidth = 84 };
        var import = new Button { Content = "导入所选", MinWidth = 84 };
        import.Classes.Add("accent");
        close.Click += (_, _) => dialog.Close(null);
        ignore.Click += (_, _) => dialog.Close(new InboxChoice(combo.SelectedIndex, false));
        import.Click += (_, _) => dialog.Close(new InboxChoice(combo.SelectedIndex, true));
        row.Children.Add(close); row.Children.Add(ignore); row.Children.Add(import);
        root.Children.Add(row);
        dialog.Content = root;
        return await dialog.ShowDialog<InboxChoice?>(owner);
    }

    private static string InboxLine(InboxItem x)
    {
        var from = string.IsNullOrWhiteSpace(x.From) ? "好友" : "@" + x.From;
        return x.Kind == "tag"
            ? "来自 " + from + " · 标签 #" + x.Tag + " · " + x.Count + " 条"
            : "来自 " + from + " · " + (string.IsNullOrWhiteSpace(x.Title) ? "一份分享" : x.Title);
    }
}

public sealed record ShareRecipient(string Name, bool Save);
public sealed record InboxChoice(int Index, bool Import);
