import AppKit

final class RowView: NSView {
    private let prefs: Prefs
    private let highlighted: Bool
    private let titleLabel = TitleLabel()
    private let check = NSButton()
    private let more = NSButton()
    private let priority = NSTextField(labelWithString: "")
    private let date = NSTextField(labelWithString: "")
    private let tagsLabel = NSTextField(labelWithString: "")
    private let progressLabel = NSTextField(labelWithString: "")
    private var detailed = false

    init(item: TodoItem, highlighted: Bool, prefs: Prefs, target: AnyObject,
         toggleAction: Selector, menuAction: Selector,
         expanded: Bool = false, onToggleExpand: @escaping (String) -> Void = { _ in }) {
        self.prefs = prefs
        self.highlighted = highlighted
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = prefs.compact ? 8 : 11
        layer?.cornerCurve = .continuous
        layer?.borderColor = prefs.tint.cgColor

        let id = item.id.uuidString
        titleLabel.editId = id
        titleLabel.onClick = onToggleExpand
        titleLabel.toolTip = expanded ? "点击收起进度，拖动标题可移动窗口" : "点击展开进度，拖动标题可移动窗口"
        titleLabel.font = prefs.font
        titleLabel.textColor = item.done ? prefs.muted : prefs.ink
        if item.done {
            titleLabel.attributedStringValue = NSAttributedString(string: item.title, attributes: [
                .font: prefs.font, .foregroundColor: prefs.muted,
                .strikethroughStyle: NSUnderlineStyle.single.rawValue
            ])
        } else {
            titleLabel.stringValue = item.title
        }
        addSubview(titleLabel)

        func button(_ control: NSButton, _ symbol: String, _ hint: String, _ size: CGFloat,
                    _ destination: AnyObject, _ action: Selector, _ identifier: String) {
            control.isBordered = false
            control.imagePosition = .imageOnly
            control.image = NSImage(systemSymbolName: symbol, accessibilityDescription: hint)
            control.symbolConfiguration = .init(pointSize: size, weight: .medium)
            control.contentTintColor = prefs.muted
            control.toolTip = hint
            control.setAccessibilityLabel(hint + "：" + item.title)
            control.target = destination
            control.action = action
            control.identifier = NSUserInterfaceItemIdentifier(identifier)
            addSubview(control)
        }
        button(check, item.done ? "checkmark.circle.fill" : "circle",
               item.done ? "取消完成" : "标为完成", 17, target, toggleAction, id)
        check.contentTintColor = item.done ? prefs.tint : prefs.muted
        check.state = item.done ? .on : .off
        button(more, "ellipsis", "更多操作", 17, target, menuAction, "more-" + id)

        if prefs.showPriority {
            priority.stringValue = item.importance.label
            priority.toolTip = priority.stringValue + "优先级"
            priority.font = .systemFont(ofSize: 11, weight: .semibold)
            priority.alignment = .center
            priority.textColor = prefs.ink
            priority.wantsLayer = true
            priority.layer?.cornerRadius = 5
            priority.layer?.backgroundColor = item.importance.color.withAlphaComponent(0.20).cgColor
            addSubview(priority)
        }
        if prefs.showDates {
            if item.done, let doneAt = item.completedAt {
                date.stringValue = qtCompletionTime(doneAt)
                date.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
                date.textColor = prefs.muted
                date.toolTip = "完成于 " + doneAt.formatted(date: .numeric, time: .shortened)
                date.alignment = .center
                addSubview(date)
            } else if let deadline = item.deadline {
                let calendar = Calendar.current
                let today = calendar.isDateInToday(deadline)
                let overdue = !item.done && qtIsOverdue(deadline)
                date.stringValue = today ? "今天" : calendar.isDateInTomorrow(deadline) ? "明天" : qtDeadlineText(deadline)
                date.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
                date.textColor = overdue ? .systemRed : (today && !item.done ? prefs.tint : prefs.muted)
                date.toolTip = (overdue ? "已逾期：" : "截止：") + deadline.formatted(date: .numeric, time: .omitted)
                date.alignment = .center
                addSubview(date)
            }
        }
        if !item.tags.isEmpty {
            tagsLabel.stringValue = item.tags.map { "#" + $0 }.joined(separator: " ")
            tagsLabel.font = .systemFont(ofSize: 11, weight: .medium)
            tagsLabel.textColor = prefs.tint
            tagsLabel.lineBreakMode = .byTruncatingTail
            tagsLabel.maximumNumberOfLines = 1
            addSubview(tagsLabel)
        }
        if !item.progress.isEmpty {
            let total = item.progress.count
            let finished = item.progress.filter { $0.done }.count
            let pct = Int((Double(finished) / Double(total) * 100).rounded())
            progressLabel.stringValue = "进度 \(finished)/\(total) · \(pct)%"
            progressLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            progressLabel.textColor = prefs.muted
            progressLabel.toolTip = "已完成 \(finished) / \(total) 个进度项"
            addSubview(progressLabel)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func showDetails(_ show: Bool) {
        detailed = show
        for view in subviews where view !== titleLabel && view !== progressLabel { view.isHidden = !show }
        layer?.backgroundColor = show ? prefs.card.cgColor : nil
        layer?.borderWidth = show && highlighted ? 1.5 : 0
        needsLayout = true
    }

    static func textHeight(_ text: String, width: CGFloat, font: NSFont = Prefs().font) -> CGFloat {
        let rect = (text as NSString).boundingRect(
            with: NSSize(width: max(1, width), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
        return ceil(rect.height)
    }

    // 测量和摆放使用相同的可用宽度；静止时收回按钮和标签占用的空间。
    private func titleFrame(width: CGFloat) -> NSRect {
        let left: CGFloat = detailed ? 33 : 6
        let right: CGFloat = detailed ? 31 + (priority.superview == nil ? 0 : 25) + (date.superview == nil ? 0 : (date.stringValue.hasPrefix("完成") ? 60 : 42)) : 6
        let w = max(20, width - left - right)
        let box = NSRect(x: 0, y: 0, width: w, height: .greatestFiniteMagnitude)
        let h = titleLabel.cell?.cellSize(forBounds: box).height
            ?? Self.textHeight(titleLabel.stringValue, width: w - 4, font: prefs.font)
        return NSRect(x: left, y: 0, width: w, height: ceil(h))
    }

    func height(width: CGFloat) -> CGFloat {
        let text = titleFrame(width: width).height
        let progressExtra: CGFloat = progressLabel.superview == nil ? 0 : 17
        if !detailed { return text + progressExtra + (prefs.compact ? 2 : 4) }
        let tagExtra: CGFloat = tagsLabel.superview == nil ? 0 : 16
        return max(prefs.compact ? 30 : 38, text + tagExtra + progressExtra + (prefs.compact ? 8 : 14))
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        func centered(_ x: CGFloat, _ width: CGFloat, _ height: CGFloat) -> NSRect {
            NSRect(x: x, y: floor((bounds.height - height) / 2), width: width, height: height)
        }
        let title = titleFrame(width: w)
        let tagSpace: CGFloat = detailed && tagsLabel.superview != nil ? 16 : 0
        let progressSpace: CGFloat = progressLabel.superview == nil ? 0 : 17
        let total = title.height + tagSpace + progressSpace
        let contentBottom = floor((bounds.height - total) / 2)
        var cursor = contentBottom + total
        titleLabel.frame = NSRect(x: title.minX, y: cursor - title.height, width: title.width, height: title.height)
        cursor -= title.height
        if progressSpace > 0 {
            cursor -= 1
            progressLabel.frame = NSRect(x: title.minX, y: cursor - 16, width: title.width, height: 16)
            cursor -= 16
        }
        if tagSpace > 0 {
            cursor -= 1
            tagsLabel.frame = NSRect(x: title.minX, y: cursor - 15, width: title.width, height: 15)
        }
        guard detailed else { return }
        check.frame = centered(4, 28, 26)
        more.frame = centered(w - 29, 24, 26)
        priority.frame = centered(w - 54, 20, 17)
        date.frame = centered(title.maxX, date.superview == nil ? 0 : (date.stringValue.hasPrefix("完成") ? 60 : 42), 16)
    }
}

final class ProgressDetailView: NSView {
    private let prefs: Prefs
    let height: CGFloat
    private let addField = NSTextField()
    private var checks: [NSButton] = []
    private var deletes: [NSButton] = []

    init(item: TodoItem, prefs: Prefs, target: AnyObject,
         toggleStepAction: Selector, addStepAction: Selector, deleteStepAction: Selector) {
        self.prefs = prefs
        self.height = CGFloat(item.progress.count) * 25 + 34
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.backgroundColor = prefs.card.withAlphaComponent(0.45).cgColor
        for step in item.progress {
            let button = NSButton(checkboxWithTitle: step.title, target: target, action: toggleStepAction)
            button.state = step.done ? .on : .off
            button.identifier = NSUserInterfaceItemIdentifier("step|\(item.id.uuidString)|\(step.id.uuidString)")
            button.attributedTitle = NSAttributedString(string: step.title, attributes: [
                .font: NSFont.systemFont(ofSize: 12),
                .foregroundColor: step.done ? prefs.muted : prefs.ink,
                .strikethroughStyle: step.done ? NSUnderlineStyle.single.rawValue : 0
            ])
            addSubview(button)
            checks.append(button)
            let remove = NSButton(title: "×", target: target, action: deleteStepAction)
            remove.isBordered = false
            remove.font = .systemFont(ofSize: 12)
            remove.contentTintColor = prefs.muted
            remove.identifier = NSUserInterfaceItemIdentifier("delstep|\(item.id.uuidString)|\(step.id.uuidString)")
            remove.toolTip = "删除进度项"
            addSubview(remove)
            deletes.append(remove)
        }
        addField.placeholderString = item.progress.isEmpty ? "添加第一个进度项，回车保存" : "继续添加进度项，回车保存"
        addField.font = .systemFont(ofSize: 12)
        addField.textColor = prefs.ink
        addField.controlSize = .small
        addField.target = target
        addField.action = addStepAction
        addField.identifier = NSUserInterfaceItemIdentifier("addstep|\(item.id.uuidString)")
        (addField.cell as? NSTextFieldCell)?.sendsActionOnEndEditing = false
        addSubview(addField)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    override var isFlipped: Bool { true }
    override func layout() {
        super.layout()
        let w = bounds.width
        var y: CGFloat = 3
        for i in checks.indices {
            checks[i].frame = NSRect(x: 30, y: y, width: max(20, w - 60), height: 22)
            deletes[i].frame = NSRect(x: w - 27, y: y, width: 20, height: 22)
            y += 25
        }
        addField.frame = NSRect(x: 30, y: y + 1, width: max(20, w - 37), height: 22)
    }
}

final class SectionHeaderLabel: NSTextField {
    var onClick: (() -> Void)?
    override func mouseDown(with event: NSEvent) { onClick?() }
}

final class SectionShareButton: NSButton {
    var onClick: (() -> Void)?
    override func mouseDown(with event: NSEvent) { onClick?() }
}

final class SectionDoc: NSView {
    private struct Section {
        let header: NSTextField
        let shareButton: NSButton?
        let rows: [RowView]
        let details: [ProgressDetailView?]
        let ids: [UUID]
        let collapsed: Bool
    }
    private var sections: [Section] = []
    private var showsDetails = false
    private var collapsedIds: Set<UUID> = []
    private(set) var collapsedSectionTitles: Set<String> = []
    var prefs = Prefs()
    private(set) var currentSpecs: [(String, [TodoItem])] = []
    let emptyLabel = NSTextField(labelWithString: "暂无待办，在上方输入后按回车添加")
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.alignment = .center
        emptyLabel.isHidden = true
        addSubview(emptyLabel)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func showDetails(_ show: Bool) {
        showsDetails = show
        var hasVisibleRow = false
        for section in sections {
            section.header.isHidden = !show
            section.shareButton?.isHidden = !show || section.collapsed
            for (index, row) in section.rows.enumerated() {
                let visible = (show || collapsedIds.contains(section.ids[index])) && !section.collapsed
                row.showDetails(show)
                row.isHidden = !visible
                if visible { hasVisibleRow = true }
            }
            for detail in section.details { detail?.isHidden = !show || section.collapsed }
        }
        emptyLabel.stringValue = show ? "暂无待办，在上方输入后按回车添加" : "暂无未完成待办"
        emptyLabel.isHidden = hasVisibleRow || (show && !sections.isEmpty)
        needsLayout = true
    }

    func setSections(_ specs: [(String, [TodoItem])], target: AnyObject, editingId: UUID?,
                     expandedIds: Set<UUID>,
                     toggleAction: Selector, menuAction: Selector,
                     onToggleExpand: @escaping (String) -> Void,
                     toggleStepAction: Selector, addStepAction: Selector, deleteStepAction: Selector,
                     collapsedIds: Set<UUID> = [],
                     collapsedSections: Set<String> = [],
                     onToggleSection: ((String) -> Void)? = nil,
                     onShareTag: ((String) -> Void)? = nil) {
        self.collapsedIds = collapsedIds
        self.collapsedSectionTitles = collapsedSections
        for view in subviews where view !== emptyLabel { view.removeFromSuperview() }
        currentSpecs = specs
        emptyLabel.textColor = prefs.muted
        sections = specs.map { title, items in
            let name = Importance.allCases.contains { $0.label == title } ? title + "优先级" : title
            let collapsed = onToggleSection != nil && collapsedSections.contains(title)
            let prefix = onToggleSection == nil ? "" : (collapsed ? "▸ " : "▾ ")
            let heading = NSMutableAttributedString(string: prefix + name, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: prefs.tint
            ])
            heading.append(NSAttributedString(string: "   " + String(items.count), attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: prefs.muted
            ]))
            let header: NSTextField
            if let onToggleSection {
                let h = SectionHeaderLabel(labelWithAttributedString: heading)
                h.onClick = { onToggleSection(title) }
                h.toolTip = collapsed ? "点击展开这天的已完成" : "点击折叠"
                header = h
            } else {
                header = NSTextField(labelWithAttributedString: heading)
            }
            addSubview(header)
            var shareButton: NSButton? = nil
            if let onShareTag, title.hasPrefix("＃") {
                let tag = String(title.dropFirst())
                let b = SectionShareButton(title: "分享", target: nil, action: nil)
                b.isBordered = false
                b.font = .systemFont(ofSize: 10.5, weight: .medium)
                b.contentTintColor = prefs.tint
                b.toolTip = "分享整个标签 #\(tag)"
                b.setAccessibilityLabel("分享标签 #\(tag)")
                b.onClick = { onShareTag(tag) }
                addSubview(b)
                shareButton = b
            }
            let rows = items.map { item in
                let row = RowView(item: item, highlighted: item.id == editingId, prefs: prefs, target: target,
                                  toggleAction: toggleAction, menuAction: menuAction,
                                  expanded: expandedIds.contains(item.id), onToggleExpand: onToggleExpand)
                addSubview(row)
                return row
            }
            let details = items.map { item -> ProgressDetailView? in
                guard expandedIds.contains(item.id) else { return nil }
                let detail = ProgressDetailView(item: item, prefs: prefs, target: target,
                                                toggleStepAction: toggleStepAction,
                                                addStepAction: addStepAction,
                                                deleteStepAction: deleteStepAction)
                addSubview(detail)
                return detail
            }
            return Section(header: header, shareButton: shareButton, rows: rows, details: details, ids: items.map { $0.id }, collapsed: collapsed)
        }
        showDetails(showsDetails)
    }

    // 文档左右各 7、行内各 6，再留出文本单元的边距。
    func readingWidth(limit: CGFloat) -> CGFloat {
        var width: CGFloat = 48
        for (title, items) in currentSpecs {
            if showsDetails && collapsedSectionTitles.contains(title) { continue }
            for item in items {
                if !showsDetails && !collapsedIds.contains(item.id) { continue }
                let text = (item.title as NSString).size(withAttributes: [.font: prefs.font])
                width = max(width, ceil(text.width) + 32)
                if width >= limit { return limit }
            }
        }
        return width
    }

    func contentHeight(width: CGFloat) -> CGFloat { arrange(width: width, place: false) }

    override func layout() {
        super.layout()
        layoutContent(width: bounds.width)
    }

    func layoutContent(width: CGFloat) {
        _ = arrange(width: width, place: true)
        emptyLabel.frame = NSRect(x: 8, y: max(0, bounds.midY - 10), width: max(0, width - 16), height: 20)
    }

    private func arrange(width: CGFloat, place: Bool) -> CGFloat {
        let rowWidth = max(0, width - 14)
        let gap: CGFloat = prefs.compact ? 3 : 5
        let headingHeight: CGFloat = prefs.compact ? 22 : 26
        var y: CGFloat = 2
        for section in sections {
            if showsDetails {
                let shareSpace: CGFloat = section.shareButton == nil ? 0 : 44
                if place {
                    section.header.frame = NSRect(x: 10, y: y + (headingHeight - 17) / 2, width: rowWidth - shareSpace, height: 17)
                    section.shareButton?.frame = NSRect(x: rowWidth - 38, y: y + (headingHeight - 20) / 2, width: 38, height: 20)
                }
                y += headingHeight
            }
            for (index, row) in section.rows.enumerated() {
                if row.isHidden { continue }
                let h = row.height(width: rowWidth)
                if place { row.frame = NSRect(x: 7, y: y, width: rowWidth, height: h) }
                y += h
                if showsDetails, let detail = section.details[index] {
                    if place { detail.frame = NSRect(x: 7, y: y, width: rowWidth, height: detail.height) }
                    y += detail.height
                }
                y += gap
            }
        }
        return y + 2 - (y > 2 ? gap : 0)
    }
}