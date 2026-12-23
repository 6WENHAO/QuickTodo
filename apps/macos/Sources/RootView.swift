import AppKit

private func iconButton(_ name: String, _ hint: String) -> NSButton {
    let b = NSButton(image: NSImage(systemSymbolName: name, accessibilityDescription: hint)!, target: nil, action: nil)
    b.isBordered = false
    b.toolTip = hint
    b.imageScaling = .scaleProportionallyDown
    b.symbolConfiguration = .init(pointSize: 16, weight: .medium)
    b.focusRingType = .none
    return b
}

final class RootView: NSView {
    var prefs = Prefs()
    private let heading = NSTextField(labelWithString: "我的待办")
    private let composer = NSView()
    private let divider = NSView()
    private let mark = NSImageView()
    let settingsBtn = iconButton("gearshape", "设置")
    let pinBtn = iconButton("pin", "总在最前")
    let submit = iconButton("plus.circle.fill", "添加待办")
    let cancel = iconButton("xmark", "取消编辑 · Esc")
    let titleField = EscTextField(string: "")
    let deadlinePicker = NSDatePicker()
    let hasDate = NSButton(checkboxWithTitle: "截止", target: nil, action: nil)
    let impSeg = NSSegmentedControl(labels: ["高", "中", "低"], trackingMode: .selectOne, target: nil, action: nil)
    let dlSeg = NSSegmentedControl(labels: ["无", "今天", "明天", "一周"], trackingMode: .selectOne, target: nil, action: nil)
    let viewSeg = NSSegmentedControl(labels: ["截止", "重要", "时间", "完成", "标签", "归档"], trackingMode: .selectOne, target: nil, action: nil)
    let scrollView = NSScrollView()
    let doc = SectionDoc()
    let countLabel = NSTextField(labelWithString: "")
    let clearBtn = NSButton(title: "归档已完成", target: nil, action: nil)
    let inboxBtn = NSButton(title: "收件箱", target: nil, action: nil)
    private(set) var hovered = false
    private(set) var temporaryVisible = false
    private var editingComposer = false
    private var hoverTracking: NSTrackingArea?
    private var resizeTimer: Timer?
    private var revealing = false
    private var colorTransition: (fromBg: NSColor, toBg: NSColor, fromBorder: NSColor, toBorder: NSColor)?
    private var snapshotOverlay: NSView?
    var isChromeVisible: Bool { !prefs.autoHide || hovered || editingComposer || temporaryVisible }
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 19
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        heading.font = .systemFont(ofSize: 19, weight: .bold)
        countLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        mark.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)
        mark.symbolConfiguration = .init(pointSize: 22, weight: .semibold)
        composer.wantsLayer = true
        composer.layer?.cornerRadius = 13
        composer.layer?.borderWidth = 1
        divider.wantsLayer = true
        titleField.placeholderString = "添加待办，按回车保存"
        titleField.isBezeled = false
        titleField.isBordered = false
        titleField.drawsBackground = false
        titleField.focusRingType = .none
        titleField.usesSingleLineMode = true
        titleField.cell?.isScrollable = true
        (titleField.cell as? NSTextFieldCell)?.sendsActionOnEndEditing = false
        submit.symbolConfiguration = .init(pointSize: 23, weight: .medium)
        for seg in [impSeg, dlSeg, viewSeg] {
            seg.controlSize = .small
            seg.segmentDistribution = .fillEqually
            seg.selectedSegment = 1
        }
        impSeg.toolTip = "重要程度"
        dlSeg.toolTip = "截止日期"
        viewSeg.toolTip = "列表分组（可按完成日期、标签或归档）"
        deadlinePicker.datePickerElements = .yearMonthDay
        deadlinePicker.datePickerStyle = .textFieldAndStepper
        deadlinePicker.controlSize = .small
        hasDate.controlSize = .small
        hasDate.target = self
        hasDate.action = #selector(dateToggle)
        scrollView.drawsBackground = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.documentView = doc
        clearBtn.isBordered = false
        clearBtn.font = .systemFont(ofSize: 12, weight: .medium)
        inboxBtn.isBordered = false
        inboxBtn.font = .systemFont(ofSize: 11.5, weight: .medium)
        inboxBtn.toolTip = "收到的分享"
        for v: NSView in [mark, heading, countLabel, settingsBtn, pinBtn, inboxBtn, composer, titleField, submit, cancel, impSeg, dlSeg, hasDate, deadlinePicker, scrollView, divider, viewSeg, clearBtn] { addSubview(v) }
        for v in subviews { v.focusRingType = .none }
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func dateToggle() { deadlinePicker.isEnabled = hasDate.state == .on }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTracking { removeTrackingArea(hoverTracking) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverTracking = area
    }

    override func mouseEntered(with event: NSEvent) { setHovered(true, animated: true) }
    override func mouseExited(with event: NSEvent) { setHovered(false, animated: true) }

    func setHovered(_ on: Bool, animated: Bool = false) {
        guard hovered != on else { return }
        let wasVisible = isChromeVisible
        hovered = on
        guard wasVisible != isChromeVisible else { return }
        let animate = animated && prefs.shrinkOnExit && prefs.animateResize
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animate && on {
            snapshotOverlay?.removeFromSuperview()
            snapshotOverlay = nil
            let views = subviews.filter { !($0 is SnapshotOverlayView) }
            // 文字淡出与窗口放大同时开始；主界面等文字彻底消失后再渐入。
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.20
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                for view in views { view.animator().alphaValue = 0 }
            }
            fitPanel(animated: true)
        } else {
            if animate { resetContentAlpha(); presentSnapshotFade() }
            syncPresentation(animated: animate)
        }
    }

    private func resetContentAlpha() {
        for view in subviews where !(view is SnapshotOverlayView) {
            view.layer?.removeAllAnimations()
            view.alphaValue = 1
        }
    }

    private func fadeContentIn() {
        let views = subviews.filter { !($0 is SnapshotOverlayView) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.20
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            for view in views { view.animator().alphaValue = 1 }
        }
    }

    /// 窗口重新显示时按实际鼠标位置校正悬停态（不依赖鼠标移动事件）。
    func refreshHoverState() {
        let inside = window.map { $0.frame.contains(NSEvent.mouseLocation) } ?? false
        setHovered(inside)
    }

    func setComposerEditing(_ on: Bool) {
        editingComposer = on
        syncPresentation()
    }

    /// 关闭浮窗后，从菜单栏图标临时弹出的待办窗口需要强制展示完整界面。
    func setTemporaryVisible(_ on: Bool) {
        guard temporaryVisible != on else { return }
        temporaryVisible = on
        syncPresentation()
    }

    func syncPresentation(animated: Bool = false) {
        let show = isChromeVisible
        let p = prefs
        let edit = editingComposer
        // 只调底色，不改变文字、复选框或窗口本身的透明度。
        let targetBg = p.surface.withAlphaComponent(show ? 1 : CGFloat(p.opacity) / 100)
        let targetBorder = p.ink.withAlphaComponent(show ? 0.12 : 0.05)
        if animated {
            let fromBg = layer?.backgroundColor.flatMap { NSColor(cgColor: $0) } ?? targetBg
            let fromBorder = layer?.borderColor.flatMap { NSColor(cgColor: $0) } ?? targetBorder
            colorTransition = (fromBg, targetBg, fromBorder, targetBorder)
        } else {
            colorTransition = nil
            layer?.backgroundColor = targetBg.cgColor
            layer?.borderColor = targetBorder.cgColor
        }
        window?.hasShadow = show
        for v: NSView in [mark, heading, countLabel, settingsBtn, pinBtn, inboxBtn, composer, titleField, submit, impSeg, divider, viewSeg, clearBtn] { v.isHidden = !show }
        for v: NSView in [cancel, hasDate, deadlinePicker] { v.isHidden = !edit }
        dlSeg.isHidden = !show || edit
        dateToggle()
        heading.stringValue = edit ? "编辑待办" : "我的待办"
        heading.textColor = p.ink
        mark.contentTintColor = p.tint
        countLabel.textColor = p.tint
        composer.layer?.backgroundColor = p.card.cgColor
        composer.layer?.borderColor = p.tint.withAlphaComponent(edit ? 0.85 : 0.23).cgColor
        divider.layer?.backgroundColor = p.ink.withAlphaComponent(0.12).cgColor
        titleField.font = .systemFont(ofSize: CGFloat(min(p.fontSize, 17)))
        titleField.textColor = p.ink
        settingsBtn.contentTintColor = p.muted
        pinBtn.image = NSImage(systemSymbolName: p.top ? "pin.fill" : "pin", accessibilityDescription: "总在最前")
        pinBtn.contentTintColor = p.top ? p.tint : p.muted
        submit.contentTintColor = p.tint
        submit.toolTip = edit ? "保存修改" : "添加待办"
        submit.image = NSImage(systemSymbolName: edit ? "checkmark.circle.fill" : "plus.circle.fill", accessibilityDescription: submit.toolTip)
        cancel.contentTintColor = p.muted
        clearBtn.contentTintColor = p.muted
        inboxBtn.contentTintColor = p.muted
        scrollView.hasVerticalScroller = show
        doc.showDetails(show)
        fitPanel(animated: animated)
        needsLayout = true
        // 悬停、编辑态与设置变化等界面动作也触发同步。
        SyncManager.shared.requestSync()
    }

    // 按实际换行高度调整窗口本身，固定右上角，展开时不挤出屏幕。
    func fitPanel(animated: Bool = false) {
        let cancelledReveal = revealing && resizeTimer != nil
        resizeTimer?.invalidate()
        resizeTimer = nil
        revealing = false
        // 展开动画被重建/设置变更打断时，不能把内容永远留在淡出后的 alpha 0。
        if cancelledReveal { resetContentAlpha() }
        guard let window else { return }
        let frame = window.frame
        var size = prefs.dimensions
        if temporaryVisible { size.height += qtStatusArrowHeight }
        if !isChromeVisible && prefs.shrinkOnExit {
            let width = doc.readingWidth(limit: size.width - 12) + 12
            size = NSSize(width: width, height: min(size.height, max(28, ceil(doc.contentHeight(width: width - 12)) + 12)))
        }
        guard frame.size != size else {
            if animated && isChromeVisible {
                // 大列表时收起高度已经达到最大高度：没有可做的尺寸动画，
                // 但 setHovered 已启动内容淡出，必须立刻把 alpha 恢复，否则白屏。
                syncPresentation()
                resetContentAlpha()
            }
            return
        }
        var rect = NSRect(x: frame.maxX - size.width, y: frame.maxY - size.height, width: size.width, height: size.height)
        if let screen = window.screen?.visibleFrame {
            rect.origin.x = max(screen.minX, min(rect.minX, screen.maxX - size.width))
            rect.origin.y = max(screen.minY, min(rect.minY, screen.maxY - size.height))
        }
        guard animated else { window.setFrame(rect, display: false); return }
        revealing = isChromeVisible
        if colorTransition == nil {
            let toBg = prefs.surface.withAlphaComponent(isChromeVisible ? 1 : CGFloat(prefs.opacity) / 100)
            let toBorder = prefs.ink.withAlphaComponent(isChromeVisible ? 0.12 : 0.05)
            let fromBg = layer?.backgroundColor.flatMap { NSColor(cgColor: $0) } ?? toBg
            let fromBorder = layer?.borderColor.flatMap { NSColor(cgColor: $0) } ?? toBorder
            colorTransition = (fromBg, toBg, fromBorder, toBorder)
        }
        let start = ProcessInfo.processInfo.systemUptime
        let target = rect
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self, weak window] timer in
            guard let self, let window, self.resizeTimer === timer else { timer.invalidate(); return }
            let t = min(1, (ProcessInfo.processInfo.systemUptime - start) / 0.20)
            let ease = t * t * (3 - 2 * t)
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + ((b - a) * ease).rounded() }
            let next = NSRect(x: mix(frame.minX, target.minX), y: mix(frame.minY, target.minY),
                              width: mix(frame.width, target.width), height: mix(frame.height, target.height))
            window.setFrame(t == 1 ? target : next, display: true)
            self.applyColorProgress(ease)
            if t == 1 && self.resizeTimer === timer {
                timer.invalidate()
                self.resizeTimer = nil
                if self.revealing {
                    self.syncPresentation()
                    self.fadeContentIn()
                } else { self.colorTransition = nil }
            }
        }
        resizeTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    // 取当前内容快照做交叉淡化，只改变 alpha，不参与或改写任何布局几何。
    private func presentSnapshotFade() {
        guard bounds.width > 1, bounds.height > 1,
              let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return }
        cacheDisplay(in: bounds, to: rep)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(rep)
        snapshotOverlay?.removeFromSuperview()
        let overlay = SnapshotOverlayView(frame: bounds)
        overlay.image = image
        overlay.imageScaling = .scaleNone
        overlay.autoresizingMask = []
        addSubview(overlay, positioned: .above, relativeTo: nil)
        snapshotOverlay = overlay
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.20
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            overlay.animator().alphaValue = 0
        }, completionHandler: { [weak self, weak overlay] in
            overlay?.removeFromSuperview()
            if self?.snapshotOverlay === overlay { self?.snapshotOverlay = nil }
        })
    }

    private func applyColorProgress(_ t: CGFloat) {
        guard let c = colorTransition else { return }
        func blend(_ a: NSColor, _ b: NSColor) -> NSColor {
            let x = a.usingColorSpace(.sRGB) ?? a
            let y = b.usingColorSpace(.sRGB) ?? b
            return NSColor(srgbRed: x.redComponent + (y.redComponent - x.redComponent) * t,
                           green: x.greenComponent + (y.greenComponent - x.greenComponent) * t,
                           blue: x.blueComponent + (y.blueComponent - x.blueComponent) * t,
                           alpha: x.alphaComponent + (y.alphaComponent - x.alphaComponent) * t)
        }
        layer?.backgroundColor = blend(c.fromBg, c.toBg).cgColor
        layer?.borderColor = blend(c.fromBorder, c.toBorder).cgColor
    }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        let show = isChromeVisible && !revealing
        if show {
            mark.frame = NSRect(x: 16, y: 14, width: 26, height: 26)
            heading.frame = NSRect(x: 47, y: 14, width: 89, height: 26)
            countLabel.frame = NSRect(x: 140, y: 19, width: w - 280, height: 18)
            inboxBtn.frame = NSRect(x: w - 135, y: 17, width: 50, height: 24)
            settingsBtn.frame = NSRect(x: w-45, y: 12, width: 32, height: 30)
            pinBtn.frame = settingsBtn.frame.offsetBy(dx: -34, dy: 0)
            composer.frame = NSRect(x: 13, y: 53, width: w-26, height: 82)
            titleField.frame = NSRect(x: 25, y: 65, width: w - (editingComposer ? 105 : 78), height: 23)
            submit.frame = NSRect(x: w-51, y: 59, width: 32, height: 32)
            cancel.frame = NSRect(x: w-79, y: 60, width: 28, height: 30)
            impSeg.frame = NSRect(x: 23, y: 98, width: 101, height: 26)
            dlSeg.frame = NSRect(x: w-203, y: 98, width: 180, height: 26)
            hasDate.frame = NSRect(x: w-210, y: 99, width: 56, height: 23)
            deadlinePicker.frame = NSRect(x: w-151, y: 98, width: 126, height: 25)
            divider.frame = NSRect(x: 16, y: h-47, width: w-32, height: 1)
            viewSeg.frame = NSRect(x: 15, y: h-37, width: min(258, max(170, w - 132)), height: 26)
            clearBtn.frame = NSRect(x: w-108, y: h-36, width: 95, height: 24)
        }
        scrollView.frame = NSRect(x: 6, y: show ? 142 : 6, width: w-12, height: max(1, h - (show ? 192 : 12)))
        let clip = scrollView.contentView.bounds.size
        doc.frame = NSRect(x: 0, y: 0, width: clip.width, height: max(doc.contentHeight(width: clip.width), clip.height))
        doc.layoutContent(width: clip.width)
    }
}

