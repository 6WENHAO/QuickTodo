using System.Globalization;
using System.Text.Json.Serialization;

namespace QuickTodo.Windows;

/// <summary>时间工具：原始数据时间为 Apple epoch 秒（2001-01-01 起算），与 mac 版/服务端完全一致。</summary>
public static class QtTime
{
    public const double AppleOffset = 978307200;

    /// <summary>当前时间的 Apple epoch 秒（带小数秒，保证同秒内多次操作 updatedAt 仍递增）。</summary>
    public static double NowApple() =>
        Math.Round(DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0, 3) + AppleOffset;

    public static DateTime ToDateTime(double? apple) =>
        apple is null
            ? default
            : DateTimeOffset.FromUnixTimeMilliseconds((long)Math.Round(apple.Value * 1000)).LocalDateTime;

    public static double FromDateTime(DateTime value) =>
        new DateTimeOffset(ToUniversal(value)).ToUnixTimeSeconds() + AppleOffset;

    private static DateTime ToUniversal(DateTime value) =>
        value.Kind == DateTimeKind.Utc ? value : value.ToUniversalTime();

    public static DateTime StartOfDay(DateTime value) => value.Date;

    public static bool IsSameDay(DateTime a, DateTime b) => a.Date == b.Date;

    /// <summary>截止桶：0 已逾期 / 1 今天 / 2 本周内 / 3 更晚 / 4 无截止。</summary>
    public static int Bucket(double? deadline)
    {
        if (deadline is null) return 4;
        var today = DateTime.Today;
        var day = ToDateTime(deadline).Date;
        if (day < today) return 0;
        if (day == today) return 1;
        if (day < today.AddDays(7)) return 2;
        return 3;
    }

    public static bool IsOverdue(double? deadline)
    {
        if (deadline is null) return false;
        return ToDateTime(deadline).Date < DateTime.Today;
    }
}

public enum Importance
{
    High = 0,
    Medium = 1,
    Low = 2,
}

public enum ViewAxis
{
    Deadline = 0,
    Importance = 1,
    Created = 2,
    Completed = 3,
    Tag = 4,
    Archived = 5,
}

public sealed class ProgressStep
{
    [JsonPropertyName("id")] public string Id { get; set; } = Guid.NewGuid().ToString();
    [JsonPropertyName("title")] public string Title { get; set; } = string.Empty;
    [JsonPropertyName("done")] public bool Done { get; set; }
}

/// <summary>任务模型：字段与服务端 tasks.json 完全一致（时间为 Apple epoch 秒）。</summary>
public sealed class TodoItem
{
    [JsonPropertyName("id")] public string Id { get; set; } = Guid.NewGuid().ToString();
    [JsonPropertyName("title")] public string Title { get; set; } = string.Empty;
    [JsonPropertyName("deadline")] public double? Deadline { get; set; }
    [JsonPropertyName("importance")] public int Importance { get; set; } = 1;
    [JsonPropertyName("done")] public bool Done { get; set; }
    [JsonPropertyName("createdAt")] public double CreatedAt { get; set; } = QtTime.NowApple();
    [JsonPropertyName("tags")] public List<string> Tags { get; set; } = new();
    [JsonPropertyName("completedAt")] public double? CompletedAt { get; set; }
    [JsonPropertyName("progress")] public List<ProgressStep> Progress { get; set; } = new();
    [JsonPropertyName("archived")] public bool Archived { get; set; }
    [JsonPropertyName("archivedAt")] public double? ArchivedAt { get; set; }
    [JsonPropertyName("updatedAt")] public double UpdatedAt { get; set; } = QtTime.NowApple();

    [JsonIgnore] public string ImportanceLabel => Importance switch { 0 => "高", 1 => "中", _ => "低" };
}

/// <summary>自动标签规则（mac 版 Preferences.swift 的 TagRule 移植）。</summary>
public sealed class TagRule
{
    [JsonPropertyName("id")] public string Id { get; set; } = Guid.NewGuid().ToString();
    [JsonPropertyName("tag")] public string Tag { get; set; } = string.Empty;
    [JsonPropertyName("terms")] public List<string> Terms { get; set; } = new();
    [JsonPropertyName("fields")] public List<string> Fields { get; set; } = new() { "title", "progress" };

