import AppKit

Store.suppressSave = true
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()

let cal = Calendar.current
let today = cal.startOfDay(for: Date())
Store.shared.debugAdd(TodoItem(title: "昨天漏掉的邮件", deadline: cal.date(byAdding: .day, value: -1, to: today), importance: .low))
Store.shared.debugAdd(TodoItem(title: "今天买菜", deadline: today, importance: .medium, done: true))
Store.shared.debugAdd(TodoItem(title: "明天要交的报告", deadline: cal.date(byAdding: .day, value: 1, to: today), importance: .high))
Store.shared.debugAdd(TodoItem(title: "网站防火墙", deadline: nil, importance: .medium))
let longTitle = String(repeating: "超长待办标题", count: 5)
Store.shared.debugAdd(TodoItem(title: longTitle, deadline: nil, importance: .low))

delegate.debugSetup()

guard let panel = delegate.panel else { fatalError("no panel") }
guard let content = panel.contentView else { fatalError("no content") }
content.layoutSubtreeIfNeeded()
func snapshot(_ view: NSView, _ name: String) {
    view.layoutSubtreeIfNeeded()
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/" + name + ".png"))
}
let root = delegate.root!
precondition(panel.alphaValue == 1 && root.titleField.isHidden)
precondition(abs(root.layer!.backgroundColor!.alpha - 0.85) < 0.01)
snapshot(content, "reading")
root.setHovered(true)
let moreButtons = walkViews(content).compactMap { $0 as? NSButton }.filter { $0.identifier?.rawValue.hasPrefix("more-") == true }
precondition(!moreButtons.isEmpty && moreButtons.allSatisfy { $0.toolTip == "更多操作" && !$0.isHidden })
precondition(!walkViews(content).compactMap { $0 as? NSButton }.contains { $0.identifier?.rawValue.hasPrefix("share-") == true || $0.identifier?.rawValue.hasPrefix("edit-") == true || $0.identifier?.rawValue.hasPrefix("del-") == true })
snapshot(content, "expanded")
let options = SettingsView(prefs: Prefs(), onChange: { delegate.applyPreferences($0) })
let host = NSPanel(contentRect: NSRect(x: 0,y: 0,width: 420,height: 540), styleMask: [.titled], backing: .buffered, defer: false)
host.contentView = options
snapshot(options, "settings")
let tabs = options.subviews.compactMap { $0 as? NSSegmentedControl }.first!
let checkUpdateButton = walkViews(options).compactMap { $0 as? NSButton }.first { $0.title == "检查更新…" }
precondition(checkUpdateButton != nil)
for page in [1, 2] {
    tabs.selectedSegment = page
    precondition(tabs.sendAction(tabs.action!, to: tabs.target))
    snapshot(options, page == 1 ? "task-options" : "window-options")
}
tabs.selectedSegment = 4
precondition(tabs.sendAction(tabs.action!, to: tabs.target))
snapshot(options, "about-options")
let slider = walkViews(options).compactMap { $0 as? NSSlider }.first { $0.maxValue == 100 }!
slider.integerValue = 96
precondition(slider.sendAction(slider.action!, to: slider.target))
precondition(delegate.prefs.opacity == 96)
let reset = walkViews(options).compactMap { $0 as? NSButton }.first { $0.title.contains("恢复默认") }!
precondition(reset.sendAction(reset.action!, to: reset.target))
precondition(delegate.prefs == Prefs())
print("SETTINGS ACTIONS TEST: PASS")
let suite = "QuickTodo.test." + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
var legacy = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(Prefs())) as! [String: Any]
legacy.removeValue(forKey: "shrinkOnExit")
legacy.removeValue(forKey: "animateResize")
legacy["fontSize"] = 18
defaults.set(try! JSONSerialization.data(withJSONObject: legacy), forKey: "QuickTodo.preferences.v1")
let migrated = Prefs.load(from: defaults)
precondition(migrated.fontSize == 18 && migrated.shrinkOnExit && migrated.animateResize)
for i in 0...2 {
    var p = Prefs()
    p.shrinkOnExit = false; p.animateResize = false
    p.theme = i; p.size = i; p.accent = i+1; p.compact = true; p.bold = true
    p.showDates = false; p.showPriority = false; p.hideDone = true
    p.autoHide = false; p.top = false; p.fontSize = 20; p.opacity = 50; p.deadline = 0
    p.save(to: defaults)
    precondition(Prefs.load(from: defaults) == p)
    options.sync(p)
    delegate.applyPreferences(p)
    root.setHovered(false)
    content.layoutSubtreeIfNeeded()
    precondition(content.bounds.size == p.dimensions && root.isChromeVisible && panel.level == .normal)
    precondition(!root.doc.currentSpecs.flatMap { $0.1 }.contains { $0.done })
    if i == 2 { snapshot(content, "dark") }
}
defaults.removePersistentDomain(forName: suite)
delegate.applyPreferences(Prefs())
content.layoutSubtreeIfNeeded()
print("PREFERENCES TEST: PASS")
// 静止仅淡化背景，不降低窗口和文字的不透明度。
let idleChromeHidden = delegate.root.titleField.isHidden && delegate.root.impSeg.isHidden && delegate.root.viewSeg.isHidden && delegate.root.dlSeg.isHidden && delegate.root.deadlinePicker.isHidden && delegate.root.countLabel.isHidden && delegate.root.clearBtn.isHidden
print("IDLE MINIMAL UI TEST:", idleChromeHidden ? "PASS" : "FAIL")
print("IDLE ALPHA:", panel.alphaValue)
let idleFrame = panel.frame
func checkDetails(_ visible: Bool) {
    precondition(panel.hasShadow == visible && panel.alphaValue == 1)
    precondition(root.settingsBtn.isHidden != visible && root.titleField.isHidden != visible)
    precondition(!walkViews(root.doc).compactMap { $0 as? TitleLabel }.isEmpty)
}
checkDetails(false)
delegate.root.setHovered(true)
content.layoutSubtreeIfNeeded()
checkDetails(true)
let hoverChromeShown = !delegate.root.titleField.isHidden && !delegate.root.impSeg.isHidden && !delegate.root.viewSeg.isHidden && !delegate.root.dlSeg.isHidden && delegate.root.deadlinePicker.isHidden && !delegate.root.countLabel.isHidden && !delegate.root.clearBtn.isHidden && panel.alphaValue == 1.0
print("HOVER REVEAL TEST:", hoverChromeShown ? "PASS" : "FAIL")
precondition(panel.frame.size == delegate.prefs.dimensions && idleFrame.height < panel.frame.height)
precondition(panel.frame.maxX == idleFrame.maxX && panel.frame.maxY == idleFrame.maxY)
print("HOVER LAYOUT TEST: PASS", idleFrame.size, panel.frame.size)
delegate.root.setHovered(false)
content.layoutSubtreeIfNeeded()
print("IDLE RESTORE TEST:", (panel.alphaValue == 1 && delegate.root.titleField.isHidden) ? "PASS" : "FAIL")

