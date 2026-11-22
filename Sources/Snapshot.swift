import AppKit
import SwiftUI

/// Developer aid: `Tuck --snapshot <dir>` renders the shelf and settings panes to PNGs and quits.
/// Run with CFFIXED_USER_HOME pointing at a scratch folder so it never touches real data.
enum Snapshot {
    static var outputDir: String? {
        guard let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count else { return nil }
        return CommandLine.arguments[i + 1]
    }

    static func run(to dir: String) {
        Prefs.register()
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)

        // Sample content
        let store = ItemStore.shared
        if store.items.isEmpty {
            let sample = URL(fileURLWithPath: dir).appendingPathComponent("samples")
            try? fm.createDirectory(at: sample, withIntermediateDirectories: true)
            let notes = sample.appendingPathComponent("Meeting Notes.md")
            try? "# Notes\n- ship it".write(to: notes, atomically: true, encoding: .utf8)
            let icon = NSApp.applicationIconImage.pngData ?? Data()
            let png = sample.appendingPathComponent("Tuck Icon.png")
            try? icon.write(to: png)
            var items: [ShelfItem] = []
            items += Importer.fileItems([png], stack: false)
            items += [Importer.textItem("Remember to send the quarterly report to the team before Friday's review meeting.")].compactMap { $0 }
            items += [Importer.linkItem(URL(string: "https://www.apple.com/macos/")!, title: "macOS")].compactMap { $0 }
            items += [Importer.colorItem(NSColor(srgbRed: 0.42, green: 0.36, blue: 0.95, alpha: 1))].compactMap { $0 }
            items += Importer.fileItems([notes, URL(fileURLWithPath: "/System/Applications/Calculator.app"), URL(fileURLWithPath: "/System/Applications/Notes.app")], stack: true)
            store.add(items.reversed())
            store.setLocked([items[1].id], true)
        }

        let shelf = ShelfView(frame: NSRect(x: 0, y: 0, width: ShelfMetrics.current().width, height: 10))
        shelf.frame.size.height = min(760, shelf.preferredHeight)
        let win = NSWindow(contentRect: shelf.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = shelf
        win.setFrameOrigin(NSPoint(x: -4000, y: -4000))
        win.orderFrontRegardless()

        let empty = ShelfView(frame: NSRect(x: 0, y: 0, width: ShelfMetrics.current().width, height: 240))
        let emptyWin = NSWindow(contentRect: empty.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        emptyWin.contentView = empty

        // Let Quick Look thumbnails arrive.
        RunLoop.main.run(until: Date().addingTimeInterval(2.5))
        shelf.select([store.items[0].id])
        shelf.layoutSubtreeIfNeeded()
        save(shelf, backdrop: true, to: "\(dir)/shelf.png")

        let stashed = store.items
        _ = stashed
        empty.layoutSubtreeIfNeeded()

        let panes: [(String, AnyView)] = [
            ("general", AnyView(GeneralPane())), ("shelfpane", AnyView(ShelfPane())),
            ("behavior", AnyView(BehaviorPane())), ("clipboard", AnyView(ClipboardPane())),
            ("advanced", AnyView(AdvancedPane())), ("about", AnyView(AboutPane())),
            ("welcome", AnyView(OnboardingView(done: {}))),
            ("history", AnyView(ClipboardHistoryView(history: .shared).frame(width: 420, height: 540))),
        ]
        for (name, view) in panes {
            let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
            host.frame.size = host.fittingSize
            let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.contentView = host
            w.setFrameOrigin(NSPoint(x: -4000, y: -4000))
            w.orderFrontRegardless()
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            save(host, backdrop: false, to: "\(dir)/\(name).png")
            w.orderOut(nil)
        }
        exit(0)
    }

    private static func save(_ view: NSView, backdrop: Bool, to path: String) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        var out = rep
        if backdrop {
            // Composite over a wallpaper-like gradient, since the glass material doesn't render offscreen.
            let pad: CGFloat = 24
            let size = NSSize(width: view.bounds.width + pad * 2, height: view.bounds.height + pad * 2)
            let img = NSImage(size: size, flipped: false) { r in
                NSGradient(colors: [.systemIndigo, .systemTeal])!.draw(in: r, angle: -60)
                let card = NSRect(x: pad, y: pad, width: view.bounds.width, height: view.bounds.height)
                NSColor.windowBackgroundColor.withAlphaComponent(0.82).setFill()
                NSBezierPath(roundedRect: card, xRadius: ShelfView.cornerRadius, yRadius: ShelfView.cornerRadius).fill()
                rep.draw(in: card)
                return true
            }
            if let tiff = img.tiffRepresentation, let r = NSBitmapImageRep(data: tiff) { out = r }
        }
        try? out.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
