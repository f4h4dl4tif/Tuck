import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let dragMonitor = DragMonitor()
    private let screenshots = ScreenshotWatcher()
    private var applied: [String: String] = [:]
    private var shelfTapTime: TimeInterval = 0
    private var longPressTimer: Timer?
    private var longPressFired = false

    func applicationDidFinishLaunching(_ note: Notification) {
        Prefs.register()
        NSApp.mainMenu = MenuBuilder.mainMenu()
        ItemStore.shared.refreshRefs()
        ShelfController.shared.setup()

        dragMonitor.onStart = { ShelfController.shared.externalDragBegan() }
        dragMonitor.onMove = { ShelfController.shared.externalDragMoved($0) }
        dragMonitor.onEnd = { ShelfController.shared.externalDragEnded() }
        dragMonitor.start()

        screenshots.onNew = { urls in
            ShelfController.shared.add(Importer.fileItems(urls, stack: false))
        }

        HotKeys.shared.install()
        NSApp.servicesProvider = ServiceProvider()
        NSUpdateDynamicServices()

        applyPrefs(force: true)
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.applyPrefs(force: false)
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            ItemStore.shared.refreshRefs()
        }

        if !Prefs.onboarded {
            OnboardingWindowController.shared.show()
        } else if !ItemStore.shared.items.isEmpty {
            switch Prefs.idle {
            case .stay: ShelfController.shared.show()
            case .tuck: ShelfController.shared.peek()
            case .hide: break
            }
        }
    }

    /// Re-applies settings. Called for every defaults change, so each part only acts when its own values changed.
    private func applyPrefs(force: Bool) {
        func changed(_ key: String, _ value: String) -> Bool {
            if !force && applied[key] == value { return false }
            applied[key] = value
            return true
        }

        if changed("icons", "\(Prefs.showMenuBar)\(Prefs.showDock)") {
            StatusBarController.shared.setVisible(Prefs.showMenuBar)
            let policy: NSApplication.ActivationPolicy = Prefs.showDock ? .regular : .accessory
            if NSApp.activationPolicy() != policy {
                NSApp.setActivationPolicy(policy)
                if policy == .accessory { DispatchQueue.main.async { SettingsWindowController.shared.window?.makeKeyAndOrderFront(nil) } }
            }
        }

        let hk = [PK.hkShelfKey, PK.hkShelfMods, PK.hkClipKey, PK.hkClipMods, PK.hkPasteKey, PK.hkPasteMods]
            .map { "\(Prefs.d.integer(forKey: $0))" }.joined(separator: ",")
        if changed("hotkeys", hk) { registerHotKeys() }

        if changed("clip", "\(Prefs.clipEnabled)") { ClipboardHistory.shared.setEnabled(Prefs.clipEnabled) }

        if changed("shots", "\(Prefs.screenshots)") {
            if Prefs.screenshots { screenshots.start() } else { screenshots.stop() }
        }

        let look = [Prefs.edge.rawValue, Prefs.size.rawValue, Prefs.heightMode.rawValue, Prefs.theme.rawValue,
                    "\(Prefs.showNames)", "\(Prefs.showInfo)", "\(Prefs.quickLookIcons)", "\(Prefs.verticalPos)"].joined(separator: ",")
        if changed("look", look), !force { ShelfController.shared.relayout(animated: true) }

        if changed("idle", "\(Prefs.idle.rawValue)\(Prefs.hideWhenEmpty)"), !force { ShelfController.shared.scheduleIdle() }
    }

    private func registerHotKeys() {
        let s = Prefs.shortcut(PK.hkShelfKey, PK.hkShelfMods)
        HotKeys.shared.register(id: 1, keyCode: s.key, mods: s.mods) { [weak self] down in self?.shelfHotKey(down) }
        let c = Prefs.shortcut(PK.hkClipKey, PK.hkClipMods)
        HotKeys.shared.register(id: 2, keyCode: c.key, mods: c.mods) { down in
            if down { ClipboardWindowController.shared.toggle() }
        }
        let p = Prefs.shortcut(PK.hkPasteKey, PK.hkPasteMods)
        HotKeys.shared.register(id: 3, keyCode: p.key, mods: p.mods) { down in
            if down { ShelfController.shared.pasteClipboard() }
        }
    }

    /// Tap: toggle. Double tap: save the clipboard to the shelf. Hold: bring back the last removed items.
    private func shelfHotKey(_ down: Bool) {
        if down {
            longPressFired = false
            longPressTimer?.invalidate()
            longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in
                self?.longPressFired = true
                if ItemStore.shared.restoreLast() { ShelfController.shared.show() } else { NSSound.beep() }
            }
            return
        }
        longPressTimer?.invalidate()
        if longPressFired { longPressFired = false; return }
        let now = ProcessInfo.processInfo.systemUptime
        if now - shelfTapTime < 0.35 {
            shelfTapTime = 0
            ShelfController.shared.pasteClipboard()
        } else {
            shelfTapTime = now
            ShelfController.shared.toggle()
        }
    }

    // Files dropped on the Dock icon or sent with `open -a Tuck`.
    func application(_ application: NSApplication, open urls: [URL]) {
        ShelfController.shared.add(Importer.fileItems(urls, stack: Prefs.stackMultiple && urls.count > 1))
    }

    // Opening Tuck again (e.g. double-clicking it in Finder) shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return false
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? { MenuBuilder.appMenu() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// Finder › Services › Add to Tuck
final class ServiceProvider: NSObject {
    @objc func addToTuck(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        Importer.importFrom(pboard) { items in ShelfController.shared.add(items) }
    }
}

// MARK: - Welcome screen

final class OnboardingWindowController: NSWindowController {
    static let shared = OnboardingWindowController()

    init() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 440),
                         styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        super.init(window: w)
        w.contentViewController = NSHostingController(rootView: OnboardingView { [weak self] in
            Prefs.onboarded = true
            self?.close()
        })
        w.setContentSize(NSSize(width: 560, height: 440))
        w.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    func show() {
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

struct OnboardingView: View {
    var done: () -> Void
    @Local private var page = 0
    @AppStorage(PK.edge) private var edge: ShelfEdge = .right
    @AppStorage(PK.showMenuBar) private var menuBar = true
    @Local private var login = LoginItem.isEnabled
    @Local private var demoOffset: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch page {
                case 0: welcome
                case 1: howItWorks
                default: setup
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.25), value: page)

            HStack {
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { i in
                        Circle().fill(i == page ? Color.accentColor : Color.secondary.opacity(0.3)).frame(width: 7, height: 7)
                    }
                }
                Spacer()
                if page > 0 { Button("Back") { page -= 1 } }
                Button(page == 2 ? "Get Started" : "Continue") {
                    if page == 2 { done() } else { page += 1 }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
            .padding(20)
        }
        .frame(width: 560, height: 440)
    }

    private var welcome: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 128, height: 128)
            Text("Welcome to Tuck").font(.system(size: 28, weight: .bold))
            Text("Drag and drop, made easy. Tuck gives you a shelf at the edge of your screen to park files, text, images and links while you find where they go.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(width: 420)
        }
    }

    private var howItWorks: some View {
        VStack(spacing: 22) {
            Text("How it works").font(.system(size: 24, weight: .bold))
            HStack(alignment: .top, spacing: 26) {
                step("hand.draw", "1. Start dragging", "Drag a file from Finder, or text or an image from any app.")
                step("sidebar.right", "2. Drop it on the shelf", "The shelf slides in from the screen edge.")
                step("arrow.up.right.square", "3. Drag it out later", "Switch apps or Spaces, then drag it to where it goes.")
            }
            Text("Press **F5** to show or hide the shelf. Press it twice to save the clipboard. Hold it to bring back what you last removed.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(width: 440)
        }
    }

    private func step(_ symbol: String, _ title: String, _ sub: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 30)).foregroundStyle(Color.accentColor).frame(height: 38)
            Text(title).font(.headline)
            Text(sub).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(width: 140)
    }

    private var setup: some View {
        VStack(spacing: 18) {
            Text("Make it yours").font(.system(size: 24, weight: .bold))
            EdgePreview(edge: edge, size: .medium).scaleEffect(1.3).padding(10)
            Form {
                Picker("Shelf position", selection: $edge) {
                    ForEach(ShelfEdge.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Show icon in the menu bar", isOn: $menuBar)
                Toggle("Open Tuck at login", isOn: $login).onChange(of: login) { _, v in LoginItem.set(v) }
            }
            .formStyle(.grouped)
            .frame(width: 400, height: 150)
            .scrollDisabled(true)
        }
    }
}
