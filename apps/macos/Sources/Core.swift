import AppKit

// MARK: - 模型

enum Importance: Int, Codable, CaseIterable {
    case high = 0, medium = 1, low = 2
    var label: String {
        switch self { case .high: return "高"; case .medium: return "中"; case .low: return "低" }
    }
    var color: NSColor {
        switch self { case .high: return .systemRed; case .medium: return .systemOrange; case .low: return .systemBlue }
    }
}

struct ProgressStep: Codable, Equatable {
    var id = UUID()
    var title: String
    var done = false
}

struct TodoItem: Codable, Equatable {
    var id = UUID()
    var title: String
    var deadline: Date?
    var importance: Importance
    var done = false
    var createdAt = Date()
    var tags: [String] = []
    var completedAt: Date? = nil
    var progress: [ProgressStep] = []
    var archived = false
    var archivedAt: Date? = nil
    var updatedAt: Date = Date()

    init(id: UUID = UUID(), title: String, deadline: Date? = nil, importance: Importance = .medium,
         done: Bool = false, createdAt: Date = Date(), tags: [String] = [], completedAt: Date? = nil,
         progress: [ProgressStep] = [], archived: Bool = false, archivedAt: Date? = nil, updatedAt: Date = Date()) {
        self.id = id; self.title = title; self.deadline = deadline; self.importance = importance
        self.done = done; self.createdAt = createdAt; self.tags = tags; self.completedAt = completedAt
        self.progress = progress
        self.archived = archived; self.archivedAt = archivedAt; self.updatedAt = updatedAt
    }
    enum CodingKeys: String, CodingKey { case id, title, deadline, importance, done, createdAt, tags, completedAt, progress, archived, archivedAt, updatedAt }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decode(String.self, forKey: .title)
        deadline = try c.decodeIfPresent(Date.self, forKey: .deadline)
        importance = try c.decodeIfPresent(Importance.self, forKey: .importance) ?? .medium
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
        progress = try c.decodeIfPresent([ProgressStep].self, forKey: .progress) ?? []
        archived = try c.decodeIfPresent(Bool.self, forKey: .archived) ?? false
        archivedAt = try c.decodeIfPresent(Date.self, forKey: .archivedAt)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
    }
}

enum ViewAxis: Int { case deadline = 0, importance = 1, created = 2, completed = 3, tag = 4, archived = 5 }

func qtParseTags(_ raw: String) -> (title: String, tags: [String]) {
    var words: [String] = []
    var tags: [String] = []
    for token in raw.split(whereSeparator: { $0.isWhitespace }) {
        let parts = token.split(separator: "#", omittingEmptySubsequences: false)
        if parts.count > 1 {
            let word = String(parts[0])
            if !word.isEmpty { words.append(word) }
            for part in parts.dropFirst() where !part.isEmpty {
                let tag = part.trimmingCharacters(in: CharacterSet(charactersIn: ",，。.;；!！?？"))
                if !tag.isEmpty && !tags.contains(tag) { tags.append(tag) }
            }
        } else { words.append(String(token)) }
    }
    return (words.joined(separator: " "), tags)
}

func qtTitleWithTags(_ item: TodoItem) -> String {
    (item.tags.map { "#" + $0 } + [item.title]).joined(separator: " ")
}

func qtCompletionTitle(_ day: Date) -> String {
    let cal = Calendar.current
    if cal.isDateInToday(day) { return "今天完成" }
    if cal.isDateInYesterday(day) { return "昨天完成" }
    let f = DateFormatter()
    f.locale = Locale(identifier: "zh_CN")
    f.dateFormat = "M月d日 EEE"
    return f.string(from: day) + "完成"
}

func qtCompletionTime(_ date: Date) -> String {
    let f = DateFormatter()
    f.dateFormat = "HH:mm"
    return f.string(from: date)
}

func qtDeadlineText(_ d: Date?) -> String {
    guard let d else { return "" }
    let f = DateFormatter()
    f.dateFormat = "M/d"
    return f.string(from: d)
}

func qtIsOverdue(_ d: Date?) -> Bool {
    guard let d else { return false }
    return Calendar.current.startOfDay(for: d) < Calendar.current.startOfDay(for: Date())
}

func qtBucket(_ deadline: Date?) -> Int {
    guard let d = deadline else { return 4 }
    let cal = Calendar.current
    let today = cal.startOfDay(for: Date())
    let dd = cal.startOfDay(for: d)
    if dd < today { return 0 }
    if dd == today { return 1 }
    if let week = cal.date(byAdding: .day, value: 7, to: today), dd < week { return 2 }
    return 3
}

final class Store {
    static let shared = Store()
    static var suppressSave = false
    private(set) var items: [TodoItem] = []
    private var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QuickTodo", isDirectory: true)
        return dir.appendingPathComponent("tasks.json")
    }
    init() { if !Self.suppressSave { load() } }
    func add(_ item: TodoItem) { items.append(item); save() }
    func debugAdd(_ item: TodoItem) { items.append(item) }
    func toggleDone(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].done.toggle()
        items[i].completedAt = items[i].done ? Date() : nil
        items[i].updatedAt = Date()
        save()
    }
    func remove(_ id: UUID) { items.removeAll { $0.id == id }; save() }
    func update(_ id: UUID, title: String, importance: Importance, deadline: Date?, tags: [String]) {
        if let i = items.firstIndex(where: { $0.id == id }) {
            items[i].title = title
            items[i].importance = importance
            items[i].deadline = deadline
            items[i].tags = tags
            items[i].updatedAt = Date()
            save()
        }
    }
    func toggleStep(_ itemId: UUID, stepId: UUID) {
        guard let i = items.firstIndex(where: { $0.id == itemId }),
              let j = items[i].progress.firstIndex(where: { $0.id == stepId }) else { return }
        items[i].progress[j].done.toggle()
        items[i].updatedAt = Date()
        save()
    }
    func addStep(_ itemId: UUID, title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let i = items.firstIndex(where: { $0.id == itemId }) else { return }
        items[i].progress.append(ProgressStep(title: t))
        items[i].updatedAt = Date()
        save()
    }

    /// 将标签规则应用到全部待办，只补标签（不删除手动标签）。返回被改动的任务数。
    @discardableResult
    func applyTagRules(_ rules: [TagRule]) -> Int {
        var count = 0
        for i in items.indices {
            let names = qtAutoTagNames(title: items[i].title, progress: items[i].progress, rules: rules)
            let missing = names.filter { !items[i].tags.contains($0) }
            if !missing.isEmpty {
                items[i].tags.append(contentsOf: missing)
                items[i].updatedAt = Date()
                count += 1
            }
        }
        if count > 0 { save() }
        return count
    }
    func mergeRemote(_ remote: [TodoItem]) -> Bool {
        var changed = false
        for r in remote {
            if let i = items.firstIndex(where: { $0.id == r.id }) {
                if r.updatedAt >= items[i].updatedAt && r != items[i] { items[i] = r; changed = true }
            } else { items.append(r); changed = true }
        }
        if changed { save() }
        return changed
    }
    func removeStep(_ itemId: UUID, stepId: UUID) {
        guard let i = items.firstIndex(where: { $0.id == itemId }) else { return }
        items[i].progress.removeAll { $0.id == stepId }
        items[i].updatedAt = Date()
        save()
    }
    func archive(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }), !items[i].archived else { return }
        items[i].archived = true
        items[i].archivedAt = Date()
        items[i].updatedAt = Date()
        save()
    }
    func unarchive(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].archived = false
        items[i].archivedAt = nil
        items[i].updatedAt = Date()
        save()
    }
    func archiveDone() {
        var changed = false
        for i in items.indices where items[i].done && !items[i].archived {
            items[i].archived = true; items[i].archivedAt = Date(); items[i].updatedAt = Date(); changed = true
        }
        if changed { save() }
    }
    func clearDone() { items.removeAll { $0.done }; save() }
    func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([TodoItem].self, from: data) else { return }
        items = decoded
    }
    func save() {
        if Self.suppressSave { return }
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(items) {
            do {
                try data.write(to: fileURL, options: .atomic)
                NotificationCenter.default.post(name: .quickTodoStoreChanged, object: nil)
            } catch {}
        }
    }
}

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// 标题标签：自己消费鼠标事件——轻点=编辑，拖动=移窗，避免与窗口背景拖动冲突
final class TitleLabel: NSTextField {
    var editId = ""
    var onClick: ((String) -> Void)?
    private var downPoint: NSPoint?
    private var dragged = false