// --- 标签样式与文字完整显示自检 ---
func walkViews(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap { walkViews($0) } }
let titleLabels = walkViews(content).compactMap { $0 as? TitleLabel }
let styleOK = !titleLabels.isEmpty && titleLabels.allSatisfy {
    !$0.isBezeled && !$0.isEditable && !$0.isSelectable && !$0.drawsBackground
}
print("TITLE STYLE TEST:", styleOK ? "PASS" : "FAIL")
precondition(titleLabels.allSatisfy { $0.alphaValue == 1 && $0.bounds.height > 0 })
let longLabel = titleLabels.first { $0.stringValue == longTitle }!
precondition(longLabel.bounds.height > 26)
print("LONG ROW TEST: PASS")
// --- 真实窗口点击路径：点标题→进入编辑→Esc 取消 ---
delegate.root.setHovered(true)
content.layoutSubtreeIfNeeded()
let clickLabel = titleLabels[0]
clickLabel.scrollToVisible(clickLabel.bounds)
content.layoutSubtreeIfNeeded()
let clickTitle = Store.shared.items.first { $0.id.uuidString == clickLabel.editId }?.title ?? "?"
let clickPoint = clickLabel.convert(NSPoint(x: clickLabel.bounds.midX, y: clickLabel.bounds.midY), to: nil)
let downEvent = NSEvent.mouseEvent(with: .leftMouseDown, location: clickPoint, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
// 离屏窗口不进入 NSApp 的前台事件队列，先验证命中再调用目标控件。
precondition(content.hitTest(clickPoint) === clickLabel)
clickLabel.mouseDown(with: downEvent)
let upEvent = NSEvent.mouseEvent(with: .leftMouseUp, location: clickPoint, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime + 0.1, windowNumber: panel.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0)!
clickLabel.mouseUp(with: upEvent)
let expandedAfterClick = walkViews(content).compactMap { $0 as? ProgressDetailView }.count == 1 && !delegate.root.dlSeg.isHidden && delegate.root.titleField.stringValue.isEmpty
print("TITLE CLICK EXPANDS PROGRESS:", expandedAfterClick ? "PASS" : "FAIL")
precondition(expandedAfterClick)
let collapseLabel = walkViews(content).compactMap { $0 as? TitleLabel }.first { $0.editId == clickLabel.editId }!
collapseLabel.onClick?(collapseLabel.editId)
precondition(walkViews(content).compactMap { $0 as? ProgressDetailView }.isEmpty)
let expandAgain = walkViews(content).compactMap { $0 as? TitleLabel }.first { $0.editId == clickLabel.editId }!
expandAgain.onClick?(expandAgain.editId)
let rowMenu = delegate.rowMenu(for: clickLabel.editId)!
precondition(rowMenu.items.map { $0.title } == ["编辑", "分享链接", "归档"])
let editItem = rowMenu.item(withTitle: "编辑")!
_ = NSApp.sendAction(editItem.action!, to: editItem.target, from: editItem)
let clickedIntoEdit = delegate.root.dlSeg.isHidden && delegate.root.titleField.stringValue == clickTitle
print("PENCIL EDIT TEST:", clickedIntoEdit ? "PASS" : "FAIL")
precondition(clickedIntoEdit)
delegate.root.setHovered(false)
precondition(!delegate.root.titleField.isHidden && panel.alphaValue == 1)
delegate.root.titleField.stringValue = "取消时不应写入"
let escEvent = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime + 0.2, windowNumber: panel.windowNumber, context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53)!
let fieldEditor = root.titleField.currentEditor() as! NSTextView
fieldEditor.keyDown(with: escEvent)
precondition(!delegate.root.isChromeVisible && delegate.root.titleField.stringValue.isEmpty)
precondition(Store.shared.items.first { $0.id.uuidString == clickLabel.editId }?.title == clickTitle)
print("ESC KEY CANCEL OUTSIDE TEST: PASS")
delegate.root.setHovered(true)
let beforeDraft = Store.shared.items.count
panel.makeFirstResponder(delegate.root.titleField)
delegate.root.titleField.stringValue = "尚未提交的草稿"
delegate.root.setHovered(false)
delegate.root.setHovered(true)
precondition(Store.shared.items.count == beforeDraft && delegate.root.titleField.stringValue == "尚未提交的草稿")
print("HOVER DRAFT TEST: PASS")

