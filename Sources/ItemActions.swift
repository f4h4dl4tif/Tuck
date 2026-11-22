import AppKit

/// Actions on shelf items, shared by the shelf, its menus and keyboard handling.
enum ItemActions {
    static var store: ItemStore { .shared }

    static func open(_ items: [ShelfItem]) {
        for item in items {
            if item.kind == .link, let u = URL(string: item.text ?? "") {
                NSWorkspace.shared.open(u)
            } else {
                for u in item.urls { NSWorkspace.shared.open(u) }
            }
        }
    }

    static func reveal(_ items: [ShelfItem]) {
        let urls = items.flatMap(\.urls).filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !urls.isEmpty else { NSSound.beep(); return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    static func copy(_ items: [ShelfItem]) {
        guard !items.isEmpty else { return }
        PasteboardWriters.copy(items)
    }

    static func copyString(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }

    static func remove(_ items: [ShelfItem]) {
        store.remove(Set(items.map(\.id)))
    }

    static func toggleLock(_ items: [ShelfItem]) {
        let lock = items.contains { !$0.locked }
        store.setLocked(Set(items.map(\.id)), lock)
    }

    static func unstack(_ item: ShelfItem) {
        guard item.isStack else { return }
        let singles = item.files.map { ShelfItem(kind: .file, files: [$0], locked: item.locked, owned: item.owned) }
        store.replace([item.id], with: singles)
    }

    static func stack(_ items: [ShelfItem]) {
        let files = items.flatMap(\.files)
        guard files.count > 1 else { return }
        let s = ShelfItem(kind: .stack, files: files, locked: items.contains { $0.locked }, owned: items.allSatisfy { $0.owned })
        store.replace(items.map(\.id), with: [s])
    }

    static func rename(_ item: ShelfItem, to name: String) {
        if item.kind == .stack {
            store.update(item.id) { $0.customName = name }
            return
        }
        guard !name.contains("/"), name != item.url.lastPathComponent else { return }
        var final = name
        // Keep the extension for app content if the user dropped it.
        if item.owned, (name as NSString).pathExtension.isEmpty { final += "." + item.url.pathExtension }
        let dest = item.url.deletingLastPathComponent().appendingPathComponent(final)
        do {
            try FileManager.default.moveItem(at: item.url, to: dest)
            store.update(item.id) {
                $0.files[0] = FileRef(url: dest)
                $0.customName = nil
            }
        } catch {
            NSSound.beep()
            let a = NSAlert(error: error)
            a.runModal()
        }
    }

    static func share(_ items: [ShelfItem], from view: NSView, edge: NSRectEdge) {
        var objs: [Any] = []
        for item in items {
            switch item.kind {
            case .text: objs.append(item.text ?? "")
            case .link: if let u = URL(string: item.text ?? "") { objs.append(u) }
            default: objs.append(contentsOf: item.urls)
            }
        }
        guard !objs.isEmpty else { return }
        NSSharingServicePicker(items: objs).show(relativeTo: view.bounds, of: view, preferredEdge: edge)
    }

    // MARK: Menus

    static func openWithMenu(for items: [ShelfItem]) -> NSMenu {
        let menu = NSMenu()
        let urls = items.flatMap(\.urls)
        guard let first = urls.first else { return menu }
        let apps = NSWorkspace.shared.urlsForApplications(toOpen: first)
        let def = NSWorkspace.shared.urlForApplication(toOpen: first)
        func add(_ app: URL, isDefault: Bool) {
            let name = FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
            let mi = ClosureMenuItem(title: isDefault ? "\(name) (default)" : name) {
                let cfg = NSWorkspace.OpenConfiguration()
                cfg.activates = true
                NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: cfg)
            }
            let icon = NSWorkspace.shared.icon(forFile: app.path)
            icon.size = NSSize(width: 16, height: 16)
            mi.image = icon
            menu.addItem(mi)
        }
        if let d = def { add(d, isDefault: true); menu.addItem(.separator()) }
        for a in apps where a != def { add(a, isDefault: false) }
        if menu.items.isEmpty { menu.addItem(withTitle: "No Applications", action: nil, keyEquivalent: "") }
        return menu
    }

    static func recentlyRemovedMenu() -> NSMenu {
        let menu = NSMenu()
        let batches = store.removed
        if batches.isEmpty {
            menu.addItem(withTitle: "Nothing Removed Recently", action: nil, keyEquivalent: "")
            return menu
        }
        let fmt = RelativeDateTimeFormatter()
        fmt.unitsStyle = .short
        for b in batches.prefix(20) {
            let mi = ClosureMenuItem(title: b.title) {
                store.restore(b.id)
                ShelfController.shared.show()
            }
            if #available(macOS 14.4, *) { mi.subtitle = fmt.localizedString(for: b.date, relativeTo: Date()) }
            if let f = b.items.first {
                let icon = f.kind == .file || f.kind == .stack ? NSWorkspace.shared.icon(forFile: f.url.path) : NSImage(systemSymbolName: symbol(for: f.kind), accessibilityDescription: nil) ?? NSImage()
                icon.size = NSSize(width: 16, height: 16)
                mi.image = icon
            }
            menu.addItem(mi)
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Clear Recently Removed") { store.clearRemoved() })
        return menu
    }

    static func symbol(for kind: ItemKind) -> String {
        switch kind {
        case .file: return "doc"
        case .stack: return "square.stack.3d.up"
        case .text: return "text.alignleft"
        case .image: return "photo"
        case .link: return "link"
        case .color: return "paintpalette"
        }
    }
}

/// NSMenuItem that runs a closure. Keeps menu code compact.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, key: String = "", modifiers: NSEvent.ModifierFlags = [.command], symbol: String? = nil, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        keyEquivalentModifierMask = modifiers
        target = self
        if let s = symbol { image = NSImage(systemSymbolName: s, accessibilityDescription: nil) }
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { handler() }
}