    /// 非编辑态标签默认会被 NSWindow 当作可拖背景（mouseDownCanMoveWindow == true），
    /// 点击在到达 mouseDown 前就被拖窗逻辑吃掉。这里必须明确说「这个视图自己处理点击」。
    override var mouseDownCanMoveWindow: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        applyLabelStyle()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        applyLabelStyle()
    }

    /// 必须保持纯文本标签的样式：NSTextField() 默认是带边框、可编辑的输入框，
    /// 其 cell 只留 ~11pt 文本高度，12pt 字会被拦腰裁掉。
    private func applyLabelStyle() {
        isBezeled = false
        isBordered = false
        isEditable = false
        isSelectable = false
        drawsBackground = false
        backgroundColor = .clear
        focusRingType = .none
        alignment = .left
        lineBreakMode = .byWordWrapping
        maximumNumberOfLines = 0
        usesSingleLineMode = false
        cell?.wraps = true
        cell?.isScrollable = false
        cell?.truncatesLastVisibleLine = false
    }

    func pointerDown(_ p: NSPoint) {
        downPoint = p
        dragged = false
    }

    func pointerMoved(_ loc: NSPoint, dragWindow: NSWindow?) {
        guard let p = downPoint else { return }
        if !dragged, hypot(loc.x - p.x, loc.y - p.y) > 4 {
            dragged = true
            if let w = dragWindow, let ev = currentDragEvent { w.performDrag(with: ev) }
        }
    }

    func pointerUp() {
        if !dragged { onClick?(editId) }
        downPoint = nil
    }

    private var currentDragEvent: NSEvent?

    override func mouseDown(with event: NSEvent) {
        currentDragEvent = event
        pointerDown(convert(event.locationInWindow, from: nil))
    }

    override func mouseDragged(with event: NSEvent) {
        pointerMoved(convert(event.locationInWindow, from: nil), dragWindow: window)
    }

    override func mouseUp(with event: NSEvent) {
        currentDragEvent = nil
        pointerUp()
    }
}

final class EscTextField: NSTextField {
    var onEscape: (() -> Void)?
    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == "\u{1B}" {
            onEscape?()
            return
        }
        super.keyDown(with: event)
    }
}

// MARK: - AppDelegate

