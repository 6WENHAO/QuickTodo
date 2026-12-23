import AppKit

private final class SettingsGroup: NSView {
    override var isFlipped: Bool { true }
}

final class SettingsView: NSView {
    private var prefs: Prefs
    private let onChange: (Prefs) -> Void
    private let tabs = NSSegmentedControl(labels: ["外观", "待办", "浮窗", "同步", "标签", "关于"], trackingMode: .selectOne, target: nil, action: nil)
    private let pages = [SettingsGroup(), SettingsGroup(), SettingsGroup(), SettingsGroup(), SettingsGroup(), SettingsGroup()]
    private let syncButton = NSButton(title: "立即同步", target: nil, action: nil)
    private let guideButton = NSButton(title: "部署指南…", target: nil, action: nil)
    private let syncStatus = NSTextField(labelWithString: "")
    private let preview = SettingsGroup()
    private let mark = NSImageView()
    private let sample = NSTextField(labelWithString: "整理会议纪要")
    private let priority = NSTextField(labelWithString: "")
    private let date = NSTextField(labelWithString: "")
    private let reset = NSButton(title: "恢复默认设置", target: nil, action: nil)
    private let closeButton = NSButton(title: "返回", target: nil, action: nil)
    private let onClose: (() -> Void)?
    private let onShowGuide: (() -> Void)?
    private let onCheckUpdate: (() -> Void)?
    private var cards: [NSView] = []
    private var headers: [NSTextField] = []
    private var notes: [NSTextField] = []
    private var bindings: [(Prefs) -> Void] = []
    private var actions: [(inout Prefs) -> Void] = []
    private let tagRulesScroll = NSScrollView()
    private let tagRulesDoc = SettingsGroup()
    private let tagRulesSummary = NSTextField(labelWithString: "")
    private let tagRuleAddButton = NSButton(title: "＋ 添加规则…", target: nil, action: nil)
    private let tagRuleApplyButton = NSButton(title: "应用到现有待办", target: nil, action: nil)
    private var renderedTagRules: [TagRule] = []
    private var tagRulesBuilt = false

    override var isFlipped: Bool { true }