// --- 编辑模式自检 ---
let firstId = Store.shared.items[0].id
delegate.perform(Selector(("beginEditing:")), with: firstId.uuidString as NSString)
print("EDIT enter: field=", delegate.root.titleField.stringValue,
      "dlSegHidden=", delegate.root.dlSeg.isHidden,
      "pickerHidden=", delegate.root.deadlinePicker.isHidden)

snapshot(content, "editing")
delegate.root.titleField.stringValue = "昨天漏掉的邮件（已改）"
let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
let saveEditor = root.titleField.currentEditor() as! NSTextView
saveEditor.keyDown(with: enter)
let savedTitle = Store.shared.items.first { $0.id == firstId }?.title ?? "?"
print("EDIT save: title=", savedTitle,
      "draftRestored=", delegate.root.titleField.stringValue == "尚未提交的草稿",
      "pickerHiddenAgain=", delegate.root.deadlinePicker.isHidden)
print("EDIT TEST", (savedTitle == "昨天漏掉的邮件（已改）" && delegate.root.deadlinePicker.isHidden) ? "PASS" : "FAIL")

let tl = TitleLabel()
tl.editId = "x"
var hit = ""
tl.onClick = { hit = $0 }
tl.pointerDown(NSPoint(x: 5, y: 5))
tl.pointerUp()
print("TITLE CLICK TEST:", hit == "x" ? "PASS" : "FAIL")
var hit2 = ""
tl.onClick = { hit2 = $0 }
tl.pointerDown(NSPoint(x: 5, y: 5))
tl.pointerMoved(NSPoint(x: 60, y: 5), dragWindow: nil)
tl.pointerUp()
print("TITLE DRAG TEST:", hit2.isEmpty ? "PASS" : "FAIL")

