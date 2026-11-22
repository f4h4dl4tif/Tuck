import AppKit

struct ShelfMetrics {
    let width: CGFloat
    let thumb: CGFloat
    let font: CGFloat
    let showNames: Bool
    let showInfo: Bool

    static func current() -> ShelfMetrics {
        let names = Prefs.showNames, info = Prefs.showInfo
        switch Prefs.size {
        case .small: return ShelfMetrics(width: 96, thumb: 46, font: 10, showNames: names, showInfo: info)
        case .medium: return ShelfMetrics(width: 116, thumb: 60, font: 11, showNames: names, showInfo: info)
        case .large: return ShelfMetrics(width: 144, thumb: 82, font: 12, showNames: names, showInfo: info)
        }
    }

    var nameHeight: CGFloat { showNames ? ceil(font * 2.6) : 0 }
    var infoHeight: CGFloat { showInfo ? ceil(font + 4) : 0 }
    var tileHeight: CGFloat { 8 + thumb + (showNames ? 4 + nameHeight : 0) + infoHeight + 6 }
}

protocol TileDelegate: AnyObject {
    func tileMouseDown(_ tile: ItemTileView, event: NSEvent)
    func tileMouseUp(_ tile: ItemTileView, event: NSEvent)
    func tileDoubleClicked(_ tile: ItemTileView, event: NSEvent)
    func tileBeganDrag(_ tile: ItemTileView, event: NSEvent)
    func tileMenu(_ tile: ItemTileView) -> NSMenu?
    func tileToggleLock(_ tile: ItemTileView)
    func tileRemove(_ tile: ItemTileView)
    func tileRenamed(_ tile: ItemTileView, to name: String)
    func tileHoverChanged(_ tile: ItemTileView)
}

// MARK: - Small round hover button

final class CircleButton: NSButton {
    var onClick: (() -> Void)?

    init(symbol: String, size: CGFloat = 18, pointSize: CGFloat = 8.5) {
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        isBordered = false
        bezelStyle = .regularSquare
        imagePosition = .imageOnly
        wantsLayer = true
        layer?.cornerRadius = size / 2
        setSymbol(symbol, pointSize: pointSize)
        target = self
        action = #selector(fire)
        contentTintColor = .secondaryLabelColor
    }

    required init?(coder: NSCoder) { fatalError() }

    func setSymbol(_ name: String, pointSize: CGFloat = 8.5) {
        image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: .bold))
    }

    override func updateLayer() {
        super.updateLayer()
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.92).cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.borderWidth = 0.5
    }

    override var wantsUpdateLayer: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    @objc private func fire() { onClick?() }
}

// MARK: - Thumbnail drawing

