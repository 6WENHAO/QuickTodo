import AppKit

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
            "syncURL": Prefs.defaultSyncURL, "syncUser": "", "autoSync": true, "syncInterval": 60, "collapsedCount": 5, "floatingWindow": true]
        guard let merged = try? JSONSerialization.data(withJSONObject: saved.merging(fallback) { value, _ in value }),
              let p = try? JSONDecoder().decode(Self.self, from: merged),
              (0...2).contains(p.theme), (0...3).contains(p.accent), (0...2).contains(p.size),
              (13...20).contains(p.fontSize), (35...100).contains(p.opacity),
              (0...2).contains(p.importance), (0...3).contains(p.deadline),
              (1...20).contains(p.collapsedCount) else { return Self() }
        var result = p
        if result.syncURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.syncURL = Self.defaultSyncURL
        }
        return result
    }
    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}