// 仅操作自检的内存示例。
precondition(Store.suppressSave)
root.setHovered(false)
for item in Store.shared.items { Store.shared.remove(item.id) }
delegate.rebuild()
let emptySize = panel.frame.size
Store.shared.debugAdd(TodoItem(title: "交报告", deadline: nil, importance: .medium))
delegate.rebuild()
let single = panel.frame
precondition(single.width < 140 && single.height < 60 && single.height > emptySize.height)
snapshot(content, "single-task")
root.setHovered(true)
precondition(panel.frame.size == delegate.prefs.dimensions)
root.setHovered(false)
precondition(panel.frame == single)
var behavior = Prefs()
behavior.autoHide = true; behavior.shrinkOnExit = false
delegate.applyPreferences(behavior)
precondition(panel.frame.size == behavior.dimensions && root.titleField.isHidden)
behavior.shrinkOnExit = true
delegate.applyPreferences(behavior)
behavior.shrinkOnExit = true; behavior.animateResize = false
delegate.applyPreferences(behavior)
root.setHovered(true, animated: true)
precondition(panel.frame.size == behavior.dimensions && !root.titleField.isHidden)
root.setHovered(false, animated: true)
precondition(panel.frame == single)
delegate.applyPreferences(Prefs())
if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
    let starting = panel.frame
    root.setHovered(true, animated: true)
    RunLoop.main.run(until: Date().addingTimeInterval(0.09))
    let growDeadline = Date().addingTimeInterval(0.25)
    while panel.frame.width == starting.width && Date() < growDeadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    precondition(panel.frame.width > starting.width)
    precondition(root.subviews.contains { !($0 is SnapshotOverlayView) && $0.alphaValue < 1 })
    RunLoop.main.run(until: Date().addingTimeInterval(0.55))
    precondition(panel.frame.width > starting.width)
    RunLoop.main.run(until: Date().addingTimeInterval(0.95))
    precondition(panel.frame.size == delegate.prefs.dimensions)
    precondition(root.subviews.allSatisfy { $0 is SnapshotOverlayView || $0.alphaValue == 1 })
    root.setHovered(false, animated: true)
    RunLoop.main.run(until: Date().addingTimeInterval(0.95))
    precondition(panel.frame.size == single.size)
    print("ANIMATION SEQUENCE TEST: PASS")
}
print("RESIZE OPTIONS TEST: PASS")
for _ in 0..<30 { Store.shared.debugAdd(TodoItem(title: "测试长列表", deadline: nil, importance: .low)) }
Store.shared.debugAdd(TodoItem(title: longTitle, deadline: nil, importance: .low))
delegate.rebuild()
let collapsedRows = root.doc.subviews.compactMap { $0 as? RowView }.filter { !$0.isHidden }
precondition(!root.isChromeVisible && collapsedRows.count == 5)
let collapsedTitles = collapsedRows.flatMap { walkViews($0).compactMap { $0 as? TitleLabel } }
let expectedRecent = Store.shared.items.filter { !$0.done && !$0.archived }
    .sorted { $0.createdAt > $1.createdAt }.prefix(5).map { $0.id }
precondition(collapsedTitles.count == 5 && Set(collapsedTitles.map { UUID(uuidString: $0.editId)! }) == Set(expectedRecent))
precondition(collapsedTitles.contains { $0.stringValue == longTitle })
precondition(panel.frame.height < delegate.prefs.dimensions.height)
print("COLLAPSED RECENT TEST: PASS")
var twoPrefs = delegate.prefs; twoPrefs.collapsedCount = 2
delegate.applyPreferences(twoPrefs)
precondition(root.doc.subviews.compactMap { $0 as? RowView }.filter { !$0.isHidden }.count == 2)
var fivePrefs = delegate.prefs; fivePrefs.collapsedCount = 5
delegate.applyPreferences(fivePrefs)
precondition(root.doc.subviews.compactMap { $0 as? RowView }.filter { !$0.isHidden }.count == 5)
print("COLLAPSED COUNT SETTING TEST: PASS")