final class SnapshotOverlayView: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

let qtStatusArrowHeight: CGFloat = 12

/// 图标弹窗上边缘中间指向菜单栏图标的小尖。
final class StatusPopupArrowView: NSView {
    weak var rootView: RootView?
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let p = rootView?.prefs else { return }
        let mid = bounds.midX
        let top = qtStatusArrowHeight
        let half = bounds.width / 2 - 1
        let shape = NSBezierPath()
        shape.move(to: NSPoint(x: mid - half, y: top))
        shape.curve(to: NSPoint(x: mid, y: 0),
                    controlPoint1: NSPoint(x: mid - half * 0.52, y: top),
                    controlPoint2: NSPoint(x: mid - half * 0.22, y: 4))
        shape.curve(to: NSPoint(x: mid + half, y: top),
                    controlPoint1: NSPoint(x: mid + half * 0.22, y: 4),
                    controlPoint2: NSPoint(x: mid + half * 0.52, y: top))
        shape.line(to: NSPoint(x: mid + half, y: bounds.height))
        shape.line(to: NSPoint(x: mid - half, y: bounds.height))
        shape.close()
        p.surface.setFill()
        shape.fill()
        let edge = NSBezierPath()
        edge.move(to: NSPoint(x: mid - half, y: top))
        edge.curve(to: NSPoint(x: mid, y: 0),
                   controlPoint1: NSPoint(x: mid - half * 0.52, y: top),
                   controlPoint2: NSPoint(x: mid - half * 0.22, y: 4))
        edge.curve(to: NSPoint(x: mid + half, y: top),
                   controlPoint1: NSPoint(x: mid + half * 0.22, y: 4),
                   controlPoint2: NSPoint(x: mid + half * 0.52, y: top))
        edge.lineWidth = 1
        edge.lineCapStyle = .round
        p.ink.withAlphaComponent(0.12).setStroke()
        edge.stroke()
    }
}