final class AppDelegate: NSObject, NSApplicationDelegate, NSTextFieldDelegate {
    var panel: FloatingPanel!
    var root: RootView!
    private var statusItem: NSStatusItem!
    private var topMenuItem: NSMenuItem!
    private(set) var prefs = Prefs()
    private var settingsView: SettingsView?
    private var settingsShowing = false
    private var settingsReturnFrame = NSRect.zero
    private var themeObserver: NSKeyValueObservation?
    private var draft: (String, Int, Int)?
    private var viewAxis: ViewAxis = .deadline
    private var expandedCompletedTitle: String?
    private var completedFoldInitialized = false
    private var editingId: UUID? = nil
    private var expandedIds: Set<UUID> = []
    private var didPresentUsernameSetup = false
    private var statusPopupActive = false
    private var statusPopupGeneration = 0
    private var statusPopupAnimTimer: Timer?
    private var statusPopupHost: StatusPopupHostView?
    private var statusMenu: NSMenu?
    private var statusPopupAnchorX: CGFloat?
    private var showPanelItem: NSMenuItem?
    private var didFinishLaunching = false
    private var pendingShareURLs: [URL] = []
    private var inboxItems: [InboxItem] = []
    private var updateCheckTimer: Timer?
    private var updateProgressAlert: NSAlert?
    private var updateInstallStarted = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        debugSetup()
        if prefs.floatingWindow { panel.orderFront(nil) }
        presentUsernameSetupIfNeeded()
        if prefs.floatingWindow { root.refreshHoverState() }
        didFinishLaunching = true
        processPendingShareURLs()
        scheduleUpdateChecks()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let incoming = urls.filter { $0.scheme?.lowercased() == "quicktodo" }
        guard !incoming.isEmpty else { return }
        pendingShareURLs.append(contentsOf: incoming)
        if didFinishLaunching { processPendingShareURLs() }
    }

    private func processPendingShareURLs() {
        guard didFinishLaunching, !pendingShareURLs.isEmpty else { return }
        let urls = pendingShareURLs
        pendingShareURLs.removeAll()
        for url in urls { handleShareImportURL(url) }
    }

    private func handleShareImportURL(_ url: URL) {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              comps.host?.lowercased() == "import",
              let raw = comps.queryItems?.first(where: { $0.name == "link" })?.value,
              let link = URL(string: raw), link.host != nil else {
            showShareAlert(title: "无法导入分享", message: "链接格式无法识别"); return
        }
        NSApp.activate(ignoringOtherApps: true)
        SyncManager.shared.importShareLink(link) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let payload):
                self.applyImportedShare(payload)
                let msg = self.importedShareMessage(payload)
                self.showShareAlert(title: msg.title, message: msg.message)
            case .failure(let error):
                showShareAlert(title: "导入失败", message: error.message)
            }
        }
    }

    /// 首次启动（尚未填写用户名）时要求输入用户名，之后所有设备用同一个用户名同步。
    private func presentUsernameSetupIfNeeded() {
        guard prefs.syncUser.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !didPresentUsernameSetup else { return }
        didPresentUsernameSetup = true
        var note = "请输入一个用户名。其它设备填写相同的用户名，就能同步同一份待办。"
        while true {
            let alert = NSAlert()
            alert.messageText = "欢迎使用 QuickTodo"
            alert.informativeText = note + "\n\n同步地址默认：" + Prefs.defaultSyncURL + "\n稍后可在「设置 → 同步」修改。"
            alert.alertStyle = .informational
            alert.window.title = "QuickTodo 初始设置"
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 26))
            field.placeholderString = "输入用户名"
            field.stringValue = prefs.syncUser
            alert.accessoryView = field
            alert.addButton(withTitle: "开始使用")
            alert.addButton(withTitle: "退出")
            NSApp.activate(ignoringOtherApps: true)
            alert.window.initialFirstResponder = field
            let response = alert.runModal()
            if response != .alertFirstButtonReturn {
                NSApp.terminate(nil)
                return
            }
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty {
                note = "用户名不能为空，请输入后再开始。"
                continue
            }
            var p = prefs
            p.syncUser = name
            if p.syncURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                p.syncURL = Prefs.defaultSyncURL
            }
            applyPreferences(p)
            return
        }
    }

    private var mainMenuInstalled = false

    /// macOS 的 ⌘C/⌘V/⌘A 等标准编辑快捷键依赖主菜单中的 Edit 菜单项。
    private func installMainMenu() {
        guard !mainMenuInstalled, NSApp.mainMenu == nil else { return }
        mainMenuInstalled = true
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出快速待办", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redo)
        edit.addItem(.separator())
        edit.addItem(withTitle: "剪切", action: Selector(("cut:")), keyEquivalent: "x")
        edit.addItem(withTitle: "拷贝", action: Selector(("copy:")), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: Selector(("paste:")), keyEquivalent: "v")
        edit.addItem(withTitle: "删除", action: Selector(("delete:")), keyEquivalent: "")
        edit.addItem(withTitle: "全选", action: Selector(("selectAll:")), keyEquivalent: "a")
        editItem.submenu = edit
        NSApp.mainMenu = main
    }

    func debugSetup() {
        NSApp.setActivationPolicy(.accessory)
        installMainMenu()
        viewAxis = ViewAxis(rawValue: UserDefaults.standard.integer(forKey: "viewAxis")) ?? .deadline
        if !Store.suppressSave { prefs = Prefs.load() }
        buildPanel()
        if !Store.suppressSave { buildStatusItem() }
        NotificationCenter.default.addObserver(forName: .quickTodoRemoteMerged, object: nil, queue: .main) { [weak self] _ in
            self?.rebuild(syncAfter: false)
        }
        SyncManager.shared.onRemoteTagRules = { [weak self] rules, at in
            guard let self else { return }
            if at > self.prefs.tagRulesUpdatedAt {
                var next = self.prefs
                next.tagRules = rules
                next.tagRulesUpdatedAt = at
                self.applyPreferences(next)
                self.settingsView?.sync(next)
                if Store.shared.applyTagRules(rules) > 0 { self.rebuild(syncAfter: true) }
            } else if self.prefs.tagRulesUpdatedAt > at {
                SyncManager.shared.pushTagRules(self.prefs.tagRules, updatedAt: self.prefs.tagRulesUpdatedAt)
            }
        }
        SyncManager.shared.onRemoteInbox = { [weak self] items in
            guard let self else { return }
            self.inboxItems = items
            self.updateInboxBadge()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.hideStatusPopup(animated: true)
        }
        applyPreferences(prefs, initial: true)
        themeObserver = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.prefs.theme == 0 else { return }
                self.applyPreferences(self.prefs)
                self.settingsView?.sync(self.prefs)
            }
        }
        if let screen = NSScreen.main {
            let vf = screen.visibleFrame
            var f = panel.frame
            f.origin = NSPoint(x: vf.maxX - f.width - 16, y: vf.maxY - f.height - 4)
            panel.setFrame(f, display: false)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func buildPanel() {
        let panel = FloatingPanel(
            contentRect: NSRect(origin: .zero, size: prefs.dimensions),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.title = "快速待办"
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        let root = RootView(frame: NSRect(origin: .zero, size: prefs.dimensions))
        root.titleField.target = self
        root.titleField.action = #selector(addTodo)
        root.titleField.delegate = self
        root.titleField.onEscape = { [weak self] in self?.cancelEditing() }
        root.deadlinePicker.target = self
        root.submit.target = self
        root.submit.action = #selector(addTodo)
        root.cancel.target = self
        root.cancel.action = #selector(cancelEditing)
        root.settingsBtn.target = self
        root.settingsBtn.action = #selector(showSettings)
        root.pinBtn.target = self
        root.pinBtn.action = #selector(toggleTop)
        root.inboxBtn.target = self
        root.inboxBtn.action = #selector(showInbox)
        root.viewSeg.target = self
        root.viewSeg.action = #selector(viewChanged)
        root.clearBtn.target = self
        root.clearBtn.action = #selector(clearDone)
        panel.contentView = root
        self.panel = panel
        self.root = root
    }

    func applyPreferences(_ p: Prefs, initial: Bool = false) {
        let old = prefs
        prefs = p
        if !Store.suppressSave && (old != p || initial) { p.save() }
        panel.appearance = p.appearance
        panel.level = p.top ? .floating : .normal
        topMenuItem?.state = p.top ? .on : .off
        settingsView?.appearance = p.appearance
        root.prefs = p
        root.doc.prefs = p
        statusPopupHost?.refreshAppearance()
        showPanelItem?.isHidden = !p.floatingWindow
        SyncManager.shared.configure(p)
        if old.tagRules != p.tagRules || old.tagRulesUpdatedAt != p.tagRulesUpdatedAt {
            SyncManager.shared.pushTagRules(p.tagRules, updatedAt: p.tagRulesUpdatedAt)
        }
        if editingId == nil && root.titleField.stringValue.isEmpty {
            if initial || old.importance != p.importance { root.impSeg.selectedSegment = p.importance }
            if initial || old.deadline != p.deadline { root.dlSeg.selectedSegment = p.deadline }
        }
        root.syncPresentation()
        // 设置页就嵌在同一个窗口里；在设置页中切换「启用浮窗」时先不隐藏窗口，
        // 等点「返回」回到待办后再按设置执行。
        if !settingsShowing {
            if !p.floatingWindow {
                // 只在「浮窗从启用切到关闭」时隐藏；在图标弹窗里点图钉等改偏好时不能把弹窗顺手关掉。
                if old.floatingWindow {
                    hideStatusPopup()
                    panel.orderOut(nil)
                }
            } else if !initial && !old.floatingWindow {
                hideStatusPopup()
                panel.orderFront(nil)
                root.refreshHoverState()
            }
        }
        var withoutOpacity = old
        withoutOpacity.opacity = p.opacity
        if initial || withoutOpacity != p || old == p { rebuild() }
    }

    /// 设置 / 部署指南的内容切换。弹窗模式下继续复用带箭头的 StatusPopupHostView。
    private func presentSettingsContent(_ view: NSView) {
        if prefs.floatingWindow {
            if panel.contentView !== view { panel.contentView = view }
            return
        }
        let host: StatusPopupHostView
        if let existing = panel.contentView as? StatusPopupHostView, existing.rootView === root {
            host = existing
        } else if let existing = statusPopupHost, existing.rootView === root {
            host = existing
        } else {
            host = StatusPopupHostView(root: root)
            statusPopupHost = host
        }
        host.setContent(view)
        if panel.contentView !== host { panel.contentView = host }
        host.layoutSubtreeIfNeeded()
    }

    @objc private func showSettings() {
        hideStatusPopup()
        SyncManager.shared.requestSync()
        if settingsView == nil {
            let v = SettingsView(prefs: prefs,
                                 onChange: { [weak self] in self?.applyPreferences($0) },
                                 onClose: { [weak self] in self?.closeSettings() },
                                 onShowGuide: { [weak self] in self?.showServerGuide() },
                                 onCheckUpdate: { [weak self] in self?.checkForUpdates(manual: true) })
            settingsView = v
        }
        if settingsShowing {
            // Defensive: setting flag is true but content was replaced (e.g. from guide or popup).
            if panel.contentView !== settingsView {
                panel.title = "QuickTodo 设置"
                if let settingsView { presentSettingsContent(settingsView) }
            }
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            return
        }
        settingsShowing = true
        settingsReturnFrame = panel.frame
        settingsView?.appearance = prefs.appearance
        settingsView?.sync(prefs)
        panel.title = "QuickTodo 设置"
        if let settingsView { presentSettingsContent(settingsView) }
        let size = NSSize(width: 420, height: 540 + (prefs.floatingWindow ? 0 : qtStatusArrowHeight))
        let old = settingsReturnFrame
        var f = NSRect(x: old.maxX - size.width, y: old.maxY - size.height, width: size.width, height: size.height)
        if let screen = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
            f.origin.x = max(screen.minX, min(f.minX, screen.maxX - size.width))
            f.origin.y = max(screen.minY, min(f.minY, screen.maxY - size.height))
        }
        panel.setFrame(f, display: true)
        panel.contentView?.layoutSubtreeIfNeeded()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    /// 关闭主窗口里的设置页，恢复到待办界面。
    private func closeSettings() {
        guard settingsShowing else { return }
        settingsShowing = false
        panel.title = "快速待办"
        presentSettingsContent(root)
        if settingsReturnFrame != .zero {
            panel.setFrame(settingsReturnFrame, display: false)
            settingsReturnFrame = .zero
        }
        root.syncPresentation()
        root.needsLayout = true
        root.layoutSubtreeIfNeeded()
        if prefs.floatingWindow {
            panel.orderFront(nil)
            root.refreshHoverState()
        } else {
            // 关闭浮窗时，设置是从图标弹窗里打开的：回到待办页面，但不要重新播放打开动画。
            toggleStatusPopup(animated: false)
        }
    }

    /// 部署指南同样在主窗口里显示，不再开新窗口。
    private func showServerGuide() {
        guard settingsShowing else { return }
        let guide = ServerGuideView(onClose: { [weak self] in self?.returnToSettings() })
        guide.frame = NSRect(x: 0, y: 0, width: 420, height: 540)
        presentSettingsContent(guide)
        panel.makeKeyAndOrderFront(nil)
    }

    private func returnToSettings() {
        guard settingsShowing, let settingsView else { return }
        settingsView.sync(prefs)
        presentSettingsContent(settingsView)
        panel.makeKeyAndOrderFront(nil)
    }

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "快速待办")
        }
        let menu = NSMenu()
        let showItem = NSMenuItem(title: "显示/隐藏浮窗", action: #selector(togglePanel), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)
        showPanelItem = showItem
        let settings = NSMenuItem(title: "设置…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let syncItem = NSMenuItem(title: "立即同步", action: #selector(syncNowAction), keyEquivalent: "")
        syncItem.target = self
        menu.addItem(syncItem)
        topMenuItem = NSMenuItem(title: "总在最前", action: #selector(toggleTop), keyEquivalent: "")
        topMenuItem.target = self
        topMenuItem.state = .on
        menu.addItem(topMenuItem)
        menu.addItem(.separator())
        let clearItem = NSMenuItem(title: "清除已完成", action: #selector(clearDone), keyEquivalent: "")
        clearItem.target = self
        menu.addItem(clearItem)
        let updateItem = NSMenuItem(title: "检查更新…", action: #selector(checkForUpdatesAction), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "退出快速待办", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        statusMenu = menu
        statusItem = item
        if let button = item.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let rightClick = event?.type == .rightMouseUp
            || (event?.modifierFlags.contains(.control) ?? false)
        if !prefs.floatingWindow && !rightClick {
            statusPopupAnchorX = NSEvent.mouseLocation.x
            toggleStatusPopup()
            return
        }
        guard let menu = statusMenu else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    /// 关闭浮窗后，点击菜单栏图标从其下方弹出完整待办窗口。
    @objc func toggleStatusPopup() { toggleStatusPopup(animated: true) }

    func toggleStatusPopup(animated: Bool) {
        guard !prefs.floatingWindow else { return }
        if settingsShowing {
            // 设置页显示时点菜单栏图标：先真正退出设置状态，再打开待办弹窗。
            if statusPopupActive { hideStatusPopup() }
            closeSettings()
            return
        }
        if statusPopupActive { hideStatusPopup(animated: true); return }
        guard let button = statusItem?.button, let buttonWindow = button.window else { return }
        statusPopupActive = true
        statusPopupGeneration += 1
        statusPopupAnimTimer?.invalidate()
        statusPopupAnimTimer = nil
        root.setTemporaryVisible(true)
        let host: StatusPopupHostView
        if let existing = panel.contentView as? StatusPopupHostView, existing.rootView === root {
            host = existing
        } else {
            host = StatusPopupHostView(root: root)
            panel.contentView = host
            statusPopupHost = host
        }
        host.layoutSubtreeIfNeeded()
        panel.level = .floating
        let size = NSSize(width: prefs.dimensions.width, height: prefs.dimensions.height + qtStatusArrowHeight)
        let buttonFrame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        var target = panel.frame
        if let screen = buttonWindow.screen ?? NSScreen.main {
            let vf = screen.visibleFrame
            let onMenuBar = buttonFrame.width > 1 && buttonFrame.minY >= screen.frame.maxY - 120
            if onMenuBar { statusPopupAnchorX = buttonFrame.midX }
            let anchorX = onMenuBar ? buttonFrame.midX : (statusPopupAnchorX ?? NSEvent.mouseLocation.x)
            statusPopupAnchorX = anchorX
            let top = onMenuBar ? buttonFrame.minY : vf.maxY - 4
            let x = min(max(anchorX - size.width / 2, vf.minX + 8), vf.maxX - size.width - 8)
            let y = max(top - size.height - 6, vf.minY + 8)
            target = NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
        }
        panel.setFrame(target, display: false)
        NSApp.activate(ignoringOtherApps: true)
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.alphaValue = 1
        if reduce || !animated {
            host.resetScaleAnimation()
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.makeKeyAndOrderFront(nil)
            host.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
            host.beginOpenAnimation()
        }
        root.refreshHoverState()
        SyncManager.shared.requestSync()
    }

    private func hideStatusPopup(animated: Bool = false) {
        guard statusPopupActive else { return }
        statusPopupActive = false
        statusPopupGeneration += 1
        let generation = statusPopupGeneration
        statusPopupAnimTimer?.invalidate()
        statusPopupAnimTimer = nil
        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && panel.isVisible,
           let host = panel.contentView as? StatusPopupHostView {
            let duration = host.beginCloseAnimation()
            let timer = Timer(timeInterval: duration + 0.01, repeats: false) { [weak self] _ in
                guard let self, self.statusPopupGeneration == generation else { return }
                self.statusPopupAnimTimer = nil
                self.finishStatusPopupHide()
            }
            statusPopupAnimTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        } else {
            finishStatusPopupHide()
        }
    }

    private func finishStatusPopupHide() {
        (panel.contentView as? StatusPopupHostView)?.resetScaleAnimation()
        root.setTemporaryVisible(false)
        panel.alphaValue = 1
        panel.orderOut(nil)
    }

    @objc private func addTodo() {
        let raw = root.titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = qtParseTags(raw)
        guard !parsed.title.isEmpty else { return }
        if let id = editingId {
            Store.shared.update(id, title: parsed.title,
                                importance: Importance(rawValue: root.impSeg.selectedSegment) ?? .medium,
                                deadline: root.hasDate.state == .on ? Calendar.current.startOfDay(for: root.deadlinePicker.dateValue) : nil,
                                tags: parsed.tags)
            Store.shared.applyTagRules(prefs.tagRules)
            exitEditing()
            return
        }
        let item = TodoItem(title: parsed.title, deadline: selectedDeadline, importance: currentImportance, tags: parsed.tags)
        Store.shared.add(item)
        Store.shared.applyTagRules(prefs.tagRules)
        root.titleField.stringValue = ""
        root.impSeg.selectedSegment = prefs.importance
        root.dlSeg.selectedSegment = prefs.deadline
        rebuild()
    }

    @objc private func beginEditing(_ idStr: String) {
        guard let uuid = UUID(uuidString: idStr) else { return }
        guard let item = Store.shared.items.first(where: { $0.id == uuid }) else { return }
        if editingId == nil { draft = (root.titleField.stringValue, root.impSeg.selectedSegment, root.dlSeg.selectedSegment) }
        root.hasDate.state = item.deadline == nil ? .off : .on
        editingId = uuid
        root.titleField.stringValue = qtTitleWithTags(item)
        root.titleField.placeholderString = "回车保存修改 · Esc 取消"
        root.impSeg.selectedSegment = item.importance.rawValue
        root.deadlinePicker.dateValue = item.deadline ?? Calendar.current.startOfDay(for: Date())
        root.setComposerEditing(true)
        // 若输入框已在编辑中，再 makeFirstResponder 会先触发 textDidEndEditing，
        // 使它的 action(addTodo) 立刻把刚进入的编辑态又保存并退出。
        if root.titleField.currentEditor() == nil {
            root.titleField.window?.makeFirstResponder(root.titleField)
        }
        rebuild()
    }

    /// 编辑时键盘事件由 window 的 field editor(NSTextView) 接收，Esc 不会走 EscTextField.keyDown；
    /// 必须在文字编辑委托里拦截 cancelOperation 才会取消编辑。
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelEditing()
            return true
        }
        return false
    }
    @objc private func cancelEditing() {
        if editingId != nil { exitEditing() } else { root.titleField.stringValue = "" }
    }

    private func exitEditing() {
        editingId = nil
        root.titleField.stringValue = draft?.0 ?? ""
        root.impSeg.selectedSegment = draft?.1 ?? prefs.importance
        root.dlSeg.selectedSegment = draft?.2 ?? prefs.deadline
        draft = nil
        root.titleField.placeholderString = "添加待办，按回车保存"
        root.setComposerEditing(false)
        rebuild()
    }

    private func toggleExpanded(_ idStr: String) {
        guard let id = UUID(uuidString: idStr) else { return }
        if expandedIds.contains(id) { expandedIds.removeAll() } else { expandedIds = [id] }
        rebuild()
    }

    private func stepIdentifier(_ raw: String?) -> (UUID, UUID)? {
        guard let parts = raw?.split(separator: "|").map(String.init), parts.count == 3,
              let task = UUID(uuidString: parts[1]), let step = UUID(uuidString: parts[2]) else { return nil }
        return (task, step)
    }

    @objc private func toggleStep(_ sender: NSButton) {
        guard let (task, step) = stepIdentifier(sender.identifier?.rawValue) else { return }
        Store.shared.toggleStep(task, stepId: step)
        rebuild()
    }

    @objc private func addStep(_ sender: NSTextField) {
        let parts = sender.identifier?.rawValue.split(separator: "|").map(String.init) ?? []
        guard parts.count == 2, let task = UUID(uuidString: parts[1]) else { return }
        Store.shared.addStep(task, title: sender.stringValue)
        Store.shared.applyTagRules(prefs.tagRules)
        rebuild()
    }

    @objc private func deleteStep(_ sender: NSButton) {
        guard let (task, step) = stepIdentifier(sender.identifier?.rawValue) else { return }
        Store.shared.removeStep(task, stepId: step)
        rebuild()
    }

    @objc private func toggleDone(_ sender: NSButton) {
        guard let idStr = sender.identifier?.rawValue,
              let uuid = UUID(uuidString: idStr) else { return }
        Store.shared.toggleDone(uuid)
        rebuild()
    }

    private func scheduleUpdateChecks() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.checkForUpdates(manual: false) }
        let timer = Timer(timeInterval: 6 * 60 * 60, repeats: true) { [weak self] _ in self?.checkForUpdates(manual: false) }
        RunLoop.main.add(timer, forMode: .common)
        updateCheckTimer = timer
    }

    @objc private func checkForUpdatesAction() { checkForUpdates(manual: true) }

    private func checkForUpdates(manual: Bool) {
        UpdateManager.shared.check(baseURL: prefs.syncURL) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let info):
                if AppVersion.isNewer(info.version, than: AppVersion.current) {
                    let skipped = UserDefaults.standard.string(forKey: "skippedUpdateVersion")
                    if manual || skipped != info.version { self.promptForUpdate(info) }
                } else if manual {
                    self.showShareAlert(title: "已是最新版本", message: "当前版本 v" + AppVersion.current)
                }
            case .failure(let error):
                if manual { self.showShareAlert(title: "检查更新失败", message: error.localizedDescription) }
            }
        }
    }

    private func promptForUpdate(_ info: UpdateInfo) {
        let alert = NSAlert()
        alert.messageText = "发现新版本 v" + info.version
        var detail = "当前版本 v" + AppVersion.current
        if let notes = info.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            detail += "\n\n" + notes
        }
        alert.informativeText = detail
        alert.addButton(withTitle: "一键更新")
        alert.addButton(withTitle: "稍后")
        let handle: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self else { return }
            if response == .alertFirstButtonReturn { self.startUpdate(info) }
            else { UserDefaults.standard.set(info.version, forKey: "skippedUpdateVersion") }
        }
        if let panel, panel.isVisible { alert.beginSheetModal(for: panel, completionHandler: handle) }
        else { handle(alert.runModal()) }
    }

    private func startUpdate(_ info: UpdateInfo) {
        guard !updateInstallStarted else { return }
        let alert = NSAlert()
        alert.messageText = "正在下载新版本 v" + info.version + "…"
        alert.informativeText = "下载并校验完成后会自动重启应用。"
        alert.addButton(withTitle: "好")
        updateProgressAlert = alert
        if let panel, panel.isVisible { alert.beginSheetModal(for: panel) }
        UpdateManager.shared.download(info, baseURL: prefs.syncURL) { [weak self] result in
            guard let self else { return }
            if let window = self.updateProgressAlert?.window, let parent = window.sheetParent {
                parent.endSheet(window)
            }
            self.updateProgressAlert = nil
            switch result {
            case .success(let newApp):
                self.updateInstallStarted = true
                self.installUpdate(from: newApp)
            case .failure(let error):
                self.showShareAlert(title: "更新失败", message: error.localizedDescription)
            }
        }
    }

    private func installUpdate(from newApp: URL) {
        let destination = Bundle.main.bundleURL
        guard destination.pathExtension == "app" else {
            showShareAlert(title: "更新失败", message: "当前不是从 QuickTodo.app 运行，无法自动替换。")
            return
        }
        let script = UpdateManager.makeInstallScript(destination: destination, newApp: newApp, pid: ProcessInfo.processInfo.processIdentifier)
        let scriptURL = newApp.deletingLastPathComponent().appendingPathComponent("install-update.sh")
        do {
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = [scriptURL.path]
            p.standardInput = FileHandle.nullDevice
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try p.run()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) }
        } catch {
            showShareAlert(title: "更新失败", message: "无法启动更新安装程序：" + error.localizedDescription)
        }
    }

    @objc private func showMoreMenu(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue,
              raw.hasPrefix("more-"),
              let menu = rowMenu(for: String(raw.dropFirst(5))) else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: sender.bounds.width - 6, y: sender.bounds.height + 4), in: sender)
    }

    func rowMenu(for idStr: String) -> NSMenu? {
        guard let uuid = UUID(uuidString: idStr),
              let item = Store.shared.items.first(where: { $0.id == uuid }) else { return nil }
        let menu = NSMenu()
        let edit = NSMenuItem(title: "编辑", action: #selector(editFromRowMenu(_:)), keyEquivalent: "")
        edit.target = self
        edit.representedObject = idStr
        edit.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: nil)
        menu.addItem(edit)
        let share = NSMenuItem(title: "分享链接", action: #selector(shareFromRowMenu(_:)), keyEquivalent: "")
        share.target = self
        share.representedObject = idStr
        share.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: nil)
        menu.addItem(share)
        let archive = NSMenuItem(title: item.archived ? "恢复" : "归档", action: #selector(archiveFromRowMenu(_:)), keyEquivalent: "")
        archive.target = self
        archive.representedObject = idStr
        archive.image = NSImage(systemSymbolName: item.archived ? "arrow.uturn.backward.circle" : "archivebox", accessibilityDescription: nil)
        menu.addItem(archive)
        return menu
    }

    @objc private func editFromRowMenu(_ sender: NSMenuItem) {
        if let idStr = sender.representedObject as? String { beginEditing(idStr) }
    }

    @objc private func shareFromRowMenu(_ sender: NSMenuItem) {
        guard let idStr = sender.representedObject as? String,
              let uuid = UUID(uuidString: idStr) else { return }
        shareTask(uuid)
    }

    @objc private func archiveFromRowMenu(_ sender: NSMenuItem) {
        guard let idStr = sender.representedObject as? String,
              let uuid = UUID(uuidString: idStr) else { return }
        toggleArchiveTask(uuid)
    }

    private func shareTask(_ uuid: UUID) {
        guard let item = Store.shared.items.first(where: { $0.id == uuid }) else { return }
        SyncManager.shared.createShareLink(for: item) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let link):
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(link, forType: .string)
                self.showShareSuccess(link: link, summary: "1 条待办")
            case .failure(let error):
                self.showShareAlert(title: "无法生成分享链接", message: error.message)
            }
        }
    }

    private func shareTag(_ tag: String) {
        let items = AppDelegate.sort(Store.shared.items.filter { !$0.archived && !$0.done && $0.tags.contains(tag) }, mode: .tag)
        guard !items.isEmpty else {
            showShareAlert(title: "无法分享标签", message: "这个标签下没有未完成待办。")
            return
        }
        SyncManager.shared.createShareLink(tag: tag, items: items) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let link):
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(link, forType: .string)
                self.showShareSuccess(link: link, summary: "标签 #" + tag + " · 共 " + String(items.count) + " 条待办")
            case .failure(let error):
                self.showShareAlert(title: "无法生成标签分享", message: error.message)
            }
        }
    }

    private func showShareSuccess(link: String, summary: String) {
        let alert = NSAlert()
        alert.messageText = "只读分享链接已复制"
        alert.informativeText = summary + " · 7 天内有效：\n" + link + "\n\n也可以直接发送给 QuickTodo 好友，对方在「收件箱」里就能收到。"
        alert.addButton(withTitle: "发送给好友…")
        alert.addButton(withTitle: "打开链接")
        alert.addButton(withTitle: "好")
        let handle: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self else { return }
            if response == .alertFirstButtonReturn { self.promptDirectShare(link: link, summary: summary) }
            else if response == .alertSecondButtonReturn, let url = URL(string: link) { NSWorkspace.shared.open(url) }
        }
        if let panel, panel.isVisible { alert.beginSheetModal(for: panel, completionHandler: handle) }
        else { handle(alert.runModal()) }
    }

    private func promptDirectShare(link: String, summary: String) {
        guard let comps = URLComponents(string: link),
              let token = comps.path.components(separatedBy: "/").last, !token.isEmpty else {
            showShareAlert(title: "无法发送", message: "分享链接格式无法识别。"); return
        }
        let alert = NSAlert()
        alert.messageText = "发送给 QuickTodo 用户"
        alert.informativeText = "选择已保存好友，或输入对方的 QuickTodo 用户名。对方下次同步后会在「收件箱」看到这条分享（" + summary + "）。"
        alert.addButton(withTitle: "发送")
        alert.addButton(withTitle: "取消")
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 84))
        let combo = NSComboBox(frame: NSRect(x: 0, y: 48, width: 360, height: 26))
        combo.addItems(withObjectValues: prefs.shareFriends)
        combo.placeholderString = "对方的 QuickTodo 用户名"
        let save = NSButton(checkboxWithTitle: "保存为好友，下次可直接选择", target: nil, action: nil)
        save.state = .on
        save.frame = NSRect(x: 0, y: 10, width: 300, height: 20)
        box.addSubview(combo); box.addSubview(save)
        alert.accessoryView = box
        alert.window.initialFirstResponder = combo
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() != .alertFirstButtonReturn { return }
        var name = combo.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix("@") { name = String(name.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines) }
        if name.isEmpty { showShareAlert(title: "无法发送", message: "请输入对方用户名。"); return }
        if name == prefs.syncUser.trimmingCharacters(in: .whitespacesAndNewlines) { showShareAlert(title: "无法发送", message: "不能发给自己。"); return }
        let keep = save.state == .on
        SyncManager.shared.deliverShare(token: token, to: name) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let already):
                if keep { self.rememberShareFriend(name) }
                self.showShareAlert(title: "已发送给 @" + name, message: already ? "对方的收件箱里已经有这条分享了。" : "对方下次同步后会在「收件箱」看到这条分享。")
            case .failure(let error):
                self.showShareAlert(title: "发送失败", message: error.message)
            }
        }
    }

    private func rememberShareFriend(_ raw: String) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if !prefs.shareFriends.contains(name) { prefs.shareFriends.append(name) }
        if prefs.shareFriends.count > 30 { prefs.shareFriends = Array(prefs.shareFriends.suffix(30)) }
        prefs.save()
    }

    private func updateInboxBadge() {
        guard let root else { return }
        let n = inboxItems.count
        root.inboxBtn.title = n > 0 ? "收件箱 " + String(n) : "收件箱"
        root.inboxBtn.toolTip = n > 0 ? "收件箱 · " + String(n) + " 条待处理" : "收件箱"
    }

    @objc private func showInbox() {
        SyncManager.shared.loadInbox { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let items):
                self.inboxItems = items
                self.updateInboxBadge()
                self.presentInbox(items)
            case .failure(let error):
                self.showShareAlert(title: "无法读取收件箱", message: error.message)
            }
        }
    }

    private func inboxTitle(for item: InboxItem) -> String {
        let from = item.from.isEmpty ? "好友" : "@" + item.from
        if item.kind == "tag" { return "来自 " + from + " · 标签 #" + item.tag + " · " + String(item.count) + " 条" }
        return "来自 " + from + " · " + (item.title.isEmpty ? "一份分享" : item.title)
    }

    private func presentInbox(_ items: [InboxItem]) {
        guard !items.isEmpty else {
            showShareAlert(title: "收件箱", message: "暂时没有收到分享。别人直接发给你后会出现在这里。")
            return
        }
        let alert = NSAlert()
        alert.messageText = "收到的分享"
        alert.informativeText = "共 " + String(items.count) + " 条待处理。选择一条，然后点「导入所选」；「忽略所选」只移除这条收件箱记录。"
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 36))
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 4, width: 360, height: 26), pullsDown: false)
        for item in items { popup.addItem(withTitle: inboxTitle(for: item)) }
        box.addSubview(popup)
        alert.accessoryView = box
        alert.addButton(withTitle: "导入所选")
        alert.addButton(withTitle: "忽略所选")
        alert.addButton(withTitle: "关闭")
        alert.window.initialFirstResponder = popup
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        let index = max(0, min(popup.indexOfSelectedItem, items.count - 1))
        let item = items[index]
        if response == .alertFirstButtonReturn { importInboxItem(item) }
        else if response == .alertSecondButtonReturn { dismissInboxItem(item) }
    }

    private func importInboxItem(_ item: InboxItem) {
        guard let link = SyncManager.shared.shareWebURL(for: item.token) else {
            showShareAlert(title: "导入失败", message: "分享链接格式无效。"); return
        }
        SyncManager.shared.importShareLink(link) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let payload):
                self.applyImportedShare(payload)
                SyncManager.shared.dismissInbox(item.id) { [weak self] dismissed in
                    guard let self else { return }
                    switch dismissed {
                    case .success(let left):
                        self.inboxItems = left
                        self.updateInboxBadge()
                        let msg = self.importedShareMessage(payload)
                        self.showShareAlert(title: msg.title, message: msg.message + " 已从收件箱移除。")
                    case .failure(let error):
                        let msg = self.importedShareMessage(payload)
                        self.showShareAlert(title: msg.title, message: msg.message + " 但未能从收件箱移除：" + error.message)
                    }
                }
            case .failure(let error):
                self.showShareAlert(title: "导入失败", message: error.message)
            }
        }
    }

    private func dismissInboxItem(_ item: InboxItem) {
        SyncManager.shared.dismissInbox(item.id) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let left):
                self.inboxItems = left
                self.updateInboxBadge()
                self.showShareAlert(title: "已忽略", message: "已从收件箱移除这份分享。")
            case .failure(let error):
                self.showShareAlert(title: "无法忽略", message: error.message)
            }
        }
    }

    private func importedShareMessage(_ payload: ShareImportResult) -> (title: String, message: String) {
        if let tag = payload.tag {
            return ("已导入标签 #" + tag, "共 " + String(payload.items.count) + " 条待办已添加到 QuickTodo。")
        }
        if let item = payload.items.first { return ("已导入待办", "“" + item.title + "”已添加到 QuickTodo。") }
        return ("已导入", "已添加到 QuickTodo。")
    }

    private func applyImportedShare(_ payload: ShareImportResult) {
        for item in payload.items { Store.shared.add(item) }
        Store.shared.applyTagRules(prefs.tagRules)
        let hasActive = payload.items.contains { !$0.done }
        if hasActive {
            if viewAxis == .completed || viewAxis == .archived { root.viewSeg.selectedSegment = 0; viewChanged(root.viewSeg) }
            else { rebuild() }
        } else {
            if viewAxis != .completed { root.viewSeg.selectedSegment = 3; viewChanged(root.viewSeg) }
            else { rebuild() }
        }
        if prefs.floatingWindow { if !panel.isVisible { panel.orderFront(nil) }; root.refreshHoverState() }
        else if !statusPopupActive { toggleStatusPopup() }
    }

    private func toggleArchiveTask(_ uuid: UUID) {
        if let item = Store.shared.items.first(where: { $0.id == uuid }) {
            if item.archived { Store.shared.unarchive(uuid) } else { Store.shared.archive(uuid) }
        }
        expandedIds.removeAll()
        if editingId == uuid { exitEditing(); return }
        rebuild()
    }

    private func showShareAlert(title: String, message: String, link: URL? = nil) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        if link != nil { alert.addButton(withTitle: "打开链接") }
        alert.addButton(withTitle: "好")
        if let panel, panel.isVisible {
            alert.beginSheetModal(for: panel) { response in
                if let link, response == .alertFirstButtonReturn { NSWorkspace.shared.open(link) }
            }
        } else {
            let response = alert.runModal()
            if let link, response == .alertFirstButtonReturn { NSWorkspace.shared.open(link) }
        }
    }

    @objc private func clearDone() {
        if editingId != nil { exitEditing() }
        Store.shared.archiveDone()
        expandedIds.removeAll()
        rebuild()
    }

    private var currentImportance: Importance {
        Importance(rawValue: root.impSeg.selectedSegment) ?? .medium
    }
    private var selectedDeadline: Date? {
        let cal = Calendar.current, index = root.dlSeg.selectedSegment
        guard (1...3).contains(index) else { return nil }
        return cal.date(byAdding: .day, value: [0,0,1,7][index], to: cal.startOfDay(for: Date()))
    }

    @objc private func viewChanged(_ sender: NSSegmentedControl) {
        let next = ViewAxis(rawValue: sender.selectedSegment) ?? .deadline
        if next == .completed && viewAxis != .completed {
            expandedCompletedTitle = nil
            completedFoldInitialized = false
        }
        viewAxis = next
        if !Store.suppressSave { UserDefaults.standard.set(viewAxis.rawValue, forKey: "viewAxis") }
        rebuild()
    }

    private func toggleCompletedSection(_ title: String) {
        guard viewAxis == .completed else { return }
        // 手风琴：展开某一天时自动收起其它日期；再点当前日期则全部收起。
        expandedCompletedTitle = (expandedCompletedTitle == title) ? nil : title
        rebuild()
    }

    @objc private func togglePanel() {
        if !prefs.floatingWindow {
            toggleStatusPopup()
            return
        }
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            panel.orderFront(nil)
            root.refreshHoverState()
        }
        SyncManager.shared.requestSync()
    }
    @objc private func toggleTop() {
        var next = prefs
        next.top.toggle()
        applyPreferences(next)
        settingsView?.sync(next)
    }

    @objc private func syncNowAction() { SyncManager.shared.syncNow() }

    @objc private func quitApp() { NSApp.terminate(nil) }

    static func sort(_ items: [TodoItem], mode: ViewAxis) -> [TodoItem] {
        if mode == .archived {
            return items.sorted { a, b in
                (a.archivedAt ?? .distantPast) > (b.archivedAt ?? .distantPast)
            }
        }
        if mode == .completed {
            return items.sorted { a, b in
                let x = a.completedAt ?? .distantPast, y = b.completedAt ?? .distantPast
                if x != y { return x > y }
                return a.createdAt > b.createdAt
            }
        }
        return items.sorted { a, b in
            if a.done != b.done { return !a.done }
            switch mode {
            case .created: return a.createdAt > b.createdAt
            case .importance:
                if a.importance != b.importance { return a.importance.rawValue < b.importance.rawValue }
                return before(a, b)
            case .deadline, .tag, .archived: return before(a, b)
            case .completed: return false
            }
        }
    }

    private static func before(_ a: TodoItem, _ b: TodoItem) -> Bool {
        switch (a.deadline, b.deadline) {
        case (nil, nil): return a.importance.rawValue < b.importance.rawValue
        case (nil, _): return false
        case (_, nil): return true
        case (let x?, let y?):
            if x != y { return x < y }
            return a.importance.rawValue < b.importance.rawValue
        }
    }

    func rebuild(syncAfter: Bool = true) {
        let all = Store.shared.items
        if let id = editingId, !all.contains(where: { $0.id == id }) { exitEditing(); return }
        let available = all.filter { viewAxis == .archived ? $0.archived : !$0.archived }
        let items: [TodoItem]
        if viewAxis == .completed {
            // 已完成只在「完成」视图出现（包括已归档的完成项，避免找不到）。
            items = all.filter { $0.done || $0.id == editingId }
        } else {
            // 其它分类（截止/重要/时间/标签/归档）一律不混入已完成。
            items = available.filter { !$0.done || $0.id == editingId }
        }
        root.clearBtn.isEnabled = all.contains { $0.done && !$0.archived }
        let remaining = items.filter { !$0.done }.count
        if viewAxis == .completed { root.countLabel.stringValue = "已完成 \(items.filter { $0.done }.count)" }
        else if viewAxis == .archived { root.countLabel.stringValue = "已归档 \(items.count)" }
        else { root.countLabel.stringValue = "剩余 \(remaining)" }
        root.viewSeg.selectedSegment = viewAxis.rawValue

        let sortedAll = AppDelegate.sort(items, mode: viewAxis)
        var specs: [(String, [TodoItem])] = []
        var collapsedSections: Set<String> = []
        switch viewAxis {
        case .deadline:
            let titles = ["已逾期", "今天", "本周内", "更晚", "无截止"]
            for (i, t) in titles.enumerated() {
                let list = sortedAll.filter { qtBucket($0.deadline) == i }
                if !list.isEmpty { specs.append((t, list)) }
            }
        case .importance:
            for imp in Importance.allCases {
                let list = sortedAll.filter { $0.importance == imp }
                if !list.isEmpty { specs.append((imp.label, list)) }
            }
        case .created:
            if !sortedAll.isEmpty { specs.append(("全部", sortedAll)) }
        case .completed:
            var byDay: [Date: [TodoItem]] = [:]
            var unknown: [TodoItem] = []
            for item in sortedAll {
                if let at = item.completedAt {
                    byDay[Calendar.current.startOfDay(for: at), default: []].append(item)
                } else { unknown.append(item) }
            }
            let today = Calendar.current.startOfDay(for: Date())
            if !completedFoldInitialized {
                completedFoldInitialized = true
                expandedCompletedTitle = byDay[today] == nil ? nil : qtCompletionTitle(today)
            }
            for day in byDay.keys.sorted(by: >) {
                let title = qtCompletionTitle(day)
                specs.append((title, byDay[day]!))
                if expandedCompletedTitle != title { collapsedSections.insert(title) }
            }
            if !unknown.isEmpty {
                let unknownTitle = "未记录完成时间"
                specs.append((unknownTitle, unknown))
                if expandedCompletedTitle != unknownTitle { collapsedSections.insert(unknownTitle) }
            }
        case .archived:
            if !sortedAll.isEmpty { specs.append(("已归档", sortedAll)) }
        case .tag:
            var names = Set<String>()
            for item in sortedAll { names.formUnion(item.tags) }
            for tag in names.sorted() {
                let list = sortedAll.filter { $0.tags.contains(tag) }
                if !list.isEmpty { specs.append(("＃" + tag, list)) }
            }
            let untagged = sortedAll.filter { $0.tags.isEmpty }
            if !untagged.isEmpty { specs.append(("未分类", untagged)) }
        }
        // 透明收起态只保留最近创建的若干条未完成项（条数可在设置里配置）。
        let recentPendingIds = Set(items.filter { !$0.done && !$0.archived }
            .sorted { $0.createdAt > $1.createdAt }
            .prefix(max(0, prefs.collapsedCount)).map { $0.id })
        root.doc.setSections(specs, target: self, editingId: editingId,
                             expandedIds: expandedIds,
                             toggleAction: #selector(toggleDone(_:)),
                             menuAction: #selector(showMoreMenu(_:)),
                             onToggleExpand: { [weak self] idStr in self?.toggleExpanded(idStr) },
                             toggleStepAction: #selector(toggleStep(_:)),
                             addStepAction: #selector(addStep(_:)),
                             deleteStepAction: #selector(deleteStep(_:)),
                             collapsedIds: recentPendingIds,
                             collapsedSections: collapsedSections,
                             onToggleSection: viewAxis == .completed ? { [weak self] title in self?.toggleCompletedSection(title) } : nil,
                             onShareTag: viewAxis == .tag ? { [weak self] tag in self?.shareTag(tag) } : nil)
        root.fitPanel()
        root.needsLayout = true
        root.layoutSubtreeIfNeeded()
        if syncAfter { SyncManager.shared.requestSync() }
    }
}