root.setHovered(true)
content.layoutSubtreeIfNeeded()
precondition(panel.frame.height == delegate.prefs.dimensions.height && root.doc.frame.height > panel.frame.height)
print("AUTO FIT PASS: empty", emptySize, "single", single.size, "long list", panel.frame.size)
root.setHovered(false, animated: true)
RunLoop.main.run(until: Date().addingTimeInterval(0.95))
precondition(!root.isChromeVisible)

// 大列表占满最大高度时，hover 仍必须恢复内容（否则所有子视图 alpha 会停在 0 白屏）。
if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
    let forced = NSRect(x: panel.frame.minX, y: panel.frame.minY,
                        width: delegate.prefs.dimensions.width, height: delegate.prefs.dimensions.height)
    panel.setFrame(forced, display: false)
    root.layoutSubtreeIfNeeded()
    precondition(!root.isChromeVisible && panel.frame.size == delegate.prefs.dimensions)
    root.setHovered(true, animated: true)
    RunLoop.main.run(until: Date().addingTimeInterval(0.95))
    precondition(root.isChromeVisible)
    precondition(root.subviews.allSatisfy { $0 is SnapshotOverlayView || $0.alphaValue == 1 })
    print("HOVER FULL HEIGHT TEST: PASS")
    root.setHovered(false, animated: true)
    RunLoop.main.run(until: Date().addingTimeInterval(0.95))
    precondition(!root.isChromeVisible)
}

// --- 完成时间、标签和分栏 ---
let parsed = qtParseTags("写周报 #工作 #重要")
precondition(parsed.title == "写周报" && parsed.tags == ["工作", "重要"])
let inlineParsed = qtParseTags("写周报#工作")
precondition(inlineParsed.title == "写周报" && inlineParsed.tags == ["工作"])
let legacyTodoData = Data("[{\"title\":\"旧任务\",\"importance\":1,\"done\":true}]".utf8)
let decoded = try! JSONDecoder().decode([TodoItem].self, from: legacyTodoData)
precondition(decoded.count == 1 && decoded[0].tags.isEmpty && decoded[0].completedAt == nil)
let tagged = TodoItem(title: "写周报", deadline: nil, importance: .medium, tags: ["工作", "重要"])
Store.shared.debugAdd(tagged)
delegate.rebuild()
Store.shared.toggleDone(tagged.id)
let promoted = Store.shared.items.first { $0.id == tagged.id }!
precondition(promoted.done && promoted.completedAt != nil)
let stamp = promoted.completedAt!
delegate.root.viewSeg.selectedSegment = 3
delegate.perform(Selector(("viewChanged:")), with: delegate.root.viewSeg)
let dateGroup = delegate.root.doc.currentSpecs.first { $0.1.contains { $0.id == tagged.id } }
precondition(dateGroup?.0 == qtCompletionTitle(Calendar.current.startOfDay(for: stamp)))
precondition(delegate.root.doc.currentSpecs.flatMap { $0.1 }.allSatisfy { $0.done })
delegate.root.viewSeg.selectedSegment = 4
delegate.perform(Selector(("viewChanged:")), with: delegate.root.viewSeg)
let taggedInTagView = delegate.root.doc.currentSpecs.flatMap { $0.1 }.contains { $0.id == tagged.id }
precondition(!taggedInTagView)
precondition(delegate.root.doc.currentSpecs.flatMap { $0.1 }.allSatisfy { !$0.done })
delegate.root.viewSeg.selectedSegment = 0
delegate.perform(Selector(("viewChanged:")), with: delegate.root.viewSeg)
precondition(!delegate.root.doc.currentSpecs.flatMap { $0.1 }.contains { $0.id == tagged.id })
print("COMPLETION AND TAGS TEST: PASS")

