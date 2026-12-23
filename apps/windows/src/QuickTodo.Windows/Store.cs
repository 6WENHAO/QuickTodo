using System.Text.Json;

namespace QuickTodo.Windows;

/// <summary>本地任务仓库（mac 版 Core.swift 的 Store 移植）。
/// 数据文件：%APPDATA%\QuickTodo\tasks.json（mac 版为 ~/Library/Application Support/QuickTodo/tasks.json）。</summary>
public sealed class Store
{
    private readonly List<TodoItem> _items = new();
    private bool _suppressNotify;

    public IReadOnlyList<TodoItem> Items => _items;
    public event Action? Changed;

    public static string DataDirectory => OperatingSystem.IsWindows()
        ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "QuickTodo")
        // dev on macOS/Linux: isolated directory, never touch the mac client's data
        : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "QuickTodo-dev");

    public static string FilePath => Path.Combine(DataDirectory, "tasks.json");

    public void Load()
    {
        try
        {
            if (File.Exists(FilePath))
            {
                var loaded = JsonSerializer.Deserialize<List<TodoItem>>(File.ReadAllText(FilePath), JsonOpts.Camel);
                if (loaded is not null)
                {
                    _items.Clear();
                    foreach (var t in loaded)
                    {
                        t.Tags ??= new List<string>();
                        t.Progress ??= new List<ProgressStep>();
                        if (string.IsNullOrEmpty(t.Id)) t.Id = Guid.NewGuid().ToString();
                        _items.Add(t);
                    }
                }
            }
        }
        catch
        {
            // ignore corrupted file
        }
    }

    public void Save()
    {
        try
        {
            Directory.CreateDirectory(DataDirectory);
            var json = JsonSerializer.Serialize(_items, JsonOpts.Camel);
            var tmp = FilePath + ".tmp";
            File.WriteAllText(tmp, json);
            File.Move(tmp, FilePath, overwrite: true);
        }
        catch
        {
        }
        if (!_suppressNotify) Changed?.Invoke();
    }

    public void Add(TodoItem item)
    {
        _items.Add(item);
        Save();
    }

    public TodoItem? Find(string id) => _items.FirstOrDefault(t => t.Id == id);

    public void ToggleDone(string id)
    {
        var item = Find(id);
        if (item is null) return;
        item.Done = !item.Done;
        item.CompletedAt = item.Done ? QtTime.NowApple() : null;
        item.UpdatedAt = QtTime.NowApple();
        Save();
    }

    public void Update(string id, string title, int importance, double? deadline, List<string> tags)
    {
        var item = Find(id);
        if (item is null) return;
        item.Title = title;
        item.Importance = importance;
        item.Deadline = deadline;
        item.Tags = tags;
        item.UpdatedAt = QtTime.NowApple();
        Save();
    }

    public void ToggleStep(string itemId, string stepId)
    {
        var step = Find(itemId)?.Progress.FirstOrDefault(s => s.Id == stepId);
        if (step is null) return;
        step.Done = !step.Done;
        Find(itemId)!.UpdatedAt = QtTime.NowApple();
        Save();
    }

    public void AddStep(string itemId, string title)
    {
        var t = (title ?? string.Empty).Trim();
        if (t.Length == 0) return;
        var item = Find(itemId);
        if (item is null) return;
        item.Progress.Add(new ProgressStep { Title = t });
        item.UpdatedAt = QtTime.NowApple();
        Save();
    }

    public void RemoveStep(string itemId, string stepId)
    {
        var item = Find(itemId);
        if (item is null) return;
        item.Progress.RemoveAll(s => s.Id == stepId);
        item.UpdatedAt = QtTime.NowApple();
        Save();
    }

    /// <summary>将标签规则应用到全部待办，只补标签（不删除手动标签）。返回被改动的任务数。</summary>
    public int ApplyTagRules(IEnumerable<TagRule> rules)
    {
        var list = rules.ToList();
        var count = 0;
        foreach (var item in _items)
        {
            var names = AutoTags.AutoTagNames(item.Title, item.Progress, list);
            var missing = names.Where(n => !item.Tags.Contains(n)).ToList();
            if (missing.Count == 0) continue;
            item.Tags.AddRange(missing);
            item.UpdatedAt = QtTime.NowApple();
            count++;
        }
        if (count > 0) Save();
        return count;
    }

    /// <summary>合并远端任务：同 id 且远端 updatedAt 不旧就替换；远端没有的 id 不会删除本地。返回是否有变化。</summary>
    public bool MergeRemote(IReadOnlyList<TodoItem> remote)
    {
        var changed = false;
        foreach (var r in remote)
        {
            var i = _items.FindIndex(t => t.Id == r.Id);
            if (i >= 0)
            {
                if (r.UpdatedAt >= _items[i].UpdatedAt && !SameTask(r, _items[i]))
                {
                    _items[i] = r;
                    changed = true;
                }
            }
            else
            {
                _items.Add(r);
                changed = true;
            }
        }
        if (changed) Save();
        return changed;
    }

    private static bool SameTask(TodoItem a, TodoItem b)
    {
        try { return JsonSerializer.Serialize(a, JsonOpts.Camel) == JsonSerializer.Serialize(b, JsonOpts.Camel); }
        catch { return false; }
    }

    public void Archive(string id)
    {
        var item = Find(id);
        if (item is null || item.Archived) return;
        item.Archived = true;
        item.ArchivedAt = QtTime.NowApple();
        item.UpdatedAt = QtTime.NowApple();
        Save();
    }

    public void Unarchive(string id)
    {
        var item = Find(id);
        if (item is null) return;
        item.Archived = false;
        item.ArchivedAt = null;
        item.UpdatedAt = QtTime.NowApple();
        Save();
    }

    public void ArchiveDone()
    {
        var changed = false;
        foreach (var item in _items)
        {
            if (!item.Done || item.Archived) continue;
            item.Archived = true;
            item.ArchivedAt = QtTime.NowApple();
            item.UpdatedAt = QtTime.NowApple();
            changed = true;
        }
        if (changed) Save();
    }

    public void ClearDone()
    {
        _items.RemoveAll(t => t.Done);
        Save();
    }
}