    public bool Matches(string title, List<ProgressStep> progress)
    {
        var tag = (Tag ?? string.Empty).Trim();
        if (tag.Length == 0) return false;
        var terms = (Terms ?? new List<string>())
            .Select(t => (t ?? string.Empty).Trim())
            .Where(t => t.Length > 0)
            .ToList();
        if (terms.Count == 0) return false;
        var fieldSet = new HashSet<string>(Fields ?? new List<string>());
        var text = string.Empty;
        if (fieldSet.Contains("title")) text += title + "\n";
        if (fieldSet.Contains("progress")) text += string.Join("\n", progress.Select(p => p.Title));
        if (text.Length == 0) return false;
        var lower = text.ToLowerInvariant();
        return terms.Any(t => lower.Contains(t.ToLowerInvariant()));
    }
}

public static class AutoTags
{
    /// <summary>与 mac 版 qtNormalizeTagRules 同规则：清洗、去重（按标签小写）。</summary>
    public static List<TagRule> Normalize(IEnumerable<TagRule> rules)
    {
        var output = new List<TagRule>();
        var seen = new HashSet<string>();
        foreach (var rule in rules)
        {
            rule.Tag = CleanTag(rule.Tag);
            rule.Terms = (rule.Terms ?? new List<string>())
                .Select(t => t.Trim())
                .Where(t => t.Length > 0)
                .ToList();
            rule.Fields = (rule.Fields ?? new List<string>())
                .Where(f => f == "title" || f == "progress")
                .ToList();
            if (rule.Tag.Length == 0 || rule.Terms.Count == 0 || rule.Fields.Count == 0) continue;
            var key = rule.Tag.ToLowerInvariant();
            if (!seen.Add(key)) continue;
            output.Add(rule);
        }
        return output;
    }

    public static string CleanTag(string? value)
    {
        var text = (value ?? string.Empty).Trim();
        text = text.Trim('#').Trim();
        return text;
    }

    /// <summary>返回该任务按规则应该自动拥有的标签（不修改原任务）。</summary>
    public static List<string> AutoTagNames(string title, List<ProgressStep> progress, IEnumerable<TagRule> rules)
    {
        var output = new List<string>();
        foreach (var rule in rules)
        {
            if (!rule.Matches(title, progress)) continue;
            var tag = (rule.Tag ?? string.Empty).Trim();
            if (tag.Length > 0 && !output.Contains(tag)) output.Add(tag);
        }
        return output;
    }
}

/// <summary>文本工具（mac 版 Core.swift 的 qt 系列函数移植）。</summary>
public static class QtText
{
    private static readonly char[] TagTrimChars = { ',', '，', '。', '.', ';', '；', '！', '!', '？', '?' };

    /// <summary>从标题里拆出 #标签；返回 (标题, 标签)。与 mac 版 qtParseTags 同规则。</summary>
    public static (string Title, List<string> Tags) ParseTags(string raw)
    {
        var words = new List<string>();
        var tags = new List<string>();
        foreach (var token in (raw ?? string.Empty).Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries))
        {
            var parts = token.Split('#');
            if (parts.Length > 1)
            {
                var word = parts[0];
                if (word.Length > 0) words.Add(word);
                foreach (var part in parts.Skip(1))
                {
                    if (part.Length == 0) continue;
                    var tag = part.Trim(TagTrimChars);
                    if (tag.Length > 0 && !tags.Contains(tag)) tags.Add(tag);
                }
            }
            else
            {
                words.Add(token);
            }
        }
        return (string.Join(" ", words), tags);
    }

    public static string TitleWithTags(TodoItem item)
    {
        return string.Join(" ", item.Tags.Select(t => "#" + t).Append(item.Title));
    }

    public static string CompletionTitle(DateTime day)
    {
        if (day.Date == DateTime.Today) return "今天完成";
        if (day.Date == DateTime.Today.AddDays(-1)) return "昨天完成";
        return day.ToString("M月d日", CultureInfo.GetCultureInfo("zh-CN")) + "完成";
    }

    public static string CompletionTime(double? apple)
    {
        var d = QtTime.ToDateTime(apple);
        return d.ToString("HH:mm");
    }

    public static string DeadlineText(double? apple)
    {
        var d = QtTime.ToDateTime(apple);
        return d.ToString("M/d");
    }
}