// --- 完成日期折叠：今天默认展开，更早日期折叠，点击展开 ---
let dayNow = Calendar.current.startOfDay(for: Date())
let dayBefore = Calendar.current.date(byAdding: .day, value: -1, to: dayNow)!
let oldDone = TodoItem(title: "昨天已完成的任务", deadline: nil, importance: .medium, done: true, completedAt: dayBefore)
Store.shared.debugAdd(oldDone)
delegate.rebuild()
delegate.root.viewSeg.selectedSegment = 3
delegate.perform(Selector(("viewChanged:")), with: delegate.root.viewSeg)
delegate.root.setHovered(true)
let todayTitle = qtCompletionTitle(dayNow)
let yesterdayTitle = qtCompletionTitle(dayBefore)
precondition(!delegate.root.doc.collapsedSectionTitles.contains(todayTitle))
precondition(delegate.root.doc.collapsedSectionTitles.contains(yesterdayTitle))
func visibleDoneTitles() -> [String] {
    delegate.root.doc.subviews.compactMap { $0 as? RowView }.filter { !$0.isHidden }
        .flatMap { $0.subviews.compactMap { $0 as? TitleLabel } }.map { $0.stringValue }
}
let beforeFoldVisible = delegate.root.doc.subviews.compactMap { $0 as? RowView }.filter { !$0.isHidden }.count
precondition(visibleDoneTitles().contains(tagged.title) && !visibleDoneTitles().contains(oldDone.title))
let yesterdayHeader = delegate.root.doc.subviews.compactMap { $0 as? SectionHeaderLabel }.first { $0.stringValue.contains(yesterdayTitle) }
precondition(yesterdayHeader != nil)
yesterdayHeader!.onClick?()
let afterFoldVisible = delegate.root.doc.subviews.compactMap { $0 as? RowView }.filter { !$0.isHidden }.count
precondition(!delegate.root.doc.collapsedSectionTitles.contains(yesterdayTitle))
precondition(delegate.root.doc.collapsedSectionTitles.contains(todayTitle))
let yesterdayCount = delegate.root.doc.currentSpecs.first { $0.0 == yesterdayTitle }!.1.count
precondition(afterFoldVisible == yesterdayCount)
precondition(visibleDoneTitles().contains(oldDone.title) && !visibleDoneTitles().contains(tagged.title))
let yesterdayHeader2 = delegate.root.doc.subviews.compactMap { $0 as? SectionHeaderLabel }.first { $0.stringValue.contains(yesterdayTitle) }
yesterdayHeader2!.onClick?()
precondition(delegate.root.doc.collapsedSectionTitles.contains(yesterdayTitle))
precondition(delegate.root.doc.subviews.compactMap { $0 as? RowView }.filter { !$0.isHidden }.isEmpty)
delegate.root.viewSeg.selectedSegment = 0
delegate.perform(Selector(("viewChanged:")), with: delegate.root.viewSeg)
delegate.root.setHovered(false)
delegate.root.viewSeg.selectedSegment = 3
delegate.perform(Selector(("viewChanged:")), with: delegate.root.viewSeg)
precondition(!delegate.root.doc.collapsedSectionTitles.contains(todayTitle))
precondition(delegate.root.doc.collapsedSectionTitles.contains(yesterdayTitle))
delegate.root.viewSeg.selectedSegment = 0
delegate.perform(Selector(("viewChanged:")), with: delegate.root.viewSeg)
print("COMPLETED DAY FOLD TEST: PASS")
// --- 任务进度列表 ---
let progressTask = TodoItem(title: "进度测试任务", deadline: nil, importance: .medium)
Store.shared.debugAdd(progressTask)
delegate.rebuild()
let progressTitle = walkViews(content).compactMap { $0 as? TitleLabel }.first { $0.editId == progressTask.id.uuidString }!
progressTitle.onClick?(progressTitle.editId)
precondition(walkViews(content).compactMap { $0 as? ProgressDetailView }.count == 1)
let addField1 = walkViews(content).compactMap { $0 as? NSTextField }.first { $0.identifier?.rawValue == "addstep|" + progressTask.id.uuidString }!
addField1.stringValue = "收集材料"
_ = addField1.sendAction(addField1.action!, to: addField1.target)
let newStep = Store.shared.items.first { $0.id == progressTask.id }!.progress
precondition(newStep.count == 1 && newStep[0].title == "收集材料")
let stepCheck = walkViews(content).compactMap { $0 as? NSButton }.first { $0.identifier?.rawValue == "step|" + progressTask.id.uuidString + "|" + newStep[0].id.uuidString }!
stepCheck.performClick(nil)
precondition(Store.shared.items.first { $0.id == progressTask.id }!.progress[0].done)
precondition(walkViews(content).compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains("进度 1/1") })
let addField2 = walkViews(content).compactMap { $0 as? NSTextField }.first { $0.identifier?.rawValue == "addstep|" + progressTask.id.uuidString }!
addField2.stringValue = "提交审核"
_ = addField2.sendAction(addField2.action!, to: addField2.target)
precondition(Store.shared.items.first { $0.id == progressTask.id }!.progress.count == 2)
let collapseProgressTitle = walkViews(content).compactMap { $0 as? TitleLabel }.first { $0.editId == progressTask.id.uuidString }!
collapseProgressTitle.onClick?(collapseProgressTitle.editId)
precondition(walkViews(content).compactMap { $0 as? ProgressDetailView }.isEmpty)
print("PROGRESS TEST: PASS")
let accordionLabels = walkViews(content).compactMap { $0 as? TitleLabel }
precondition(accordionLabels.count >= 2 && accordionLabels[0].editId != accordionLabels[1].editId)
accordionLabels[0].onClick?(accordionLabels[0].editId)
accordionLabels[1].onClick?(accordionLabels[1].editId)
precondition(walkViews(content).compactMap { $0 as? ProgressDetailView }.count == 1)
print("SINGLE EXPANSION TEST: PASS")
// --- 归档不删除 ---
let archiveTask = TodoItem(title: "归档测试任务", deadline: nil, importance: .medium)
Store.shared.debugAdd(archiveTask)
delegate.rebuild()
let archiveButton = delegate.rowMenu(for: archiveTask.id.uuidString)!.item(withTitle: "归档")!
_ = NSApp.sendAction(archiveButton.action!, to: archiveButton.target, from: archiveButton)
let archivedItem = Store.shared.items.first { $0.id == archiveTask.id }!
precondition(archivedItem.archived && archivedItem.archivedAt != nil && Store.shared.items.contains { $0.id == archiveTask.id })
precondition(!delegate.root.doc.currentSpecs.flatMap { $0.1 }.contains { $0.id == archiveTask.id })
delegate.root.viewSeg.selectedSegment = 5
delegate.perform(Selector(("viewChanged:")), with: delegate.root.viewSeg)
precondition(delegate.root.doc.currentSpecs.flatMap { $0.1 }.contains { $0.id == archiveTask.id })
let restoreButton = delegate.rowMenu(for: archiveTask.id.uuidString)!.item(withTitle: "恢复")!
_ = NSApp.sendAction(restoreButton.action!, to: restoreButton.target, from: restoreButton)
precondition(!Store.shared.items.first { $0.id == archiveTask.id }!.archived)
delegate.root.viewSeg.selectedSegment = 0
delegate.perform(Selector(("viewChanged:")), with: delegate.root.viewSeg)
precondition(delegate.root.doc.currentSpecs.flatMap { $0.1 }.contains { $0.id == archiveTask.id })
print("ARCHIVE TEST: PASS")
// --- 界面操作与悬停也触发同步 ---
RunLoop.main.run(until: Date().addingTimeInterval(0.5))
let rcBeforeView = SyncManager.shared.requestCount
delegate.root.viewSeg.selectedSegment = 1
delegate.perform(Selector(("viewChanged:")), with: delegate.root.viewSeg)
precondition(SyncManager.shared.requestCount == rcBeforeView + 1)
delegate.root.viewSeg.selectedSegment = 0
delegate.perform(Selector(("viewChanged:")), with: delegate.root.viewSeg)
print("SYNC ACTION TRIGGER TEST: PASS")
RunLoop.main.run(until: Date().addingTimeInterval(0.5))
let rcBeforeHoverIn = SyncManager.shared.requestCount
delegate.root.setHovered(true)
precondition(delegate.root.isChromeVisible)
precondition(SyncManager.shared.requestCount == rcBeforeHoverIn + 1)
RunLoop.main.run(until: Date().addingTimeInterval(0.5))
let rcBeforeHoverOut = SyncManager.shared.requestCount
delegate.root.setHovered(false)
precondition(!delegate.root.isChromeVisible)
precondition(SyncManager.shared.requestCount == rcBeforeHoverOut + 1)
print("SYNC HOVER TRIGGER TEST: PASS")
// --- 启用浮窗开关 ---
panel.orderFront(nil)
precondition(panel.isVisible && delegate.prefs.floatingWindow)
var hiddenFloat = delegate.prefs
hiddenFloat.floatingWindow = false
delegate.applyPreferences(hiddenFloat)
precondition(!panel.isVisible)
delegate.root.setTemporaryVisible(true)
precondition(delegate.root.isChromeVisible)
delegate.root.setTemporaryVisible(false)
precondition(!delegate.root.isChromeVisible)
var shownFloat = delegate.prefs
shownFloat.floatingWindow = true
delegate.applyPreferences(shownFloat)
precondition(panel.isVisible)
print("FLOATING WINDOW TOGGLE TEST: PASS")
// --- 设置页融入原窗口 ---
let visibleBeforeSettings = NSApp.windows.filter { $0.isVisible }.count
delegate.perform(Selector(("showSettings")))
precondition(panel.isVisible && panel.contentView is SettingsView)
precondition(NSApp.windows.filter { $0.isVisible }.count == visibleBeforeSettings)
precondition(panel.frame.size == NSSize(width: 420, height: 540))
precondition(delegate.prefs.dimensions == NSSize(width: 420, height: 540))
let embTabs = walkViews(panel.contentView!).compactMap { $0 as? NSSegmentedControl }.first!
precondition(embTabs.segmentCount == 6 && embTabs.label(forSegment: 2) == "浮窗" && embTabs.label(forSegment: 4) == "标签" && embTabs.label(forSegment: 5) == "关于")
precondition(walkViews(panel.contentView!).compactMap { $0 as? NSSlider }.contains { $0.maxValue == 20 })
let embeddedGuide = walkViews(panel.contentView!).compactMap { $0 as? NSButton }.first { $0.title.contains("部署指南") }!
_ = embeddedGuide.sendAction(embeddedGuide.action!, to: embeddedGuide.target)
precondition(panel.contentView is ServerGuideView)
let guideBack = walkViews(panel.contentView!).compactMap { $0 as? NSButton }.first { $0.title == "返回" }!
_ = guideBack.sendAction(guideBack.action!, to: guideBack.target)
precondition(panel.contentView is SettingsView)
let settingsBack = walkViews(panel.contentView!).compactMap { $0 as? NSButton }.first { $0.title == "返回" }!
precondition(settingsBack.toolTip == "返回待办")
_ = settingsBack.sendAction(settingsBack.action!, to: settingsBack.target)
precondition(panel.contentView === delegate.root && panel.isVisible)
print("EMBEDDED SETTINGS TEST: PASS")

