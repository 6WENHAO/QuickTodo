import AppKit

struct TagRule: Codable, Equatable {
    var id: String = UUID().uuidString
    var tag: String = ""
    var terms: [String] = []
    var fields: [String] = ["title", "progress"]

    func matches(title: String, progress: [ProgressStep]) -> Bool {
        let tag = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tag.isEmpty else { return false }
        let terms = terms.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !terms.isEmpty else { return false }
        let fieldSet = Set(fields)
        var text = ""
        if fieldSet.contains("title") { text += title + "\n" }
        if fieldSet.contains("progress") { text += progress.map { $0.title }.joined(separator: "\n") }
        if text.isEmpty { return false }
        let lower = text.lowercased()
        return terms.contains { lower.contains($0.lowercased()) }
    }
}

func qtNormalizeTagRules(_ rules: [TagRule]) -> [TagRule] {
    var out: [TagRule] = []
    var seen = Set<String>()
    for rule in rules {
        var r = rule
        r.tag = r.tag.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        r.terms = r.terms.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        r.fields = r.fields.filter { $0 == "title" || $0 == "progress" }
        if r.tag.isEmpty || r.terms.isEmpty || r.fields.isEmpty { continue }
        let key = r.tag.lowercased()
        if seen.contains(key) { continue }
        seen.insert(key)
        out.append(r)
    }
    return out
}

/// 返回该任务按规则应该自动拥有的标签（不修改原任务）。
func qtAutoTagNames(title: String, progress: [ProgressStep], rules: [TagRule]) -> [String] {
    var out: [String] = []
    for rule in rules where rule.matches(title: title, progress: progress) {
        let tag = rule.tag.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tag.isEmpty && !out.contains(tag) { out.append(tag) }
    }
    return out
}

struct Prefs: Codable, Equatable {
    static let defaultSyncURL = "https://quicktodo.askhow.top"
    var theme = 0, accent = 0, fontSize = 15, opacity = 85, size = 1
    var bold = false, compact = false, autoHide = true, top = true
    var showDates = true, showPriority = true, hideDone = false
    var importance = 1, deadline = 1
    var shrinkOnExit = true, animateResize = true
    var syncURL = Prefs.defaultSyncURL, syncUser = ""
    var autoSync = true, syncInterval = 60
    var collapsedCount = 5
    var floatingWindow = true
    var tagRules: [TagRule] = []
    var tagRulesUpdatedAt: Double = 0
    var shareFriends: [String] = []

    // 待办窗口、图标弹窗与设置页统一为同一尺寸。
    var dimensions: NSSize { NSSize(width: 420, height: 540) }
    var appearance: NSAppearance? {
        theme == 0 ? nil : NSAppearance(named: theme == 1 ? .aqua : .darkAqua)
    }
    var dark: Bool {
        (appearance ?? NSApp.effectiveAppearance).bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
    private func color(_ light: Int, _ night: Int) -> NSColor {
        let n = dark ? night : light
        return NSColor(srgbRed: CGFloat(n >> 16) / 255, green: CGFloat(n >> 8 & 255) / 255,
                       blue: CGFloat(n & 255) / 255, alpha: 1)
    }
    var ink: NSColor { color(0x112529, 0xF7FAFA) }
    var muted: NSColor { color(0x52646A, 0xBCCACC) }
    var surface: NSColor { color(0xF3F7F6, 0x182124) }
    var card: NSColor { color(0xFFFFFF, 0x253135) }
    var tint: NSColor {
        color([0x007469, 0x225DBD, 0x6946BC, 0xAD490F][accent],
              [0x64E1C7, 0x92BFFF, 0xC7ACFF, 0xFFAC72][accent])
    }
    var font: NSFont { .systemFont(ofSize: CGFloat(fontSize), weight: bold ? .semibold : .medium) }

    private static let key = "QuickTodo.preferences.v1"
    static func load(from defaults: UserDefaults = .standard) -> Prefs {
        guard let data = defaults.data(forKey: key),
              let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return Self() }
        let fallback: [String: Any] = ["shrinkOnExit": true, "animateResize": true,
            "syncURL": Prefs.defaultSyncURL, "syncUser": "", "autoSync": true, "syncInterval": 60, "collapsedCount": 5, "floatingWindow": true,
            "tagRules": [], "tagRulesUpdatedAt": 0.0, "shareFriends": []]
        guard let merged = try? JSONSerialization.data(withJSONObject: saved.merging(fallback) { value, _ in value }),
              let p = try? JSONDecoder().decode(Self.self, from: merged),
              (0...2).contains(p.theme), (0...3).contains(p.accent), (0...2).contains(p.size),
              (13...20).contains(p.fontSize), (35...100).contains(p.opacity),
              (0...2).contains(p.importance), (0...3).contains(p.deadline),
              (1...20).contains(p.collapsedCount) else { return Self() }
        var result = p
        result.tagRules = qtNormalizeTagRules(result.tagRules)
        var friends: [String] = []
        for name in result.shareFriends {
            let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty && !friends.contains(t) { friends.append(t) }
            if friends.count >= 30 { break }
        }
        result.shareFriends = friends
        if result.syncURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.syncURL = Self.defaultSyncURL
        }
        return result
    }
    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}
