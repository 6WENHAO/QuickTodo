using System.Text.Json;
using System.Text.Json.Serialization;
using Avalonia.Media;

namespace QuickTodo.Windows;

public static class JsonOpts
{
    public static readonly JsonSerializerOptions Camel = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true,
        WriteIndented = false,
    };

    public static readonly JsonSerializerOptions CamelPretty = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true,
        WriteIndented = true,
    };
}

/// <summary>本机偏好（mac 版 Prefs 的移植，默认值与校验范围一致）。</summary>
public sealed class Prefs
{
    public const string DefaultSyncURL = "https://quicktodo.askhow.top";

    public int Theme { get; set; } = 0;          // 0 跟随系统 / 1 浅色 / 2 深色
    public int Accent { get; set; } = 0;         // 0 青绿 / 1 蓝 / 2 紫 / 3 橙
    public int FontSize { get; set; } = 15;
    public int Opacity { get; set; } = 85;
    public int Size { get; set; } = 1;           // 遗留字段（mac 版同样未使用）
    public bool Bold { get; set; } = false;
    public bool Compact { get; set; } = false;
    public bool AutoHide { get; set; } = true;
    public bool Top { get; set; } = true;
    public bool ShowDates { get; set; } = true;
    public bool ShowPriority { get; set; } = true;
    public bool HideDone { get; set; } = false;   // 遗留字段
    public int Importance { get; set; } = 1;
    public int Deadline { get; set; } = 1;
    public bool ShrinkOnExit { get; set; } = true;
    public bool AnimateResize { get; set; } = true;
    public string SyncURL { get; set; } = DefaultSyncURL;
    public string SyncUser { get; set; } = string.Empty;
    public bool AutoSync { get; set; } = true;
    public int SyncInterval { get; set; } = 60;
    public int CollapsedCount { get; set; } = 5;
    public bool FloatingWindow { get; set; } = true;
    public List<TagRule> TagRules { get; set; } = new();
    public double TagRulesUpdatedAt { get; set; } = 0;
    public List<string> ShareFriends { get; set; } = new();
    public int ViewAxis { get; set; } = 0;

    [JsonIgnore] public static string FilePath => Path.Combine(Store.DataDirectory, "preferences.json");

    public static Prefs Load()
    {
        try
        {
            if (File.Exists(FilePath))
            {
                var p = JsonSerializer.Deserialize<Prefs>(File.ReadAllText(FilePath), JsonOpts.Camel);
                if (p is not null && p.IsValid())
                {
                    p.TagRules = AutoTags.Normalize(p.TagRules ?? new List<TagRule>());
                    p.ShareFriends = (p.ShareFriends ?? new List<string>()).Select(s => (s ?? "").Trim()).Where(s => s.Length > 0).Distinct().Take(30).ToList();
                    if (string.IsNullOrWhiteSpace(p.SyncURL)) p.SyncURL = DefaultSyncURL;
                    if (p.SyncUser is null) p.SyncUser = string.Empty;
                    return p;
                }
            }
        }
        catch
        {
            // 配置损坏时回退默认，不影响启动
        }
        return new Prefs();
    }

    private bool IsValid() =>
        Theme is >= 0 and <= 2 && Accent is >= 0 and <= 3 && Size is >= 0 and <= 2 &&
        FontSize is >= 13 and <= 20 && Opacity is >= 35 and <= 100 &&
        Importance is >= 0 and <= 2 && Deadline is >= 0 and <= 3 &&
        CollapsedCount is >= 1 and <= 20;

    public void Save()
    {
        try
        {
            Directory.CreateDirectory(Store.DataDirectory);
            File.WriteAllText(FilePath, JsonSerializer.Serialize(this, JsonOpts.CamelPretty));
        }
        catch
        {
        }
    }

    // ---- 配色（mac 版 Prefs.color 同款十六进制） ----

    public bool IsDark(bool systemDark) => Theme == 2 || (Theme == 0 && systemDark);

    public static Color Ink(bool dark) => Color.Parse(dark ? "#F7FAFA" : "#112529");
    public static Color Muted(bool dark) => Color.Parse(dark ? "#BCCACC" : "#52646A");
    public static Color Surface(bool dark) => Color.Parse(dark ? "#182124" : "#F3F7F6");
    public static Color Card(bool dark) => Color.Parse(dark ? "#253135" : "#FFFFFF");

    public Color Tint(bool dark) => accent(dark, Accent);

    public static Color accent(bool dark, int a)
    {
        var light = new[] { "#007469", "#225DBD", "#6946BC", "#AD490F" };
        var night = new[] { "#64E1C7", "#92BFFF", "#C7ACFF", "#FFAC72" };
        var i = Math.Clamp(a, 0, 3);
        return Color.Parse(dark ? night[i] : light[i]);
    }

    public double FontPx => FontSize;
    public string FontWeightText => Bold ? "SemiBold" : "Medium";
}