final class ThumbView: NSView {
    var kind: ItemKind = .file { didSet { needsDisplay = true } }
    var images: [NSImage] = [] { didSet { needsDisplay = true } }
    var text: String = "" { didSet { needsDisplay = true } }
    var dimmed = false { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    private func fit(_ img: NSImage, in r: NSRect) -> NSRect {
        let s = img.size
        guard s.width > 0, s.height > 0 else { return r }
        let k = min(r.width / s.width, r.height / s.height)
        let w = s.width * k, h = s.height * k
        return NSRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    }

    private func withShadow(_ blur: CGFloat = 3, _ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow()
        sh.shadowBlurRadius = blur
        sh.shadowOffset = NSSize(width: 0, height: -1)
        sh.shadowColor = NSColor.black.withAlphaComponent(0.28)
        sh.set()
        body()
        NSGraphicsContext.restoreGraphicsState()
    }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        let alpha: CGFloat = dimmed ? 0.45 : 1
        switch kind {
        case .file, .image:
            guard let img = images.first else { return }
            withShadow { img.draw(in: fit(img, in: b), from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil) }

        case .stack:
            let shown = Array(images.prefix(3))
            let angles: [CGFloat] = [9, -7, 0]
            let inner = b.insetBy(dx: b.width * 0.1, dy: b.height * 0.1)
            for (i, img) in shown.enumerated().reversed() {
                let angle = shown.count == 1 ? 0 : angles[(3 - shown.count) + i]
                NSGraphicsContext.saveGraphicsState()
                let t = NSAffineTransform()
                t.translateX(by: b.midX, yBy: b.midY)
                t.rotate(byDegrees: angle)
                t.translateX(by: -b.midX, yBy: -b.midY)
                t.concat()
                withShadow(4) { img.draw(in: fit(img, in: inner), from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil) }
                NSGraphicsContext.restoreGraphicsState()
            }

        case .text:
            let w = b.height * 0.78
            let card = NSRect(x: b.midX - w / 2, y: b.minY + 1, width: w, height: b.height - 2)
            let path = NSBezierPath(roundedRect: card, xRadius: 4, yRadius: 4)
            withShadow { NSColor.white.withAlphaComponent(alpha).setFill(); path.fill() }
            NSColor.black.withAlphaComponent(0.12).setStroke()
            path.lineWidth = 0.5
            path.stroke()
            let para = NSMutableParagraphStyle()
            para.lineBreakMode = .byWordWrapping
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: max(5, b.height / 10)),
                .foregroundColor: NSColor.black.withAlphaComponent(0.75 * alpha),
                .paragraphStyle: para,
            ]
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            (String(text.prefix(400)) as NSString).draw(in: card.insetBy(dx: w * 0.1, dy: w * 0.1), withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()

        case .link:
            let s = b.height * 0.86
            let r = NSRect(x: b.midX - s / 2, y: b.midY - s / 2, width: s, height: s)
            let path = NSBezierPath(roundedRect: r, xRadius: s * 0.24, yRadius: s * 0.24)
            withShadow {
                NSGradient(colors: [NSColor.systemTeal.withAlphaComponent(alpha), NSColor.systemBlue.withAlphaComponent(alpha)])!
                    .draw(in: path, angle: 90)
            }
            if let sym = NSImage(systemSymbolName: "link", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: s * 0.42, weight: .semibold)) {
                let img = sym.tinted(.white)
                img.draw(in: fit(img, in: r.insetBy(dx: s * 0.24, dy: s * 0.24)), from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil)
            }

        case .color:
            let s = b.height * 0.8
            let r = NSRect(x: b.midX - s / 2, y: b.midY - s / 2, width: s, height: s)
            let path = NSBezierPath(ovalIn: r)
            withShadow { (NSColor(hex: text) ?? .gray).withAlphaComponent(alpha).setFill(); path.fill() }
            NSColor.white.withAlphaComponent(0.8).setStroke()
            path.lineWidth = 2
            path.stroke()
        }
    }

    func snapshot() -> NSImage {
        guard let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return NSImage() }
        cacheDisplay(in: bounds, to: rep)
        let img = NSImage(size: bounds.size)
        img.addRepresentation(rep)
        return img
    }
}

// MARK: - Tile

final class ItemTileView: NSView, NSTextFieldDelegate {
    private(set) var item: ShelfItem
    weak var delegate: TileDelegate?

    var isSelected = false { didSet { if oldValue != isSelected { needsDisplay = true; updateChrome() } } }
    private(set) var isHovered = false
    private(set) var isRenaming = false

    let thumbView = ThumbView()
    private let nameField = NSTextField(labelWithString: "")
    private let infoField = NSTextField(labelWithString: "")
    private let lockButton = CircleButton(symbol: "lock.open")
    private let removeButton = CircleButton(symbol: "xmark")
    private let badge = NSImageView()
    private let countBadge = NSTextField(labelWithString: "")
    private var metrics = ShelfMetrics.current()
    private var token = UUID()
    private var downPoint: NSPoint?
    private var didDrag = false
    private var tracking: NSTrackingArea?

    var id: UUID { item.id }

