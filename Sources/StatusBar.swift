import AppKit

final class StatusBarController: NSObject {
    static let shared = StatusBarController()
    private var item: NSStatusItem?

    func setVisible(_ visible: Bool) {
        if visible, item == nil {
            let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            it.button?.target = self
            it.button?.action = #selector(clicked(_:))
            it.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            it.button?.toolTip = "Tuck – click to show the shelf, right-click for options"
            it.autosaveName = "TuckStatusItem"
            item = it
            updateIcon()
        } else if !visible, let it = item {
            NSStatusBar.system.removeStatusItem(it)
            item = nil
        }
    }

    var iconScreenRect: NSRect? {
        guard let b = item?.button, let w = b.window else { return nil }
        return w.convertToScreen(b.convert(b.bounds, to: nil))
    }

    func updateIcon() {
        let full = !ItemStore.shared.items.isEmpty
        let img = NSImage(systemSymbolName: full ? "tray.full.fill" : "tray", accessibilityDescription: "Tuck")?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
        img?.isTemplate = true
        item?.button?.image = img
    }

    @objc private func clicked(_ sender: Any?) {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true || e?.modifierFlags.contains(.option) == true {
            guard let it = item else { return }
            it.menu = MenuBuilder.appMenu()
            it.button?.performClick(nil)
            it.menu = nil
        } else {
            ShelfController.shared.toggle()
        }
    }
}

enum MenuBuilder {
    static func appMenu() -> NSMenu {
        let menu = NSMenu()
        let sc = Prefs.shortcut(PK.hkShelfKey, PK.hkShelfMods)
        let toggleTitle = ShelfController.shared.mode == .shown ? "Hide Shelf" : "Show Shelf"
        let t = ClosureMenuItem(title: toggleTitle, symbol: "sidebar.right") { ShelfController.shared.toggle() }
        if sc.key >= 0 { t.title += "  (\(KeyNames.string(keyCode: sc.key, mods: sc.mods)))" }
        menu.addItem(t)
        menu.addItem(ClosureMenuItem(title: "Paste Clipboard to Shelf", symbol: "doc.on.clipboard") { ShelfController.shared.pasteClipboard() })

        let rr = NSMenuItem(title: "Recently Removed", action: nil, keyEquivalent: "")
        rr.image = NSImage(systemSymbolName: "clock.arrow.circlepath", accessibilityDescription: nil)
        rr.submenu = ItemActions.recentlyRemovedMenu()
        menu.addItem(rr)

        menu.addItem(.separator())
        let ch = NSMenuItem(title: "Clipboard History", action: nil, keyEquivalent: "")
        ch.image = NSImage(systemSymbolName: "list.clipboard", accessibilityDescription: nil)
        ch.submenu = clipboardMenu()
        menu.addItem(ch)

        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Settings…", key: ",", symbol: "gearshape") { SettingsWindowController.shared.show() })
        menu.addItem(ClosureMenuItem(title: "About Tuck", symbol: "info.circle") { SettingsWindowController.shared.show(tab: "About") })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Quit Tuck", key: "q", symbol: "power") { NSApp.terminate(nil) })
        return menu
    }

    static func clipboardMenu() -> NSMenu {
        let menu = NSMenu()
        let h = ClipboardHistory.shared
        if !Prefs.clipEnabled {
            menu.addItem(withTitle: "Clipboard History Is Off", action: nil, keyEquivalent: "")
        } else if h.entries.isEmpty {
            menu.addItem(withTitle: "Nothing Copied Yet", action: nil, keyEquivalent: "")
        } else {
            let fmt = RelativeDateTimeFormatter()
            fmt.unitsStyle = .short
            for e in h.entries.prefix(15) {
                var title = e.title
                if title.count > 48 { title = String(title.prefix(48)) + "…" }
                let sub = [e.appName, fmt.localizedString(for: e.date, relativeTo: Date())].compactMap { $0 }.joined(separator: " · ")
                let copy = ClosureMenuItem(title: title, key: "", modifiers: [], symbol: e.pinned ? "pin.fill" : e.symbol) { h.copy(e) }
                let send = ClosureMenuItem(title: "Send to Shelf: " + title, key: "", modifiers: [.option], symbol: "tray.and.arrow.down") { h.sendToShelf(e) }
                send.isAlternate = true
                if #available(macOS 14.4, *) {
                    copy.subtitle = sub
                    send.subtitle = sub
                }
                menu.addItem(copy)
                menu.addItem(send)
            }
            menu.addItem(.separator())
            let hint = NSMenuItem(title: "Hold ⌥ to send an item to the shelf", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            menu.addItem(hint)
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Show Clipboard History…") { ClipboardWindowController.shared.show() })
        let clear = ClosureMenuItem(title: "Clear Unpinned") { h.clearUnpinned() }
        clear.isEnabled = !h.entries.isEmpty
        menu.addItem(clear)
        return menu
    }

    static func mainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let app = NSMenu()
        app.addItem(ClosureMenuItem(title: "About Tuck") { SettingsWindowController.shared.show(tab: "About") })
        app.addItem(.separator())
        app.addItem(ClosureMenuItem(title: "Settings…", key: ",") { SettingsWindowController.shared.show() })
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Tuck", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit Tuck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let shelfItem = NSMenuItem()
        let shelf = NSMenu(title: "Shelf")
        shelf.addItem(ClosureMenuItem(title: "Show/Hide Shelf") { ShelfController.shared.toggle() })
        shelf.addItem(ClosureMenuItem(title: "Clipboard History…", key: "v", modifiers: [.command, .shift]) { ClipboardWindowController.shared.show() })
        shelfItem.submenu = shelf
        main.addItem(shelfItem)

        let winItem = NSMenuItem()
        let win = NSMenu(title: "Window")
        win.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        win.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winItem.submenu = win
        main.addItem(winItem)
        NSApp.windowsMenu = win
        return main
    }
}