/// 从菜单栏图标弹出的待办窗口：上方留出箭头区域，里面再放原来的 420×540 RootView。
final class StatusPopupHostView: NSView {
    let rootView: RootView
    private(set) var hostedView: NSView
    private let arrow = StatusPopupArrowView()
    override var isFlipped: Bool { true }
    override init(frame: NSRect) { fatalError("use init(root:)") }
    init(root: RootView) {
        self.rootView = root
        self.hostedView = root
        let content = root.prefs.dimensions
        super.init(frame: NSRect(x: 0, y: 0, width: content.width, height: content.height + qtStatusArrowHeight))
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        addSubview(root)
        arrow.rootView = root
        addSubview(arrow)
        layoutPopup()
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        layoutPopup()
    }

    /// 弹窗模式下从待办切到设置 / 部署指南时，继续用同一个带箭头的 host 承载内容。
    func setContent(_ view: NSView) {
        guard view !== hostedView else { return }
        hostedView.removeFromSuperview()
        hostedView = view
        addSubview(view, positioned: .below, relativeTo: arrow)
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    private func layoutPopup() {
        hostedView.frame = NSRect(x: 0, y: qtStatusArrowHeight, width: bounds.width, height: max(0, bounds.height - qtStatusArrowHeight))
        let aw: CGFloat = 42
        arrow.frame = NSRect(x: (bounds.width - aw) / 2, y: 0, width: aw, height: qtStatusArrowHeight + 6)
    }
    func refreshAppearance() { arrow.needsDisplay = true; needsDisplay = true }

    /// 内容层整体缩放：以顶部中央的箭头尖为固定点，不改变 layout / bounds。
    func scaleTransform(_ scale: CGFloat) -> CGAffineTransform {
        let anchor = layer?.anchorPoint ?? .zero
        let center = CGPoint(x: bounds.width * anchor.x, y: bounds.height * anchor.y)
        // AppKit 的 layer anchorPoint 是 (0,0)；实测经过 geometryFlipped 后，
        // 让缩放轴心固定在窗口顶部的坐标应取 bounds.height（不是 0）。
        let topCenter = CGPoint(x: bounds.midX, y: bounds.height)
        var t = CGAffineTransform(scaleX: scale, y: scale)
        t.tx = (1 - scale) * (topCenter.x - center.x)
        t.ty = (1 - scale) * (topCenter.y - center.y)
        return t
    }

    func setScale(_ scale: CGFloat) { layer?.setAffineTransform(scaleTransform(scale)) }

    private static let scaleAnimationKey = "quicktodo.popup.scale"
    private static let opacityAnimationKey = "quicktodo.popup.opacity"
    static let openDuration: CFTimeInterval = 0.24
    static let closeDuration: CFTimeInterval = 0.18

    /// Core Animation 合成器驱动：不经过逐帧主线程 Timer，也不改动 layout。
    func beginOpenAnimation() {
        guard let layer else { return }
        layer.removeAnimation(forKey: Self.scaleAnimationKey)
        layer.removeAnimation(forKey: Self.opacityAnimationKey)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.setAffineTransform(scaleTransform(1))
        layer.opacity = 1
        let scale = CABasicAnimation(keyPath: "transform")
        scale.fromValue = NSValue(caTransform3D: CATransform3DMakeAffineTransform(scaleTransform(0.10)))
        scale.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        scale.duration = Self.openDuration
        scale.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 0.84, 0.44, 1.0)
        layer.add(scale, forKey: Self.scaleAnimationKey)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = Self.openDuration
        fade.timingFunction = scale.timingFunction
        layer.add(fade, forKey: Self.opacityAnimationKey)
        CATransaction.commit()
    }