    init(item: ShelfItem) {
        self.item = item
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 10

        addSubview(thumbView)

        nameField.alignment = .center
        nameField.maximumNumberOfLines = 2
        nameField.lineBreakMode = .byTruncatingMiddle
        nameField.cell?.wraps = true
        nameField.cell?.truncatesLastVisibleLine = true
        nameField.textColor = .labelColor
        nameField.delegate = self
        addSubview(nameField)

        infoField.alignment = .center
        infoField.lineBreakMode = .byTruncatingTail
        infoField.textColor = .secondaryLabelColor
        addSubview(infoField)

        badge.imageScaling = .scaleProportionallyUpOrDown
        addSubview(badge)

        countBadge.alignment = .center
        countBadge.font = .systemFont(ofSize: 9, weight: .bold)
        countBadge.textColor = .white
        countBadge.wantsLayer = true
        countBadge.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        countBadge.layer?.cornerRadius = 7
        addSubview(countBadge)

        lockButton.onClick = { [weak self] in guard let self else { return }; self.delegate?.tileToggleLock(self) }
        removeButton.onClick = { [weak self] in guard let self else { return }; self.delegate?.tileRemove(self) }
        lockButton.toolTip = "Lock – keep this item on the shelf after dragging it out (⌥-click: all items)"
        removeButton.toolTip = "Remove from shelf"
        addSubview(lockButton)
        addSubview(removeButton)

        configure(item, force: true)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func configure(_ new: ShelfItem, force: Bool = false) {
        let contentChanged = force || new.files != item.files || new.kind != item.kind || new.text != item.text
        item = new
        metrics = ShelfMetrics.current()
        nameField.font = .systemFont(ofSize: metrics.font)
        infoField.font = .systemFont(ofSize: max(9, metrics.font - 1.5))
        if !isRenaming { nameField.stringValue = item.displayName }
        let exists = item.exists
        infoField.stringValue = item.info
        infoField.textColor = exists ? .secondaryLabelColor : .systemRed
        nameField.isHidden = !metrics.showNames
        infoField.isHidden = !metrics.showInfo
        thumbView.kind = item.kind
        thumbView.text = item.text ?? ""
        thumbView.dimmed = !exists

        if !exists {
            badge.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Missing")?.withSymbolConfiguration(.init(paletteColors: [.white, .systemOrange]))
        } else if item.inTrash {
            badge.image = NSImage(systemSymbolName: "trash.circle.fill", accessibilityDescription: "In Trash")?.withSymbolConfiguration(.init(paletteColors: [.white, .systemGray]))
        } else {
            badge.image = nil
        }
        badge.isHidden = badge.image == nil

        countBadge.isHidden = !item.isStack
        countBadge.stringValue = "\(item.files.count)"

        setAccessibilityLabel("\(item.displayName), \(item.info)")
        setAccessibilityRole(.button)
        toolTip = item.kind == .text ? String((item.text ?? "").prefix(300)) : item.files.map(\.path).prefix(8).joined(separator: "\n")

        if contentChanged { loadThumbs() }
        updateChrome()
        needsLayout = true
    }

    private func loadThumbs() {
        let t = UUID()
        token = t
        switch item.kind {
        case .file, .image:
            Thumbnails.shared.image(for: item.url, size: metrics.thumb) { [weak self] img in
                guard let self, self.token == t else { return }
                self.thumbView.images = [img]
            }
        case .stack:
            let urls = Array(item.urls.prefix(3))
            var imgs = Array(repeating: NSImage(), count: urls.count)
            for (i, u) in urls.enumerated() {
                Thumbnails.shared.image(for: u, size: metrics.thumb) { [weak self] img in
                    guard let self, self.token == t else { return }
                    imgs[i] = img
                    self.thumbView.images = imgs
                }
            }
        default:
            thumbView.images = []
        }
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        let m = metrics
        thumbView.frame = NSRect(x: (w - m.thumb) / 2, y: 8, width: m.thumb, height: m.thumb)
        var y = 8 + m.thumb + 4
        if m.showNames {
            nameField.frame = NSRect(x: 4, y: y, width: w - 8, height: m.nameHeight)
            nameField.preferredMaxLayoutWidth = w - 8
            y += m.nameHeight
        }
        if m.showInfo { infoField.frame = NSRect(x: 4, y: y, width: w - 8, height: m.infoHeight) }
        lockButton.frame.origin = NSPoint(x: 5, y: 5)
        removeButton.frame.origin = NSPoint(x: w - 23, y: 5)
        let bs: CGFloat = max(16, m.thumb * 0.3)
        badge.frame = NSRect(x: thumbView.frame.minX - 2, y: thumbView.frame.maxY - bs + 2, width: bs, height: bs)
        let cw = max(14, CGFloat(countBadge.stringValue.count) * 6 + 8)
        countBadge.frame = NSRect(x: thumbView.frame.maxX - cw + 4, y: thumbView.frame.maxY - 13, width: cw, height: 14)
    }

    private func updateChrome() {
        let showControls = isHovered && !isRenaming
        lockButton.setSymbol(item.locked ? "lock.fill" : "lock.open")
        lockButton.contentTintColor = item.locked ? .systemOrange : .secondaryLabelColor
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            lockButton.animator().alphaValue = (showControls || item.locked) ? 1 : 0
            removeButton.animator().alphaValue = showControls ? 1 : 0
        }
        lockButton.isEnabled = showControls || item.locked
        removeButton.isEnabled = showControls
        needsDisplay = true
    }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        if isSelected {
            layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.28).cgColor
        } else if isHovered {
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.07).cgColor
        } else {
            layer?.backgroundColor = NSColor.clear.cgColor
        }
        countBadge.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
    }

    // MARK: Mouse

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseEntered(with event: NSEvent) { setHover(true) }
    override func mouseExited(with event: NSEvent) { setHover(false) }

    private func setHover(_ h: Bool) {
        guard isHovered != h else { return }
        isHovered = h
        updateChrome()
        delegate?.tileHoverChanged(self)
    }

    override func mouseDown(with event: NSEvent) {
        if isRenaming { return super.mouseDown(with: event) }
        downPoint = event.locationInWindow
        didDrag = false
        if event.clickCount == 2 {
            delegate?.tileDoubleClicked(self, event: event)
        } else {
            delegate?.tileMouseDown(self, event: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let p = downPoint, !didDrag, !isRenaming else { return }
        let q = event.locationInWindow
        if hypot(q.x - p.x, q.y - p.y) > 3 {
            didDrag = true
            delegate?.tileBeganDrag(self, event: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if !didDrag && event.clickCount < 2 { delegate?.tileMouseUp(self, event: event) }
        downPoint = nil
    }

    override func menu(for event: NSEvent) -> NSMenu? { delegate?.tileMenu(self) }

    // MARK: Rename

    func beginRename() {
        guard metrics.showNames else { return }
        isRenaming = true
        updateChrome()
        nameField.isEditable = true
        nameField.isSelectable = true
        nameField.drawsBackground = true
        nameField.backgroundColor = .textBackgroundColor
        nameField.lineBreakMode = .byWordWrapping
        nameField.stringValue = item.kind == .stack ? item.displayName : item.url.lastPathComponent
        window?.makeKey()
        window?.makeFirstResponder(nameField)
        if let editor = nameField.currentEditor() {
            let name = nameField.stringValue as NSString
            let ext = (name.pathExtension as NSString).length
            let len = (item.kind == .stack || ext == 0) ? name.length : name.length - ext - 1
            editor.selectedRange = NSRange(location: 0, length: max(0, len))
        }
    }

    private var cancelRename = false

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.cancelOperation(_:)) {
            cancelRename = true
            window?.makeFirstResponder(superview)
            return true
        }
        if sel == #selector(NSResponder.insertNewline(_:)) {
            window?.makeFirstResponder(superview)
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard isRenaming else { return }
        isRenaming = false
        nameField.isEditable = false
        nameField.isSelectable = false
        nameField.drawsBackground = false
        nameField.lineBreakMode = .byTruncatingMiddle
        let newName = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let cancelled = cancelRename
        cancelRename = false
        nameField.stringValue = item.displayName
        updateChrome()
        if !cancelled && !newName.isEmpty { delegate?.tileRenamed(self, to: newName) }
    }
}