    init(prefs: Prefs, onChange: @escaping (Prefs) -> Void,
         onClose: (() -> Void)? = nil, onShowGuide: (() -> Void)? = nil, onCheckUpdate: (() -> Void)? = nil) {
        self.prefs = prefs
        self.onChange = onChange
        self.onClose = onClose
        self.onShowGuide = onShowGuide
        self.onCheckUpdate = onCheckUpdate
        super.init(frame: NSRect(x: 0, y: 0, width: 420, height: 540))
        wantsLayer = true
        layer?.cornerRadius = 19
        layer?.masksToBounds = true
        tabs.frame = NSRect(x: 18, y: 15, width: 326, height: 30)
        tabs.segmentDistribution = .fillEqually
        tabs.selectedSegment = 0
        tabs.target = self
        tabs.action = #selector(changePage)
        addSubview(tabs)
        closeButton.bezelStyle = .rounded
        closeButton.controlSize = .small
        closeButton.font = .systemFont(ofSize: 12)
        closeButton.frame = NSRect(x: 350, y: 15, width: 52, height: 30)
        closeButton.toolTip = "返回待办"
        closeButton.target = self
        closeButton.action = #selector(closeSettingsTapped)
        addSubview(closeButton)
        makePreview()
        for page in pages {
            page.frame = NSRect(x: 20, y: 143, width: 380, height: 335)
            addSubview(page)
        }
        makeAppearancePage()
        makeTaskPage()
        makeWindowPage()
        makeSyncPage()
        makeTagPage()
        makeAboutPage()
        changePage()

        let hint = label("更改会自动保存", in: self, x: 22, y: 497, width: 200, size: 12)
        notes.append(hint)
        reset.frame = NSRect(x: 280, y: 492, width: 124, height: 32)
        reset.bezelStyle = .rounded
        reset.target = self
        reset.action = #selector(restoreDefaults)
        addSubview(reset)
        NotificationCenter.default.addObserver(self, selector: #selector(syncStatusChanged), name: .quickTodoSyncChanged, object: nil)
        sync(prefs)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    required init?(coder: NSCoder) { fatalError() }

    private func makePreview() {
        preview.frame = NSRect(x: 20, y: 59, width: 380, height: 68)
        preview.wantsLayer = true
        preview.layer?.cornerRadius = 14
        preview.layer?.borderWidth = 1
        addSubview(preview)
        mark.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)
        mark.symbolConfiguration = .init(pointSize: 21, weight: .medium)
        mark.frame = NSRect(x: 14, y: 21, width: 26, height: 26)
        priority.font = .systemFont(ofSize: 12, weight: .semibold)
        date.font = .systemFont(ofSize: 12, weight: .medium)
        date.alignment = .right
        date.frame = NSRect(x: 293, y: 25, width: 70, height: 18)
        for view in [mark, sample, priority, date] as [NSView] { preview.addSubview(view) }
    }

    private func makeAppearancePage() {
        let colors = group("配色", page: 0, y: 0, rows: 2)
        choices("主题", ["跟随系统", "浅色", "深色"], \.theme, colors, 0)
        choices("强调色", ["青绿", "蓝色", "紫色", "橙色"], \.accent, colors, 1)
        let text = group("列表样式", page: 0, y: 148, rows: 3)
        slider("字号", 13...20, " pt", \.fontSize, text, 0)
        toggle("加粗待办文字", \.bold, text, 1)
        toggle("紧凑行距", \.compact, text, 2)
    }

    private func makeTaskPage() {
        let defaults = group("新建待办的默认值", page: 1, y: 0, rows: 2)
        choices("重要程度", ["高", "中", "低"], \.importance, defaults, 0)
        choices("截止日期", ["无", "今天", "明天", "一周后"], \.deadline, defaults, 1)
        let list = group("列表显示", page: 1, y: 148, rows: 2)
        toggle("显示截止日期", \.showDates, list, 0)
        toggle("显示重要程度", \.showPriority, list, 1)
        let doneHint = label("已完成只显示在「完成」视图中，其它分类不再混入。", in: pages[1], x: 3, y: 282, width: 374, size: 12)
        notes.append(doneHint)
    }

    private func makeWindowPage() {
        let rh: CGFloat = 44
        let window = group("浮窗与鼠标悬停", page: 2, y: 0, rows: 7, rowHeight: rh)
        toggle("启用浮窗", \.floatingWindow, window, 0, rowHeight: rh)
        toggle("总在最前", \.top, window, 1, rowHeight: rh)
        toggle("移出后只显示待办文字", \.autoHide, window, 2, rowHeight: rh)
        let shrink = toggle("移出后缩成小浮窗", \.shrinkOnExit, window, 3, rowHeight: rh)
        let motion = toggle("展开与收起动画", \.animateResize, window, 4, rowHeight: rh)
        let opacity = slider("背景不透明度", 35...100, "%", \.opacity, window, 5, rowHeight: rh)
        let count = slider("收起显示条数", 1...20, " 条", \.collapsedCount, window, 6, rowHeight: rh)
        count.toolTip = "透明收起时只显示按创建时间最近的几条未完成待办。"
        bindings.append { p in
            shrink.isEnabled = p.autoHide
            motion.isEnabled = p.autoHide && p.shrinkOnExit
            opacity.isEnabled = p.autoHide
            count.isEnabled = p.floatingWindow && p.autoHide && p.shrinkOnExit
        }
    }

    private func makeSyncPage() {
        let server = group("服务端同步", page: 3, y: 0, rows: 2)
        textField("服务端地址", "https://quicktodo.askhow.top", \.syncURL, server, 0)
        textField("用户名", "自定义用户名（各设备保持一致）", \.syncUser, server, 1)
        let schedule = group("同步频率", page: 3, y: 148, rows: 2)
        toggle("自动同步", \.autoSync, schedule, 0)
        slider("同步间隔", 15...300, " 秒", \.syncInterval, schedule, 1)
        syncButton.bezelStyle = .rounded
        syncButton.frame = NSRect(x: 3, y: 303, width: 86, height: 28)
        syncButton.target = self
        syncButton.action = #selector(syncNowTapped)
        pages[3].addSubview(syncButton)
        guideButton.bezelStyle = .rounded
        guideButton.frame = NSRect(x: 95, y: 303, width: 96, height: 28)
        guideButton.target = self
        guideButton.action = #selector(showGuideTapped)
        pages[3].addSubview(guideButton)
        syncStatus.font = .systemFont(ofSize: 11)
        syncStatus.frame = NSRect(x: 198, y: 309, width: 174, height: 18)
        syncStatus.lineBreakMode = .byTruncatingTail
        pages[3].addSubview(syncStatus)
        notes.append(syncStatus)
        let button = syncButton
        bindings.append { p in button.isEnabled = !p.syncURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }


    private func makeTagPage() {
        let heading = label("自动标签", in: pages[4], x: 3, y: 0, width: 365)
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        headers.append(heading)
        let desc = label("录入标签和匹配词，保存待办时自动补标签。匹配词不区分大小写；匹配位置可多选。", in: pages[4], x: 3, y: 24, width: 372, size: 12)
        desc.maximumNumberOfLines = 2
        desc.usesSingleLineMode = false
        desc.lineBreakMode = .byWordWrapping
        desc.frame = NSRect(x: 3, y: 24, width: 372, height: 36)
        notes.append(desc)

        tagRulesScroll.frame = NSRect(x: 0, y: 66, width: 380, height: 186)
        tagRulesScroll.hasVerticalScroller = true
        tagRulesScroll.drawsBackground = false
        tagRulesScroll.borderType = .noBorder
        tagRulesScroll.autohidesScrollers = true
        tagRulesDoc.frame = NSRect(x: 0, y: 0, width: 354, height: 186)
        tagRulesScroll.documentView = tagRulesDoc
        pages[4].addSubview(tagRulesScroll)

        tagRuleAddButton.bezelStyle = .rounded
        tagRuleAddButton.controlSize = .small
        tagRuleAddButton.font = .systemFont(ofSize: 12)
        tagRuleAddButton.frame = NSRect(x: 0, y: 258, width: 104, height: 28)
        tagRuleAddButton.target = self
        tagRuleAddButton.action = #selector(addTagRuleTapped)
        tagRuleAddButton.setAccessibilityLabel("添加自动标签规则")
        pages[4].addSubview(tagRuleAddButton)

        tagRuleApplyButton.bezelStyle = .rounded
        tagRuleApplyButton.controlSize = .small
        tagRuleApplyButton.font = .systemFont(ofSize: 12)
        tagRuleApplyButton.frame = NSRect(x: 108, y: 258, width: 116, height: 28)
        tagRuleApplyButton.target = self
        tagRuleApplyButton.action = #selector(applyTagRulesTapped)
        pages[4].addSubview(tagRuleApplyButton)

        tagRulesSummary.frame = NSRect(x: 3, y: 292, width: 374, height: 18)
        tagRulesSummary.font = .systemFont(ofSize: 11)
        tagRulesSummary.lineBreakMode = .byTruncatingTail
        notes.append(tagRulesSummary)
        pages[4].addSubview(tagRulesSummary)

        let foot = label("规则随用户名同步。删除规则不会移除已加到待办上的标签。", in: pages[4], x: 3, y: 314, width: 374, size: 11)
        notes.append(foot)
    }

    private func tagRuleFieldText(_ fields: [String]) -> String {
        var names: [String] = []
        if fields.contains("title") { names.append("标题") }
        if fields.contains("progress") { names.append("步骤") }
        return names.isEmpty ? "未选字段" : names.joined(separator: " + ")
    }

    private func refreshTagRuleList() {
        tagRulesDoc.subviews.forEach { $0.removeFromSuperview() }
        let rules = prefs.tagRules
        if rules.isEmpty {
            let empty = NSTextField(labelWithString: "还没有规则。点「添加规则…」录入第一个自动标签。")
            empty.font = .systemFont(ofSize: 12)
            empty.textColor = .secondaryLabelColor
            empty.frame = NSRect(x: 3, y: 4, width: 345, height: 20)
            tagRulesDoc.addSubview(empty)
            tagRulesDoc.frame = NSRect(x: 0, y: 0, width: 354, height: 186)
            return
        }
        let rowH: CGFloat = 58
        var y: CGFloat = 0
        for (i, rule) in rules.enumerated() {
            let row = SettingsGroup(frame: NSRect(x: 0, y: y, width: 354, height: rowH))
            let tagTitle = NSTextField(labelWithString: "#" + rule.tag)
            tagTitle.font = .systemFont(ofSize: 13, weight: .semibold)
            tagTitle.textColor = .labelColor
            tagTitle.frame = NSRect(x: 3, y: 5, width: 124, height: 20)
            tagTitle.lineBreakMode = .byTruncatingTail
            tagTitle.toolTip = rule.tag
            let detail = NSTextField(labelWithString: rule.terms.joined(separator: "、") + "  ·  " + tagRuleFieldText(rule.fields))
            detail.font = .systemFont(ofSize: 11)
            detail.textColor = .secondaryLabelColor
            detail.frame = NSRect(x: 3, y: 28, width: 260, height: 18)
            detail.lineBreakMode = .byTruncatingTail
            detail.toolTip = rule.terms.joined(separator: ", ")
            let edit = NSButton(title: "编辑", target: self, action: #selector(editTagRuleTapped(_:)))
            edit.bezelStyle = .rounded
            edit.controlSize = .small
            edit.font = .systemFont(ofSize: 11)
            edit.frame = NSRect(x: 268, y: 7, width: 40, height: 24)
            edit.tag = i
            let del = NSButton(title: "删除", target: self, action: #selector(deleteTagRuleTapped(_:)))
            del.bezelStyle = .rounded
            del.controlSize = .small
            del.font = .systemFont(ofSize: 11)
            del.frame = NSRect(x: 309, y: 7, width: 42, height: 24)
            del.tag = i
            let sep = NSBox(frame: NSRect(x: 0, y: rowH - 2, width: 354, height: 1))
            sep.boxType = .separator
            row.addSubview(tagTitle)
            row.addSubview(detail)
            row.addSubview(edit)
            row.addSubview(del)
            row.addSubview(sep)
            tagRulesDoc.addSubview(row)
            y += rowH
        }
        tagRulesDoc.frame = NSRect(x: 0, y: 0, width: 354, height: max(186, y))
    }

    private func showTagRuleError(_ text: String) {
        let a = NSAlert()
        a.messageText = "自动标签规则"
        a.informativeText = text
        a.addButton(withTitle: "好")
        a.runModal()
    }

    @objc private func addTagRuleTapped() { presentTagRuleEditor(nil) }
    @objc private func editTagRuleTapped(_ sender: NSButton) {
        guard sender.tag >= 0, sender.tag < prefs.tagRules.count else { return }
        presentTagRuleEditor(sender.tag)
    }

    private func presentTagRuleEditor(_ index: Int?) {
        let existing = index.map { prefs.tagRules[$0] } ?? TagRule()
        let alert = NSAlert()
        alert.messageText = index == nil ? "添加自动标签" : "编辑自动标签"
        alert.informativeText = "一个标签可以有多个匹配词（用逗号分隔，不区分大小写）。选择要匹配的字段。"
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 132))
        let tagField = NSTextField(frame: NSRect(x: 0, y: 96, width: 360, height: 26))
        tagField.placeholderString = "标签名（不需要 #）"
        tagField.stringValue = existing.tag
        let termsField = NSTextField(frame: NSRect(x: 0, y: 52, width: 360, height: 26))
        termsField.placeholderString = "匹配词，例如：会议, 项目, 客户"
        termsField.stringValue = existing.terms.joined(separator: ", ")
        let titleCheck = NSButton(checkboxWithTitle: "标题", target: nil, action: nil)
        titleCheck.state = existing.fields.contains("title") ? .on : .off
        titleCheck.frame = NSRect(x: 0, y: 16, width: 82, height: 20)
        let stepsCheck = NSButton(checkboxWithTitle: "进度步骤", target: nil, action: nil)
        stepsCheck.state = existing.fields.contains("progress") ? .on : .off
        stepsCheck.frame = NSRect(x: 88, y: 16, width: 110, height: 20)
        for v in [tagField, termsField, titleCheck, stepsCheck] as [NSView] { box.addSubview(v) }
        alert.accessoryView = box
        alert.window.initialFirstResponder = tagField
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() != .alertFirstButtonReturn { return }
        let tag = tagField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let terms = termsField.stringValue.components(separatedBy: CharacterSet(charactersIn: ",，、;；\n\r"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        var fields: [String] = []
        if titleCheck.state == .on { fields.append("title") }
        if stepsCheck.state == .on { fields.append("progress") }
        if tag.isEmpty || terms.isEmpty || fields.isEmpty {
            showTagRuleError("请填写标签名、至少一个匹配词，并选择标题或进度步骤至少一个匹配位置。")
            return
        }
        for (i, r) in prefs.tagRules.enumerated() where i != index && r.tag.lowercased() == tag.lowercased() {
            showTagRuleError("已经有同名标签「" + tag + "」的规则了。")
            return
        }
        var rule = existing
        rule.tag = tag
        rule.terms = terms
        rule.fields = fields
        var rules = prefs.tagRules
        if let index { rules[index] = rule } else { rules.append(rule) }
        var next = prefs
        next.tagRules = qtNormalizeTagRules(rules)
        next.tagRulesUpdatedAt = Date().timeIntervalSince1970
        commit(next)
        let added = Store.shared.applyTagRules(next.tagRules)
        tagRulesSummary.stringValue = added > 0 ? "已保存并应用：为 \(added) 条待办补上标签。" : "已保存规则。"
    }

    @objc private func deleteTagRuleTapped(_ sender: NSButton) {
        guard sender.tag >= 0, sender.tag < prefs.tagRules.count else { return }
        let rule = prefs.tagRules[sender.tag]
        let a = NSAlert()
        a.messageText = "删除自动标签规则？"
        a.informativeText = "规则「#" + rule.tag + "」将被删除；已经加到待办上的标签不会移除。"
        a.addButton(withTitle: "删除")
        a.addButton(withTitle: "取消")
        if a.runModal() != .alertFirstButtonReturn { return }
        var next = prefs
        next.tagRules.remove(at: sender.tag)
        next.tagRulesUpdatedAt = Date().timeIntervalSince1970
        commit(next)
        tagRulesSummary.stringValue = "已删除规则「#" + rule.tag + "」。"
    }

    @objc private func applyTagRulesTapped() {
        let added = Store.shared.applyTagRules(prefs.tagRules)
        tagRulesSummary.stringValue = added > 0 ? "已为 \(added) 条待办补上自动标签。" : "现有待办都已经匹配完成。"
        onChange(prefs)
    }

    private func makeAboutPage() {
        let info = group("基本信息", page: 5, y: 0, rows: 4, rowHeight: 44)
        _ = label("应用", in: info, x: 15, y: 13, width: 90, size: 13)
        _ = label("QuickTodo · 快速待办", in: info, x: 110, y: 13, width: 250, size: 12)
        _ = label("版本", in: info, x: 15, y: 57, width: 90, size: 13)
        _ = label("v" + AppVersion.current + "（Build " + AppVersion.build + "）", in: info, x: 110, y: 57, width: 250, size: 12)
        _ = label("文档", in: info, x: 15, y: 101, width: 90, size: 13)
        let docsButton = NSButton(title: "打开完整文档 ↗", target: self, action: #selector(openDocsTapped))
        docsButton.bezelStyle = .rounded
        docsButton.controlSize = .small
        docsButton.font = .systemFont(ofSize: 12)
        docsButton.frame = NSRect(x: 108, y: 100, width: 130, height: 28)
        info.addSubview(docsButton)
        _ = label("源码", in: info, x: 15, y: 145, width: 90, size: 13)
        let githubButton = NSButton(title: "GitHub 仓库 ↗", target: self, action: #selector(openGitHubTapped))
        githubButton.bezelStyle = .rounded
        githubButton.controlSize = .small
        githubButton.font = .systemFont(ofSize: 12)
        githubButton.frame = NSRect(x: 108, y: 144, width: 130, height: 28)
        info.addSubview(githubButton)

        let updateBox = group("检查更新", page: 5, y: 204, rows: 1, rowHeight: 54)
        let detail = label("从同步服务端检查新版本；一键更新。", in: updateBox, x: 15, y: 18, width: 220, size: 12)
        notes.append(detail)
        let button = NSButton(title: "检查更新…", target: self, action: #selector(checkUpdateTapped))
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = .systemFont(ofSize: 12)
        button.frame = NSRect(x: 275, y: 12, width: 92, height: 30)
        updateBox.addSubview(button)
        let whereNote = label("数据：~/Library/Application Support/QuickTodo/tasks.json", in: pages[5], x: 3, y: 294, width: 375, size: 11)
        notes.append(whereNote)
    }

    @objc private func openDocsTapped() {
        if let url = URL(string: "https://6wenhao.github.io/QuickTodo/") { NSWorkspace.shared.open(url) }
    }

    @objc private func openGitHubTapped() {
        if let url = URL(string: "https://github.com/6WENHAO/QuickTodo") { NSWorkspace.shared.open(url) }
    }

    private func textField(_ title: String, _ placeholder: String, _ key: WritableKeyPath<Prefs, String>, _ card: NSView, _ index: Int) {
        let field = NSTextField(string: "")
        field.placeholderString = placeholder
        field.font = .systemFont(ofSize: 12)
        field.controlSize = .small
        field.frame = NSRect(x: 116, y: CGFloat(index * 50 + 13), width: 250, height: 24)
        field.lineBreakMode = .byTruncatingTail
        row(title, card, index, field) { p in p[keyPath: key] = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
        bindings.append { field.stringValue = $0[keyPath: key] }
    }

    @objc private func syncNowTapped() { SyncManager.shared.syncNow() }
    @objc private func showGuideTapped() {
        if let onShowGuide { onShowGuide() } else { ServerGuide.show() }
    }

    @objc private func checkUpdateTapped() { onCheckUpdate?() }

    @objc private func closeSettingsTapped() { onClose?() }

    @objc private func syncStatusChanged() { updateSyncStatus() }

    private func updateSyncStatus() {
        syncStatus.stringValue = SyncManager.shared.status
        syncStatus.textColor = prefs.muted
        syncStatus.toolTip = "配置服务端地址后自动同步；也可随时点「立即同步」"
    }

    private func label(_ text: String, in parent: NSView, x: CGFloat, y: CGFloat, width: CGFloat, size: CGFloat = 13) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size)
        field.frame = NSRect(x: x, y: y, width: width, height: 20)
        parent.addSubview(field)
        return field
    }

    private func group(_ title: String, page: Int, y: CGFloat, rows: Int, rowHeight: CGFloat = 50) -> NSView {
        let heading = label(title, in: pages[page], x: 3, y: y, width: 365)
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        headers.append(heading)
        let card = SettingsGroup(frame: NSRect(x: 0, y: y + 25, width: 380, height: CGFloat(rows) * rowHeight))
        card.wantsLayer = true
        card.layer?.cornerRadius = 13
        pages[page].addSubview(card)
        cards.append(card)
        for i in 1..<rows {
            let rule = NSBox(frame: NSRect(x: 15, y: CGFloat(i) * rowHeight - 2, width: 350, height: 5))
            rule.boxType = .separator
            card.addSubview(rule)
        }
        return card
    }

    private func row(_ title: String, _ card: NSView, _ index: Int, _ control: NSControl,
                     rowHeight: CGFloat = 50, action: @escaping (inout Prefs) -> Void) {
        _ = label(title, in: card, x: 15, y: CGFloat(index) * rowHeight + (rowHeight - 17) / 2, width: control.frame.minX - 20)
        control.setAccessibilityLabel(title)
        control.tag = actions.count
        actions.append(action)
        control.target = self
        control.action = #selector(change(_:))
        card.addSubview(control)
    }

    private func choices(_ title: String, _ names: [String], _ key: WritableKeyPath<Prefs, Int>, _ card: NSView, _ index: Int, rowHeight: CGFloat = 50) {
        let control = NSSegmentedControl(labels: names, trackingMode: .selectOne, target: nil, action: nil)
        control.segmentDistribution = .fillEqually
        control.frame = NSRect(x: 113, y: CGFloat(index) * rowHeight + (rowHeight - 28) / 2, width: 254, height: 28)
        row(title, card, index, control, rowHeight: rowHeight) { p in
            if control.selectedSegment >= 0 { p[keyPath: key] = control.selectedSegment }
        }
        bindings.append { control.selectedSegment = $0[keyPath: key] }
    }

    @discardableResult
    private func toggle(_ title: String, _ key: WritableKeyPath<Prefs, Bool>, _ card: NSView, _ index: Int, rowHeight: CGFloat = 50) -> NSSwitch {
        let control = NSSwitch()
        control.sizeToFit()
        control.frame.origin = NSPoint(x: 364 - control.frame.width, y: CGFloat(index) * rowHeight + (rowHeight - control.frame.height) / 2)
        row(title, card, index, control, rowHeight: rowHeight) { $0[keyPath: key] = control.state == .on }
        bindings.append { control.state = $0[keyPath: key] ? .on : .off }
        return control
    }

    @discardableResult
    private func slider(_ title: String, _ range: ClosedRange<Int>, _ unit: String, _ key: WritableKeyPath<Prefs, Int>, _ card: NSView, _ index: Int, rowHeight: CGFloat = 50) -> NSSlider {
        let control = NSSlider(value: Double(range.lowerBound), minValue: Double(range.lowerBound), maxValue: Double(range.upperBound), target: nil, action: nil)
        control.isContinuous = true
        control.frame = NSRect(x: 114, y: CGFloat(index) * rowHeight + (rowHeight - 24) / 2, width: 190, height: 24)
        let number = label("", in: card, x: 308, y: CGFloat(index) * rowHeight + (rowHeight - 17) / 2, width: 57, size: 12)
        number.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        number.alignment = .right
        row(title, card, index, control, rowHeight: rowHeight) { $0[keyPath: key] = Int(control.doubleValue.rounded()) }
        bindings.append { p in
            let value = p[keyPath: key]
            // Do not reposition a continuously tracked knob on a callback echo.
            if Int(control.doubleValue.rounded()) != value { control.integerValue = value }
            number.stringValue = "\(value)\(unit)"
            number.textColor = p.tint
            control.trackFillColor = p.tint
        }
        return control
    }

    @objc private func changePage() {
        for (i, page) in pages.enumerated() { page.isHidden = i != tabs.selectedSegment }
    }

    @objc private func change(_ sender: NSControl) {
        var next = prefs
        actions[sender.tag](&next)
        commit(next)
    }

    @objc private func restoreDefaults() {
        var next = Prefs()
        next.tagRules = prefs.tagRules
        next.tagRulesUpdatedAt = prefs.tagRulesUpdatedAt
        commit(next)
    }

    private func commit(_ next: Prefs) {
        guard prefs != next else { return }
        sync(next)
        onChange(next)
    }

    func sync(_ value: Prefs) {
        prefs = value
        for update in bindings { update(value) }
        var base = value
        base.tagRules = []
        base.tagRulesUpdatedAt = 0
        reset.isEnabled = base != Prefs()
        layer?.backgroundColor = value.surface.cgColor
        for card in cards { card.layer?.backgroundColor = value.card.cgColor }
        for heading in headers { heading.textColor = value.ink }
        for note in notes { note.textColor = value.muted }
        preview.layer?.backgroundColor = value.tint.withAlphaComponent(0.08).cgColor
        preview.layer?.borderColor = value.tint.withAlphaComponent(0.18).cgColor
        mark.contentTintColor = value.tint
        sample.textColor = value.ink
        sample.font = value.font
        sample.sizeToFit()
        sample.frame.origin = NSPoint(x: 49, y: (68 - sample.frame.height) / 2)
        priority.stringValue = ["高", "中", "低"][value.importance]
        priority.textColor = [NSColor.systemRed, .systemOrange, .systemBlue][value.importance]
        priority.frame = NSRect(x: sample.frame.maxX + 10, y: 25, width: 21, height: 18)
        priority.isHidden = !value.showPriority
        if !tagRulesBuilt || renderedTagRules != value.tagRules {
            tagRulesBuilt = true
            renderedTagRules = value.tagRules
            refreshTagRuleList()
        }
        date.stringValue = ["", "今天", "明天", "一周后"][value.deadline]
        date.textColor = value.tint
        date.isHidden = !value.showDates
        updateSyncStatus()
    }
}
