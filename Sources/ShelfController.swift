import AppKit
import Quartz

final class ShelfPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 116, height: 300),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isMovableByWindowBackground = false
        animationBehavior = .none
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Owns the shelf window: where it sits, when it shows, hides or tucks away.
final class ShelfController: NSObject {
    static let shared = ShelfController()

    enum Mode { case hidden, shown, peek }

    let panel = ShelfPanel()
    let view = ShelfView(frame: NSRect(x: 0, y: 0, width: 116, height: 300))
    private(set) var mode: Mode = .hidden

    var isDraggingOut = false
    private var externalDrag = false
    private var shownByDrag = false
    private var modeBeforeDrag: Mode = .hidden
    private var suppressedForDrag = false
    private var dropDuringDrag = false
    private var lastFn = false
    private var isInside = false
    private var shownManually = false
    private var idleTimer: Timer?
    private var screen: NSScreen = NSScreen.main ?? NSScreen.screens[0]
    private var cursorAnchor: NSPoint?
    private var animationID = 0

    var edge: ShelfEdge { Prefs.edge }
    var innerEdge: NSRectEdge { edge == .left ? .maxX : .minX }

    func setup() {
        view.controller = self
        panel.contentView = view
        panel.appearance = Prefs.theme.appearance
        NotificationCenter.default.addObserver(self, selector: #selector(itemsChanged), name: .shelfItemsChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(screensChanged), name: NSWorkspace.didWakeNotification, object: nil)
    }

    // MARK: Geometry

    private func targetScreen() -> NSScreen {
        if Prefs.screenChoice == .main { return NSScreen.screens.first ?? screen }
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main ?? screen
    }

    private func frame(for mode: Mode) -> NSRect {
        let vf = screen.visibleFrame
        let m = ShelfMetrics.current()
        let margin: CGFloat = 20
        let maxH = vf.height - margin * 2
        let h: CGFloat = Prefs.heightMode == .biggest ? maxH : min(maxH, max(190, view.preferredHeight))
        let frac = CGFloat(min(1, max(0, Prefs.verticalPos)))

        if mode == .peek {
            let current = panel.frame
            let cy = (current.height > 0 && self.mode != .hidden) ? current.midY : vf.minY + margin + (maxH - h) * frac + h / 2
            let ph: CGFloat = 76, pw: CGFloat = 14
            let x = edge == .left ? vf.minX : vf.maxX - pw
            return NSRect(x: x, y: min(vf.maxY - ph, max(vf.minY, cy - ph / 2)), width: pw, height: ph)
        }

        if let c = cursorAnchor {
            var x = c.x + 36
            if x + m.width > vf.maxX - 8 { x = c.x - 36 - m.width }
            let y = min(vf.maxY - h - 8, max(vf.minY + 8, c.y - h / 2))
            return NSRect(x: max(vf.minX + 8, x), y: y, width: m.width, height: h)
        }

        let x = edge == .left ? vf.minX + 8 : vf.maxX - m.width - 8
        let y = vf.minY + margin + (maxH - h) * frac
        return NSRect(x: x, y: y, width: m.width, height: h)
    }

    private func offscreen(_ f: NSRect) -> NSRect {
        var r = f
        if cursorAnchor != nil {
            r = f.insetBy(dx: f.width * 0.04, dy: f.height * 0.04)
        } else {
            r.origin.x += edge == .left ? -40 : 40
        }
        return r
    }

    private func animate(to f: NSRect, alpha: CGFloat, duration: TimeInterval = 0.24, completion: (() -> Void)? = nil) {
        animationID += 1
        let id = animationID
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            ctx.allowsImplicitAnimation = true
            panel.animator().setFrame(f, display: true)
            panel.animator().alphaValue = alpha
        }, completionHandler: { [weak self] in
            guard let self, self.animationID == id else { return }
            self.panel.invalidateShadow()
            completion?()
        })
    }

    // MARK: Show / hide

    func toggle() {
        if mode == .shown { hide() } else { show(manual: true) }
    }

    func show(manual: Bool = false, atCursor: NSPoint? = nil) {
        if mode == .hidden { screen = targetScreen() }
        cursorAnchor = atCursor ?? (mode == .shown ? cursorAnchor : nil)
        shownManually = manual
        panel.appearance = Prefs.theme.appearance
        let wasHidden = mode == .hidden || !panel.isVisible
        view.setPeeking(false)
        view.reload(animated: false)
        let target = frame(for: .shown)
        if wasHidden {
            panel.setFrame(offscreen(target), display: false)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        mode = .shown
        animate(to: target, alpha: 1)
        scheduleIdle()
    }

    func hide() {
        guard mode != .hidden else { return }
        idleTimer?.invalidate()
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { QLPreviewPanel.shared().orderOut(nil) }
        let fromPeek = mode == .peek
        mode = .hidden
        shownManually = false
        let end = fromPeek ? panel.frame.offsetBy(dx: edge == .left ? -14 : 14, dy: 0) : offscreen(panel.frame)
        animate(to: end, alpha: 0, duration: 0.2) { [weak self] in
            guard let self, self.mode == .hidden else { return }
            self.panel.orderOut(nil)
            self.cursorAnchor = nil
        }
    }

    func peek() {
        guard mode != .peek else { return }
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { return }
        cursorAnchor = nil
        if mode == .hidden { screen = targetScreen() }
        let target = frame(for: .peek)
        if mode == .hidden || !panel.isVisible {
            view.setPeeking(true)
            panel.setFrame(target.offsetBy(dx: edge == .left ? -14 : 14, dy: 0), display: false)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        mode = .peek
        view.setPeeking(true)
        animate(to: target, alpha: 1, duration: 0.22)
    }

    /// Re-applies size/position after items or settings change.
    func relayout(animated: Bool = true) {
        panel.appearance = Prefs.theme.appearance
        view.reload(animated: animated)
        switch mode {
        case .hidden: break
        case .shown:
            let f = frame(for: .shown)
            if f != panel.frame { animated ? animate(to: f, alpha: 1, duration: 0.2) : panel.setFrame(f, display: true) }
        case .peek:
            panel.setFrame(frame(for: .peek), display: true)
        }
    }

    @objc private func itemsChanged() {
        relayout(animated: true)
        StatusBarController.shared.updateIcon()
        if ItemStore.shared.items.isEmpty, mode == .peek, Prefs.hideWhenEmpty { hide() }
        scheduleIdle()
    }

    @objc private func screensChanged() {
        if !NSScreen.screens.contains(screen) { screen = targetScreen() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.relayout(animated: false) }
    }

    func finishedMoving() {
        let f = panel.frame
        let center = NSPoint(x: f.midX, y: f.midY)
        let s = NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) } ?? screen
        screen = s
        cursorAnchor = nil
        let vf = s.visibleFrame
        let margin: CGFloat = 20
        let room = vf.height - margin * 2 - f.height
        let frac = room > 0 ? (f.minY - vf.minY - margin) / room : 0.5
        let newEdge: ShelfEdge = center.x < vf.midX ? .left : .right
        Prefs.verticalPos = Double(min(1, max(0, frac)))
        if Prefs.edge != newEdge { Prefs.edge = newEdge }
        relayout(animated: true)
    }

    // MARK: Idle behaviour

    func mouseInside(_ inside: Bool) {
        isInside = inside
        if inside {
            idleTimer?.invalidate()
            if mode == .peek { show() }
        } else {
            scheduleIdle()
        }
    }

    func scheduleIdle() {
        idleTimer?.invalidate()
        guard mode != .hidden, !externalDrag, !isDraggingOut, !isInside else { return }
        let empty = ItemStore.shared.items.isEmpty
        let delay: TimeInterval
        if empty {
            guard Prefs.hideWhenEmpty else { return }
            delay = shownManually ? 4 : 1.2
        } else {
            switch Prefs.idle {
            case .stay: return
            case .tuck, .hide: delay = shownManually ? 4 : 2
            }
        }
        idleTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in self?.idleFired() }
    }

    private func idleFired() {
        guard !externalDrag, !isDraggingOut, !isInside else { return }
        if panel.isKeyWindow, panel.firstResponder is NSText { scheduleIdle(); return }
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { scheduleIdle(); return }
        let empty = ItemStore.shared.items.isEmpty
        if empty { if Prefs.hideWhenEmpty { hide() }; return }
        switch Prefs.idle {
        case .stay: break
        case .tuck: if mode == .shown { peek() }
        case .hide: hide()
        }
    }

    /// Where the shelf should rest when nothing is happening.
    private func restingMode() -> Mode {
        let empty = ItemStore.shared.items.isEmpty
        if empty && Prefs.hideWhenEmpty { return .hidden }
        switch Prefs.idle {
        case .stay: return empty ? .hidden : (modeBeforeDrag == .hidden ? .hidden : .shown)
        case .tuck: return empty ? .hidden : .peek
        case .hide: return .hidden
        }
    }

    // MARK: External drags (from other apps)

    func externalDragBegan() {
        guard !isDraggingOut else { return }
        externalDrag = true
        dropDuringDrag = false
        idleTimer?.invalidate()
        modeBeforeDrag = mode
        lastFn = NSEvent.modifierFlags.contains(.function)
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        suppressedForDrag = Prefs.dragIgnored.contains(front) || front == Bundle.main.bundleIdentifier
        guard !suppressedForDrag else { return }
        switch Prefs.appearMode {
        case .dragStart:
            if mode != .shown { show(); shownByDrag = true }
        case .atCursor:
            if mode != .shown { show(atCursor: NSEvent.mouseLocation); shownByDrag = true }
        case .nearEdge, .manual:
            break
        }
    }

    func externalDragMoved(_ p: NSPoint) {
        guard externalDrag, !isDraggingOut else { return }
        if Prefs.fnToggle {
            let fn = NSEvent.modifierFlags.contains(.function)
            if fn != lastFn {
                lastFn = fn
                if fn {
                    if mode == .shown { hide(); shownByDrag = false } else { show(); shownByDrag = true }
                }
            }
        }
        guard mode != .shown else { return }
        if Prefs.menuBarDragShows, let r = StatusBarController.shared.iconScreenRect, r.insetBy(dx: -6, dy: -6).contains(p) {
            show(); shownByDrag = true
            return
        }
        guard !suppressedForDrag else { return }
        if Prefs.appearMode == .nearEdge || mode == .peek {
            let s = NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? screen
            let near = edge == .left ? p.x < s.frame.minX + 24 : p.x > s.frame.maxX - 24
            if near {
                screen = s
                show(); shownByDrag = true
            }
        }
    }

    func externalDragEnded() {
        guard externalDrag else { return }
        // The drop (performDragOperation) can land a moment after the mouse-up we poll for.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            self.externalDrag = false
            if self.dropDuringDrag {
                self.shownByDrag = false
                self.scheduleIdle()
                return
            }
            if self.shownByDrag {
                self.shownByDrag = false
                switch self.modeBeforeDrag {
                case .hidden: self.hide()
                case .peek: self.peek()
                case .shown: self.scheduleIdle()
                }
            } else {
                self.scheduleIdle()
            }
        }
    }

    func dragHoveredShelf() {
        if mode == .peek { show(); shownByDrag = true }
    }

    func didReceiveDrop() {
        dropDuringDrag = true
        shownByDrag = false
        if mode == .peek { show() }
    }

    func dragOutEnded() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self else { return }
            if ItemStore.shared.items.isEmpty && Prefs.hideWhenEmpty {
                self.hide()
            } else {
                self.scheduleIdle()
            }
        }
    }

    // MARK: Clipboard

    func pasteClipboard() {
        Importer.importFrom(NSPasteboard.general) { [weak self] items in
            guard !items.isEmpty else { NSSound.beep(); return }
            ItemStore.shared.add(items)
            if self?.mode != .shown { self?.show() }
            self?.view.select(Set(items.map(\.id)))
        }
    }

    func add(_ items: [ShelfItem], reveal: Bool = true) {
        guard !items.isEmpty else { return }
        ItemStore.shared.add(items)
        if reveal && mode != .shown { show() }
    }
}
