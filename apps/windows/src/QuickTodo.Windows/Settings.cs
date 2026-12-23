using System.Text.Json;
using System.Text.Json.Serialization;

namespace QuickTodo.Windows;

/// <summary>本机设置，保存在 %LOCALAPPDATA%\QuickTodo\settings.json（与 mac 版偏好设置独立于待办数据一致）。</summary>
internal sealed class Settings
{
    public const string DefaultServerUrl = "https://quicktodo.askhow.top";

    public string ServerUrl { get; set; } = DefaultServerUrl;

    /// <summary>窗口失去焦点时自动收起（对齐 mac 版「切到别的应用会自动收起」）。</summary>
    public bool AutoHideOnBlur { get; set; } = true;

    public bool LaunchOnStartup { get; set; }

    public PopupBounds? PopupBounds { get; set; }

    [JsonIgnore]
    public static string DirectoryPath =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "QuickTodo");

    [JsonIgnore]
    public static string FilePath => Path.Combine(DirectoryPath, "settings.json");

    private static readonly JsonSerializerOptions IoOptions = new() { WriteIndented = true };

    public static Settings Load()
    {
        try
        {
            if (File.Exists(FilePath))
            {
                var loaded = JsonSerializer.Deserialize<Settings>(File.ReadAllText(FilePath));
                if (loaded is not null)
                {
                    if (string.IsNullOrWhiteSpace(loaded.ServerUrl)) loaded.ServerUrl = DefaultServerUrl;
                    return loaded;
                }
            }
        }
        catch
        {
            // 配置损坏时回退默认，不影响启动
        }
        return new Settings();
    }

    public void Save()
    {
        try
        {
            Directory.CreateDirectory(DirectoryPath);
            File.WriteAllText(FilePath, JsonSerializer.Serialize(this, IoOptions));
        }
        catch
        {
        }
    }
}

internal sealed class PopupBounds
{
    public int X { get; set; }
    public int Y { get; set; }
    public int Width { get; set; } = 980;
    public int Height { get; set; } = 720;
}