    /// 返回收尾定时器需要的时长。
    func beginCloseAnimation() -> CFTimeInterval {
        guard let layer else { return 0 }
        let fromTransform = layer.presentation()?.transform ?? layer.transform
        let fromOpacity = layer.presentation()?.opacity ?? layer.opacity
        layer.removeAnimation(forKey: Self.scaleAnimationKey)
        layer.removeAnimation(forKey: Self.opacityAnimationKey)
        let target = CATransform3DMakeAffineTransform(scaleTransform(0.10))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.setAffineTransform(scaleTransform(0.10))
        layer.opacity = 0
        let scale = CABasicAnimation(keyPath: "transform")
        scale.fromValue = NSValue(caTransform3D: fromTransform)
        scale.toValue = NSValue(caTransform3D: target)
        scale.duration = Self.closeDuration
        scale.timingFunction = CAMediaTimingFunction(controlPoints: 0.55, 0.0, 0.9, 0.6)
        layer.add(scale, forKey: Self.scaleAnimationKey)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = fromOpacity
        fade.toValue = 0
        fade.duration = Self.closeDuration
        fade.timingFunction = scale.timingFunction
        layer.add(fade, forKey: Self.opacityAnimationKey)
        CATransaction.commit()
        return Self.closeDuration
    }

    func resetScaleAnimation() {
        layer?.removeAnimation(forKey: Self.scaleAnimationKey)
        layer?.removeAnimation(forKey: Self.opacityAnimationKey)
        layer?.opacity = 1
        setScale(1)
    }
}