// --- 自动标签规则 ---
let autoRuleWork = TagRule(tag: "工作", terms: ["会议", "项目"], fields: ["title", "progress"])
let autoRuleProgress = TagRule(tag: "进度", terms: ["清单"], fields: ["progress"])
precondition(qtAutoTagNames(title: "准备会议材料", progress: [], rules: [autoRuleWork]).contains("工作"))
precondition(qtAutoTagNames(title: "普通任务", progress: [ProgressStep(title: "整理清单")], rules: [autoRuleWork, autoRuleProgress]).contains("进度"))
precondition(!qtAutoTagNames(title: "普通任务", progress: [ProgressStep(title: "整理清单")], rules: [autoRuleWork]).contains("工作"))
precondition(qtAutoTagNames(title: "Project Review", progress: [], rules: [TagRule(tag: "英文", terms: ["project"], fields: ["title"])]).contains("英文"))
precondition(qtAutoTagNames(title: "整理会议纪要", progress: [], rules: [TagRule(tag: "工作", terms: ["会议"], fields: ["title", "progress"])]).contains("工作"))
precondition(qtNormalizeTagRules([autoRuleWork, TagRule(tag: "工作", terms: ["其他"], fields: ["title"])]).count == 1)
precondition(qtNormalizeTagRules([TagRule(tag: "无效", terms: ["x"], fields: [])]).isEmpty)
print("AUTO TAG RULES TEST: PASS")


// --- 收件箱模型 JSON 字段（与 /api/inbox 对应） ---
let inboxProbeData = #"{"id":"i1","token":"tok_1234567890","from":"alice","kind":"tag","title":"","tag":"工作","count":2,"at":1.0,"expiresAt":9999999999}"#.data(using: .utf8)!
let inboxProbe = try! JSONDecoder().decode(InboxItem.self, from: inboxProbeData)
precondition(inboxProbe.kind == "tag" && inboxProbe.tag == "工作" && inboxProbe.count == 2 && inboxProbe.from == "alice")
var prefFriendsProbe = Prefs(); prefFriendsProbe.shareFriends = ["bob"]
precondition(try! JSONDecoder().decode(Prefs.self, from: JSONEncoder().encode(prefFriendsProbe)).shareFriends == ["bob"])
print("INBOX MODEL TEST: PASS")
