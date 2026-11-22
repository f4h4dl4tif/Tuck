import AppKit
import Quartz

final class FlippedView: NSView {
    var onMouseDown: ((NSEvent) -> Void)?
    var onMenu: ((NSEvent) -> NSMenu?)?
    override var isFlipped: Bool { true }
    override func mouseDown(with event: NSEvent) { onMouseDown?(event) }
    override func menu(for event: NSEvent) -> NSMenu? { onMenu?(event) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Grip at the top of the shelf; drag it to move the shelf (it snaps to the nearest edge).
final class HeaderView: NSView {
    var onMoveEnded: (() -> Void)?
    private var start: NSPoint = .zero
    private var origin: NSPoint = .zero
    private let grip = NSView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        grip.wantsLayer = true
        grip.layer?.cornerRadius = 2
        addSubview(grip)
        toolTip = "Drag to move the shelf"
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        grip.frame = NSRect(x: bounds.midX - 16, y: bounds.midY - 2, width: 32, height: 4)
        grip.layer?.backgroundColor = NSColor.tertiaryLabelColor.cgColor
    }

    override func viewDidChangeEffectiveAppearance() { needsLayout = true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDown(with event: NSEvent) {
        start = NSEvent.mouseLocation
        origin = window?.frame.origin ?? .zero
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) {
        let p = NSEvent.mouseLocation
        window?.setFrameOrigin(NSPoint(x: origin.x + p.x - start.x, y: origin.y + p.y - start.y))
    }

    override func mouseUp(with event: NSEvent) {
        NSCursor.pop()
        if NSEvent.mouseLocation != start { onMoveEnded?() }
    }
}

final class EmptyStateView: NSView {
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "Drop Here")
    private let dash = CAShapeLayer()
    var highlighted = false { didSet { update() } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(dash)
        dash.fillColor = nil
        dash.lineWidth = 1.5
        dash.lineDashPattern = [5, 4]
        icon.image = NSImage(systemSymbolName: "tray.and.arrow.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 26, weight: .light))
        addSubview(icon)
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.alignment = .center
        label.maximumNumberOfLines = 2
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        dash.frame = bounds
        dash.path = CGPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), cornerWidth: 12, cornerHeight: 12, transform: nil)
        icon.frame = NSRect(x: bounds.midX - 18, y: bounds.midY - 4, width: 36, height: 32)
        label.frame = NSRect(x: 4, y: bounds.midY - 36, width: bounds.width - 8, height: 30)
        update()
    }

    override func viewDidChangeEffectiveAppearance() { update() }

    private func update() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let c: NSColor = highlighted ? .controlAccentColor : .tertiaryLabelColor
            dash.strokeColor = c.cgColor
            layer?.backgroundColor = highlighted ? NSColor.controlAccentColor.withAlphaComponent(0.1).cgColor : NSColor.clear.cgColor
            layer?.cornerRadius = 12
            icon.contentTintColor = highlighted ? .controlAccentColor : .secondaryLabelColor
            label.textColor = highlighted ? .controlAccentColor : .secondaryLabelColor
        }
        label.stringValue = highlighted ? "Release to Tuck" : "Drop Here"
    }
}

/// The small tab shown at the screen edge when the shelf is tucked away.
final class PeekTabView: NSView {
    private let grip = NSView()
    private let count = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        grip.wantsLayer = true
        grip.layer?.cornerRadius = 1.5
        addSubview(grip)
        count.font = .systemFont(ofSize: 9, weight: .semibold)
        count.alignment = .center
        count.textColor = .secondaryLabelColor
        addSubview(count)
    }

    required init?(coder: NSCoder) { fatalError() }

    func setCount(_ n: Int) { count.stringValue = n > 0 ? "\(n)" : "" }

    override func layout() {
        grip.frame = NSRect(x: bounds.midX - 1.5, y: bounds.midY - 6, width: 3, height: 26)
        grip.layer?.backgroundColor = NSColor.secondaryLabelColor.cgColor
        count.frame = NSRect(x: 0, y: bounds.midY - 24, width: bounds.width, height: 13)
    }

    override func viewDidChangeEffectiveAppearance() { needsLayout = true }
}

// MARK: - Shelf view

final class ShelfView: NSView, NSDraggingSource, TileDelegate, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    weak var controller: ShelfController?

    private let background: NSView
    private let header = HeaderView()
    private let scroll = NSScrollView()
    private let docView = FlippedView()
    private let footer = NSView()
    private let menuButton = CircleButton(symbol: "ellipsis", size: 22, pointSize: 11)
    private let clearButton = CircleButton(symbol: "xmark", size: 22, pointSize: 10)
    private let countLabel = NSTextField(labelWithString: "")
    private let emptyView = EmptyStateView()
    private let dropRing = CALayer()
    private let peekView = PeekTabView()
    private var tracking: NSTrackingArea?

    private var tiles: [UUID: ItemTileView] = [:]
    private var order: [UUID] = []
    private(set) var selection = Set<UUID>()
    private var anchor: UUID?
    private var draggingOut: [UUID] = []
    private(set) var isPeeking = false
    private var metrics = ShelfMetrics.current()

    static let headerH: CGFloat = 20
    static let footerH: CGFloat = 32
    static let cornerRadius: CGFloat = 18

    var store: ItemStore { .shared }

    override init(frame: NSRect) {
        if #available(macOS 26.0, *) {
            let g = NSGlassEffectView()
            g.cornerRadius = ShelfView.cornerRadius
            background = g
        } else {
            let v = NSVisualEffectView()
            v.material = .popover
            v.blendingMode = .behindWindow
            v.state = .active
            v.wantsLayer = true
            v.layer?.cornerRadius = ShelfView.cornerRadius
            v.layer?.masksToBounds = true
            background = v
        }
        super.init(frame: frame)
        wantsLayer = true
        addSubview(background)

        header.onMoveEnded = { [weak self] in self?.controller?.finishedMoving() }
        addSubview(header)

        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.borderType = .noBorder
        scroll.contentView.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.documentView = docView
        docView.onMouseDown = { [weak self] e in self?.backgroundClicked(e) }
        docView.onMenu = { [weak self] _ in self?.backgroundMenu() }
        addSubview(scroll)

        addSubview(emptyView)

        countLabel.font = .systemFont(ofSize: 10, weight: .medium)
        countLabel.textColor = .secondaryLabelColor
        countLabel.alignment = .center
        footer.addSubview(countLabel)
        menuButton.toolTip = "More"
        menuButton.onClick = { [weak self] in self?.showMainMenu() }
        clearButton.toolTip = "Remove all unlocked items"
        clearButton.onClick = { [weak self] in self?.clearAll() }
        footer.addSubview(menuButton)
        footer.addSubview(clearButton)
        addSubview(footer)

        dropRing.borderWidth = 2.5
        dropRing.cornerRadius = ShelfView.cornerRadius
        dropRing.opacity = 0
        layer?.addSublayer(dropRing)

        peekView.isHidden = true
        addSubview(peekView)

        registerForDraggedTypes(Importer.acceptedTypes)
        reload(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Layout

    var preferredHeight: CGFloat {
        let m = ShelfMetrics.current()
        let content: CGFloat = order.isEmpty ? 150 : CGFloat(order.count) * (m.tileHeight + 4) + 8
        return ShelfView.headerH + ShelfView.footerH + content
    }

    override func layout() {
        super.layout()
        background.frame = bounds
        peekView.frame = bounds
        dropRing.frame = bounds.insetBy(dx: 1, dy: 1)
        let hh = ShelfView.headerH, fh = ShelfView.footerH
        header.frame = NSRect(x: 0, y: bounds.height - hh, width: bounds.width, height: hh)
        footer.frame = NSRect(x: 0, y: 0, width: bounds.width, height: fh)
        scroll.frame = NSRect(x: 0, y: fh, width: bounds.width, height: max(0, bounds.height - hh - fh))
        emptyView.frame = scroll.frame.insetBy(dx: 10, dy: 4)
        menuButton.frame.origin = NSPoint(x: 9, y: 6)
        clearButton.frame.origin = NSPoint(x: bounds.width - 31, y: 6)
        countLabel.frame = NSRect(x: 32, y: 9, width: max(0, bounds.width - 64), height: 14)
        layoutTiles(animated: false)
    }

    private func layoutTiles(animated: Bool) {
        let m = metrics
        let w = scroll.contentSize.width
        var y: CGFloat = 4
        for id in order {
            guard let t = tiles[id] else { continue }
            let f = NSRect(x: 6, y: y, width: max(0, w - 12), height: m.tileHeight)
            if animated && t.frame != .zero { t.animator().frame = f } else { t.frame = f }
            y += m.tileHeight + 4
        }
        docView.frame = NSRect(x: 0, y: 0, width: w, height: max(y + 4, scroll.contentSize.height))
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            dropRing.borderColor = NSColor.controlAccentColor.cgColor
            dropRing.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.08).cgColor
        }
    }

    func setPeeking(_ p: Bool) {
        guard p != isPeeking else { return }
        isPeeking = p
        for v in [header, scroll, footer, emptyView] { v.isHidden = p }
        if !p { emptyView.isHidden = !order.isEmpty }
        peekView.isHidden = !p
        peekView.setCount(order.count)
        let r: CGFloat = p ? 7 : ShelfView.cornerRadius
        if #available(macOS 26.0, *), let g = background as? NSGlassEffectView { g.cornerRadius = r }
        else { background.layer?.cornerRadius = r }
        dropRing.cornerRadius = r
    }

    // MARK: Data

    func reload(animated: Bool) {
        let newMetrics = ShelfMetrics.current()
        let metricsChanged = newMetrics.width != metrics.width || newMetrics.thumb != metrics.thumb
            || newMetrics.showNames != metrics.showNames || newMetrics.showInfo != metrics.showInfo
        metrics = newMetrics
        let items = store.items
        let ids = items.map(\.id)
        let idSet = Set(ids)

        for (id, t) in tiles where !idSet.contains(id) {
            tiles[id] = nil
            if animated {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.18
                    t.animator().alphaValue = 0
                }, completionHandler: { t.removeFromSuperview() })
            } else {
                t.removeFromSuperview()
            }
        }
        var fresh: [ItemTileView] = []
        for item in items {
            if let t = tiles[item.id] {
                t.configure(item, force: metricsChanged)
            } else {
                let t = ItemTileView(item: item)
                t.delegate = self
                tiles[item.id] = t
                docView.addSubview(t)
                fresh.append(t)
            }
        }
        order = ids
        selection.formIntersection(idSet)
        updateSelectionDisplay()
        layoutTiles(animated: animated)
        for t in fresh where animated {
            t.alphaValue = 0
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.25
                t.animator().alphaValue = 1
            }
        }
        if animated, !fresh.isEmpty { scroll.contentView.scroll(to: .zero) }

        emptyView.isHidden = !order.isEmpty || isPeeking
        let unlocked = items.filter { !$0.locked }.count
        countLabel.stringValue = items.isEmpty ? "" : (items.count == 1 ? "1 item" : "\(items.count) items")
        clearButton.isHidden = unlocked == 0
        peekView.setCount(order.count)
        refreshQuickLook()
    }

    var selectedItems: [ShelfItem] {
        store.items.filter { selection.contains($0.id) }
    }

    // MARK: Selection

    private func updateSelectionDisplay() {
        for (id, t) in tiles { t.isSelected = selection.contains(id) }
        refreshQuickLook()
    }

    func select(_ ids: Set<UUID>) {
        selection = ids
        updateSelectionDisplay()
    }

    func selectAllItems() { select(Set(order)) }

    private func backgroundClicked(_ e: NSEvent) {
        window?.makeFirstResponder(self)
        select([])
    }

    func tileMouseDown(_ tile: ItemTileView, event: NSEvent) {
        window?.makeFirstResponder(self)
        let id = tile.id
        let f = event.modifierFlags
        if f.contains(.command) {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
            anchor = id
        } else if f.contains(.shift), let a = anchor, let i = order.firstIndex(of: a), let j = order.firstIndex(of: id) {
            selection = Set(order[min(i, j)...max(i, j)])
        } else if !selection.contains(id) {
            selection = [id]
            anchor = id
        }
        updateSelectionDisplay()
    }

    func tileMouseUp(_ tile: ItemTileView, event: NSEvent) {
        let f = event.modifierFlags
        if !f.contains(.command) && !f.contains(.shift) && selection.count > 1 && selection.contains(tile.id) {
            select([tile.id])
            anchor = tile.id
        }
    }

    func tileDoubleClicked(_ tile: ItemTileView, event: NSEvent) {
        let f = event.modifierFlags
        if f.contains(.option) { selectAllItems(); return }
        if !selection.contains(tile.id) { select([tile.id]) }
        let items = selectedItems.isEmpty ? [tile.item] : selectedItems
        if f.contains(.command) { ItemActions.reveal(items) } else { ItemActions.open(items) }
    }

    func tileHoverChanged(_ tile: ItemTileView) {}

    func tileToggleLock(_ tile: ItemTileView) {
        if NSEvent.modifierFlags.contains(.option) {
            ItemActions.toggleLock(store.items)
        } else {
            store.setLocked([tile.id], !tile.item.locked)
        }
    }

    func tileRemove(_ tile: ItemTileView) {
        store.remove([tile.id])
    }

    func tileRenamed(_ tile: ItemTileView, to name: String) {
        guard let item = store.item(tile.id) else { return }
        ItemActions.rename(item, to: name)
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case 49: toggleQuickLook()                        // space
        case 51, 117: removeSelected()                     // delete
        case 36, 76:                                      // return
            if event.modifierFlags.contains(.command) { ItemActions.reveal(selectedItems) } else { ItemActions.open(selectedItems) }
        case 53:                                          // escape
            if selection.isEmpty { controller?.hide() } else { select([]) }
        case 125: moveSelection(1, extend: event.modifierFlags.contains(.shift))
        case 126: moveSelection(-1, extend: event.modifierFlags.contains(.shift))
        default: super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              window?.isKeyWindow == true, !(window?.firstResponder is NSText) else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers {
        case "a": selectAllItems(); return true
        case "c": ItemActions.copy(selectedItems); return true
        case "v": controller?.pasteClipboard(); return true
        case "y": toggleQuickLook(); return true
        case "z": store.restoreLast(); return true
        case "o": ItemActions.open(selectedItems); return true
        default: return super.performKeyEquivalent(with: event)
        }
    }

    @objc override func selectAll(_ sender: Any?) { selectAllItems() }
    @objc func copy(_ sender: Any?) { ItemActions.copy(selectedItems) }
    @objc func paste(_ sender: Any?) { controller?.pasteClipboard() }
    @objc func delete(_ sender: Any?) { removeSelected() }

    private func moveSelection(_ delta: Int, extend: Bool) {
        guard !order.isEmpty else { return }
        let current = order.lastIndex { selection.contains($0) } ?? (delta > 0 ? -1 : order.count)
        let next = max(0, min(order.count - 1, current + delta))
        let id = order[next]
        if extend { selection.insert(id) } else { selection = [id]; anchor = id }
        updateSelectionDisplay()
        if let t = tiles[id] { docView.scrollToVisible(t.frame.insetBy(dx: 0, dy: -6)) }
    }

    func removeSelected() {
        guard !selection.isEmpty else { NSSound.beep(); return }
        store.remove(selection)
    }

    private func clearAll() {
        let unlocked = store.items.filter { !$0.locked }
        guard !unlocked.isEmpty else { return }
        store.removeAllUnlocked()
    }

    // MARK: Menus

    func tileMenu(_ tile: ItemTileView) -> NSMenu? {
        if !selection.contains(tile.id) { select([tile.id]); anchor = tile.id }
        let items = selectedItems
        guard let first = items.first else { return nil }
        let single = items.count == 1
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem(title: "Open", symbol: "arrow.up.forward.app") { ItemActions.open(items) })
        if first.kind != .link {
            let ow = NSMenuItem(title: "Open With", action: nil, keyEquivalent: "")
            ow.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)
            ow.submenu = ItemActions.openWithMenu(for: items)
            menu.addItem(ow)
        }
        menu.addItem(ClosureMenuItem(title: "Show in Finder", symbol: "folder") { ItemActions.reveal(items) })
        menu.addItem(ClosureMenuItem(title: "Quick Look", symbol: "eye") { [weak self] in self?.toggleQuickLook() })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Copy", symbol: "doc.on.doc") { ItemActions.copy(items) })
        if single, first.kind == .color, let c = NSColor(hex: first.text ?? "") {
            let sub = NSMenu()
            sub.addItem(ClosureMenuItem(title: "Hex  \(c.hexString)") { ItemActions.copyString(c.hexString) })
            sub.addItem(ClosureMenuItem(title: "RGB  \(c.rgbString)") { ItemActions.copyString(c.rgbString) })
            sub.addItem(ClosureMenuItem(title: "HSL  \(c.hslString)") { ItemActions.copyString(c.hslString) })
            let mi = NSMenuItem(title: "Copy Color As", action: nil, keyEquivalent: "")
            mi.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: nil)
            mi.submenu = sub
            menu.addItem(mi)
        }
        if single, first.kind == .file || first.kind == .image {
            menu.addItem(ClosureMenuItem(title: "Copy Path", symbol: "chevron.left.forwardslash.chevron.right") { ItemActions.copyString(first.url.path) })
        }
        menu.addItem(ClosureMenuItem(title: "Share…", symbol: "square.and.arrow.up") { [weak self, weak tile] in
            guard let tile else { return }
            ItemActions.share(items, from: tile, edge: self?.controller?.innerEdge ?? .minX)
        })
        if single {
            menu.addItem(ClosureMenuItem(title: "Rename…", symbol: "pencil") { [weak tile] in tile?.beginRename() })
        }
        menu.addItem(.separator())
        if single, first.isStack {
            let contents = NSMenu()
            for f in first.files {
                let mi = ClosureMenuItem(title: f.url.lastPathComponent) { NSWorkspace.shared.activateFileViewerSelecting([f.url]) }
                let icon = NSWorkspace.shared.icon(forFile: f.path)
                icon.size = NSSize(width: 16, height: 16)
                mi.image = icon
                contents.addItem(mi)
            }
            let ci = NSMenuItem(title: "Stack Contents", action: nil, keyEquivalent: "")
            ci.image = NSImage(systemSymbolName: "square.stack.3d.up", accessibilityDescription: nil)
            ci.submenu = contents
            menu.addItem(ci)
            menu.addItem(ClosureMenuItem(title: "Unstack", symbol: "square.stack.3d.down.right") { ItemActions.unstack(first) })
        }
        if items.count > 1 {
            menu.addItem(ClosureMenuItem(title: "Combine into Stack", symbol: "square.stack.3d.up") { ItemActions.stack(items) })
        }
        let anyUnlocked = items.contains { !$0.locked }
        menu.addItem(ClosureMenuItem(title: anyUnlocked ? "Lock" : "Unlock", symbol: anyUnlocked ? "lock" : "lock.open") { ItemActions.toggleLock(items) })
        menu.addItem(ClosureMenuItem(title: "Remove from Shelf", symbol: "xmark.circle") { ItemActions.remove(items) })
        return menu
    }

    private func backgroundMenu() -> NSMenu {
        select([])
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem(title: "Paste from Clipboard", symbol: "doc.on.clipboard") { [weak self] in self?.controller?.pasteClipboard() })
        let rr = NSMenuItem(title: "Recently Removed", action: nil, keyEquivalent: "")
        rr.image = NSImage(systemSymbolName: "clock.arrow.circlepath", accessibilityDescription: nil)
        rr.submenu = ItemActions.recentlyRemovedMenu()
        menu.addItem(rr)
        return menu
    }

    private func showMainMenu() {
        let menu = NSMenu()
        menu.font = .menuFont(ofSize: 13)
        menu.addItem(ClosureMenuItem(title: "Paste from Clipboard", symbol: "doc.on.clipboard") { [weak self] in self?.controller?.pasteClipboard() })
        let rr = NSMenuItem(title: "Recently Removed", action: nil, keyEquivalent: "")
        rr.image = NSImage(systemSymbolName: "clock.arrow.circlepath", accessibilityDescription: nil)
        rr.submenu = ItemActions.recentlyRemovedMenu()
        menu.addItem(rr)
        menu.addItem(ClosureMenuItem(title: "Clipboard History…", symbol: "list.clipboard") { ClipboardWindowController.shared.show() })
        menu.addItem(.separator())
        let has = !store.items.isEmpty
        let selAll = ClosureMenuItem(title: "Select All", symbol: "checkmark.circle") { [weak self] in self?.selectAllItems() }
        selAll.isEnabled = has
        menu.addItem(selAll)
        let allLocked = has && store.items.allSatisfy(\.locked)
        let lockAll = ClosureMenuItem(title: allLocked ? "Unlock All" : "Lock All", symbol: allLocked ? "lock.open" : "lock") {
            ItemActions.toggleLock(ItemStore.shared.items)
        }
        lockAll.isEnabled = has
        menu.addItem(lockAll)
        let clear = ClosureMenuItem(title: "Remove All Unlocked", symbol: "xmark.circle") { ItemStore.shared.removeAllUnlocked() }
        clear.isEnabled = store.items.contains { !$0.locked }
        menu.addItem(clear)
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Settings…", key: ",", symbol: "gearshape") { SettingsWindowController.shared.show() })
        menu.addItem(ClosureMenuItem(title: "Hide Shelf", symbol: "eye.slash") { [weak self] in self?.controller?.hide() })
        menu.addItem(ClosureMenuItem(title: "Quit Tuck", key: "q", symbol: "power") { NSApp.terminate(nil) })
        menu.popUp(positioning: nil, at: NSPoint(x: menuButton.frame.minX, y: menuButton.frame.maxY + 4), in: footer)
    }

    // MARK: Drag destination

    private func isOwnDrag(_ info: NSDraggingInfo) -> Bool {
        (info.draggingSource as AnyObject?) === self
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !isOwnDrag(sender) else { return [] }
        setDropHighlight(true)
        controller?.dragHoveredShelf()
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        isOwnDrag(sender) ? [] : .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { setDropHighlight(false) }

    override func draggingEnded(_ sender: NSDraggingInfo) { setDropHighlight(false) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        setDropHighlight(false)
        guard !isOwnDrag(sender) else { return false }
        controller?.didReceiveDrop()
        Importer.importFrom(sender.draggingPasteboard) { [weak self] items in
            guard !items.isEmpty else { NSSound.beep(); return }
            ItemStore.shared.add(items)
            self?.select(Set(items.map(\.id)))
            self?.controller?.didReceiveDrop()
        }
        return true
    }

    private func setDropHighlight(_ on: Bool) {
        emptyView.highlighted = on
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = dropRing.presentation()?.opacity ?? dropRing.opacity
        a.toValue = on ? 1 : 0
        a.duration = 0.15
        dropRing.opacity = on ? 1 : 0
        dropRing.add(a, forKey: "fade")
    }

    // MARK: Drag source

    func tileBeganDrag(_ tile: ItemTileView, event: NSEvent) {
        if !selection.contains(tile.id) { select([tile.id]); anchor = tile.id }
        let ids = order.filter { selection.contains($0) }
        var dragItems: [NSDraggingItem] = []
        for id in ids {
            guard let item = store.item(id), let t = tiles[id] else { continue }
            let frame = convert(t.thumbView.frame, from: t)
            let img = t.thumbView.snapshot()
            for (i, w) in PasteboardWriters.writers(for: item).enumerated() {
                let di = NSDraggingItem(pasteboardWriter: w)
                di.setDraggingFrame(frame.offsetBy(dx: CGFloat(min(i, 4)) * 3, dy: CGFloat(min(i, 4)) * -3), contents: img)
                dragItems.append(di)
            }
        }
        guard !dragItems.isEmpty else { return }
        draggingOut = ids
        controller?.isDraggingOut = true
        let session = beginDraggingSession(with: dragItems, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .pile
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [] : [.copy, .move, .link, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        controller?.isDraggingOut = false
        let ids = draggingOut
        draggingOut = []
        guard !operation.isEmpty else { controller?.dragOutEnded(); return }
        if Prefs.removeAfterDrag {
            let removable = ids.filter { store.item($0)?.locked == false }
            store.remove(Set(removable))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { ItemStore.shared.refreshRefs() }
        controller?.dragOutEnded()
    }

    // MARK: Hover tracking (for auto-hide / tuck)

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseEntered(with event: NSEvent) { controller?.mouseInside(true) }
    override func mouseExited(with event: NSEvent) { controller?.mouseInside(false) }

    // MARK: Quick Look

    private var previewURLs: [URL] {
        selectedItems.flatMap(\.urls).filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func toggleQuickLook() {
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible {
            QLPreviewPanel.shared().orderOut(nil)
            return
        }
        guard !previewURLs.isEmpty else { NSSound.beep(); return }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
        QLPreviewPanel.shared().makeKeyAndOrderFront(nil)
    }

    private func refreshQuickLook() {
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible,
           QLPreviewPanel.shared().dataSource === self {
            QLPreviewPanel.shared().reloadData()
        }
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { previewURLs.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        let urls = previewURLs
        return index < urls.count ? urls[index] as NSURL : nil
    }

    func previewPanel(_ panel: QLPreviewPanel!, sourceFrameOnScreenFor item: QLPreviewItem!) -> NSRect {
        guard let url = item.previewItemURL,
              let id = store.items.first(where: { $0.urls.contains(url) })?.id,
              let t = tiles[id], let w = window else { return .zero }
        return w.convertToScreen(t.convert(t.thumbView.frame, to: nil))
    }

    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        if event.type == .keyDown, [125, 126].contains(Int(event.keyCode)) {
            keyDown(with: event)
            return true
        }
        return false
    }
}
