import AppKit
import SwiftUI
import ServiceManagement

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Tuck: login item change failed: \(error)")
        }
    }
}

final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()
    private let tabs = NSTabViewController()

    private static let panes: [(String, String, AnyView)] = [
        ("General", "gearshape", AnyView(GeneralPane())),
        ("Shelf", "sidebar.right", AnyView(ShelfPane())),
        ("Behavior", "hand.draw", AnyView(BehaviorPane())),
        ("Clipboard", "list.clipboard", AnyView(ClipboardPane())),
        ("Advanced", "slider.horizontal.3", AnyView(AdvancedPane())),
        ("About", "info.circle", AnyView(AboutPane())),
    ]

    init() {
        tabs.tabStyle = .toolbar
        for (title, symbol, view) in Self.panes {
            let host = NSHostingController(rootView: view)
            host.sizingOptions = .preferredContentSize
            let item = NSTabViewItem(viewController: host)
            item.label = title
            item.identifier = title
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            tabs.addTabViewItem(item)
        }
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(tab: String? = nil) {
        if let tab, let i = tabs.tabViewItems.firstIndex(where: { ($0.identifier as? String) == tab }) {
            tabs.selectedTabViewItemIndex = i
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: - Panes

private let paneWidth: CGFloat = 540

struct GeneralPane: View {
    @AppStorage(PK.showMenuBar) private var showMenuBar = true
    @AppStorage(PK.showDock) private var showDock = false
    @Local private var launchAtLogin = LoginItem.isEnabled

    var body: some View {
        Form {
            Section {
                Toggle("Open Tuck at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, v in LoginItem.set(v) }
            }
            Section {
                Toggle("Show icon in the menu bar", isOn: $showMenuBar)
                Toggle("Show icon in the Dock", isOn: $showDock)
                if !showMenuBar && !showDock {
                    Label("Tuck still works. Use the keyboard shortcut, or open Tuck again from Finder to see Settings.",
                          systemImage: "info.circle")
                        .font(.callout).foregroundStyle(.secondary)
                }
            } header: { Text("Icons") }
            Section {
                LabeledContent("Show or hide the shelf") { ShortcutField(keyKey: PK.hkShelfKey, modsKey: PK.hkShelfMods) }
                Text("Press it twice quickly to put what’s on the clipboard on the shelf. Hold it for a second to bring back the items you last removed. On a laptop keyboard you may need to hold fn for F-keys.")
                    .font(.caption).foregroundStyle(.secondary)
                LabeledContent("Paste clipboard to shelf") { ShortcutField(keyKey: PK.hkPasteKey, modsKey: PK.hkPasteMods) }
                LabeledContent("Show clipboard history") { ShortcutField(keyKey: PK.hkClipKey, modsKey: PK.hkClipMods) }
            } header: { Text("Keyboard Shortcuts") }
        }
        .formStyle(.grouped)
        .frame(width: paneWidth, height: 470)
    }
}

struct ShelfPane: View {
    @AppStorage(PK.edge) private var edge: ShelfEdge = .right
    @AppStorage(PK.appearMode) private var appear: AppearMode = .dragStart
    @AppStorage(PK.screen) private var screen: ScreenChoice = .mouse
    @AppStorage(PK.size) private var size: ShelfSize = .medium
    @AppStorage(PK.height) private var height: HeightMode = .automatic
    @AppStorage(PK.theme) private var theme: ThemeMode = .system
    @AppStorage(PK.showNames) private var showNames = true
    @AppStorage(PK.showInfo) private var showInfo = true
    @AppStorage(PK.qlIcons) private var qlIcons = true

    var body: some View {
        Form {
            Section {
                HStack(alignment: .center, spacing: 18) {
                    EdgePreview(edge: edge, size: size)
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Screen edge", selection: $edge) {
                            ForEach(ShelfEdge.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Text("You can also drag the grip at the top of the shelf to move it up or down, or across to the other edge.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Picker("Show on", selection: $screen) {
                    ForEach(ScreenChoice.allCases) { Text($0.title).tag($0) }
                }
            } header: { Text("Position") }
            Section {
                Picker("When dragging, show the shelf", selection: $appear) {
                    ForEach(AppearMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
            } header: { Text("Appear") }
            Section {
                Picker("Size", selection: $size) {
                    ForEach(ShelfSize.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Height", selection: $height) {
                    ForEach(HeightMode.allCases) { Text($0.title).tag($0) }
                }
                Picker("Appearance", selection: $theme) {
                    ForEach(ThemeMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Show file names", isOn: $showNames)
                Toggle("Show file size and details", isOn: $showInfo)
                Toggle("Use Quick Look previews as icons", isOn: $qlIcons)
            } header: { Text("Look") }
        }
        .formStyle(.grouped)
        .frame(width: paneWidth, height: 640)
        .onChange(of: qlIcons) { _, _ in Thumbnails.shared.purge() }
    }
}

/// A tiny drawing of a screen showing where the shelf sits.
struct EdgePreview: View {
    var edge: ShelfEdge
    var size: ShelfSize

    var body: some View {
        let w: CGFloat = size == .small ? 12 : (size == .medium ? 15 : 19)
        ZStack(alignment: edge == .left ? .leading : .trailing) {
            RoundedRectangle(cornerRadius: 6)
                .fill(LinearGradient(colors: [.blue.opacity(0.55), .purple.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing))
            VStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.85)).frame(width: w - 6, height: w - 6)
                }
            }
            .padding(.vertical, 6)
            .frame(width: w)
            .background(RoundedRectangle(cornerRadius: 4).fill(.ultraThinMaterial))
            .padding(4)
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: edge)
        }
        .frame(width: 120, height: 76)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.2)))
    }
}

struct BehaviorPane: View {
    @AppStorage(PK.idle) private var idle: IdleBehavior = .stay
    @AppStorage(PK.hideWhenEmpty) private var hideWhenEmpty = true
    @AppStorage(PK.removeAfterDrag) private var removeAfterDrag = true
    @AppStorage(PK.stackMultiple) private var stackMultiple = true
    @AppStorage(PK.fnToggle) private var fnToggle = true
    @AppStorage(PK.pruneMissing) private var pruneMissing = false
    @AppStorage(PK.recentLimit) private var recentLimit = 20
    @AppStorage(PK.menuBarDropShow) private var menuBarDrag = true

    var body: some View {
        Form {
            Section {
                Picker("When you’re not using the shelf", selection: $idle) {
                    ForEach(IdleBehavior.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Hide the shelf when it’s empty", isOn: $hideWhenEmpty)
            } header: { Text("Shelf") }
            Section {
                Toggle("Remove items from the shelf after dragging them out", isOn: $removeAfterDrag)
                Text("Locked items always stay. Hold ⌥ while dragging out to copy, or ⌘ to move, just like in Finder.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Combine multiple files dropped at once into a stack", isOn: $stackMultiple)
                Toggle("Remove items whose files no longer exist", isOn: $pruneMissing)
                Stepper("Remember the last \(recentLimit) removals", value: $recentLimit, in: 1...100)
            } header: { Text("Items") }
            Section {
                Toggle("Hold fn while dragging to show or hide the shelf", isOn: $fnToggle)
                Toggle("Show the shelf when dragging onto the menu bar icon", isOn: $menuBarDrag)
                AppListEditor(key: PK.dragIgnored, title: "Don’t show the shelf automatically when dragging from:")
            } header: { Text("Dragging") }
        }
        .formStyle(.grouped)
        .frame(width: paneWidth, height: 600)
    }
}

struct ClipboardPane: View {
    @AppStorage(PK.clipEnabled) private var enabled = true
    @AppStorage(PK.clipMax) private var maxItems = 50
    @AppStorage(PK.clipSkipConcealed) private var skipConcealed = true

    var body: some View {
        Form {
            Section {
                Toggle("Keep a history of things you copy", isOn: $enabled)
                LabeledContent("Remember up to") {
                    HStack {
                        Slider(value: Binding(get: { Double(maxItems) }, set: { maxItems = Int($0) }), in: 10...200, step: 10)
                            .frame(width: 200)
                        Text("\(maxItems) items").monospacedDigit().frame(width: 70, alignment: .trailing)
                    }
                }
                .disabled(!enabled)
                Text("Pinned items don’t count toward the limit and are never removed automatically.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Show Clipboard History…") { ClipboardWindowController.shared.show() }
                    Button("Clear Unpinned") { ClipboardHistory.shared.clearUnpinned() }
                }
            } header: { Text("History") }
            Section {
                Toggle("Ignore passwords and other private items", isOn: $skipConcealed)
                AppListEditor(key: PK.clipIgnored, title: "Never save what’s copied in:")
            } header: { Text("Privacy") }
        }
        .formStyle(.grouped)
        .frame(width: paneWidth, height: 540)
        .onChange(of: maxItems) { _, _ in ClipboardHistory.shared.applyLimit() }
    }
}

struct AdvancedPane: View {
    @AppStorage(PK.screenshots) private var screenshots = false
    @Local private var confirmReset = false
    @Local private var confirmClear = false

    var body: some View {
        Form {
            Section {
                Toggle("Add new screenshots to the shelf", isOn: $screenshots)
                Text("Watching: \(ScreenshotWatcher.screenshotFolder().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("Screenshots") }
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("**Finder:** right-click files › Services › **Add to Tuck**. You can give it a shortcut in System Settings › Keyboard › Keyboard Shortcuts › Services.")
                    Text("**Dock:** drop files onto Tuck’s Dock icon.")
                    Text("**Terminal:** `open -a Tuck file…`")
                }
                .font(.callout)
                .textSelection(.enabled)
            } header: { Text("Other Ways to Add Items") }
            Section {
                HStack {
                    Button("Show Storage Folder") { NSWorkspace.shared.open(ItemStore.shared.baseDir) }
                    Button("Show Welcome Screen") { OnboardingWindowController.shared.show() }
                }
                HStack {
                    Button("Clear Shelf & Storage…") { confirmClear = true }
                    Button("Reset All Settings…") { confirmReset = true }
                }
            } header: { Text("Maintenance") }
        }
        .formStyle(.grouped)
        .frame(width: paneWidth, height: 470)
        .alert("Clear the shelf and all stored snippets?", isPresented: $confirmClear) {
            Button("Clear", role: .destructive) { ItemStore.shared.clearAllStorage() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your own files are not touched. Text, images and links saved by Tuck are deleted.")
        }
        .alert("Reset all settings to their defaults?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { Prefs.resetAll() }
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct AboutPane: View {
    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "Version \(v) (\(b))"
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 112, height: 112)
            Text("Tuck").font(.system(size: 26, weight: .semibold))
            Text(version).foregroundStyle(.secondary)
            Text("A shelf at the edge of your screen that makes drag and drop easy. Park files, text, images and links, then drag them where they need to go.")
                .multilineTextAlignment(.center)
                .frame(width: 380)
                .foregroundStyle(.secondary)
            HStack(spacing: 18) {
                tip("hand.draw", "Start a drag", "and the shelf slides in")
                tip("lock", "Lock items", "to keep them after use")
                tip("keyboard", "Press F5", "to show or hide")
            }
            .padding(.top, 6)
        }
        .padding(30)
        .frame(width: paneWidth, height: 400)
    }

    private func tip(_ symbol: String, _ title: String, _ sub: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(Color.accentColor).frame(height: 24)
            Text(title).font(.callout.weight(.medium))
            Text(sub).font(.caption).foregroundStyle(.secondary)
        }
        .frame(width: 130)
    }
}

// MARK: - Controls

struct ShortcutField: View {
    let keyKey: String
    let modsKey: String
    @AppStorage private var key: Int
    @AppStorage private var mods: Int
    @Local private var recording = false
    @Local private var monitor: Any?

    init(keyKey: String, modsKey: String) {
        self.keyKey = keyKey
        self.modsKey = modsKey
        _key = AppStorage(wrappedValue: -1, keyKey)
        _mods = AppStorage(wrappedValue: 0, modsKey)
    }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: toggleRecording) {
                Text(recording ? "Type shortcut…" : (key < 0 ? "Record Shortcut" : KeyNames.string(keyCode: key, mods: mods)))
                    .frame(minWidth: 110)
                    .foregroundStyle(recording ? Color.accentColor : .primary)
            }
            if key >= 0 && !recording {
                Button { key = -1; mods = 0 } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Clear shortcut")
            }
        }
        .onDisappear(perform: stop)
    }

    private func toggleRecording() {
        if recording { stop(); return }
        recording = true
        HotKeys.shared.suspended = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let code = Int(e.keyCode)
            let m = KeyNames.carbonMods(e.modifierFlags)
            if code == 53 && m == 0 { stop(); return nil }               // esc cancels
            if (code == 51 || code == 117) && m == 0 { key = -1; mods = 0; stop(); return nil }
            if m == 0 && !KeyNames.isFunctionKey(code) { NSSound.beep(); return nil }
            key = code
            mods = m
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        HotKeys.shared.suspended = false
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
    }
}

/// Edits a list of app bundle identifiers stored in UserDefaults.
struct AppListEditor: View {
    let key: String
    let title: String
    @Local private var ids: [String] = []
    @Local private var selection: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
            List(selection: $selection) {
                ForEach(ids, id: \.self) { id in
                    HStack(spacing: 8) {
                        Image(nsImage: icon(id)).resizable().frame(width: 18, height: 18)
                        Text(name(id))
                        Spacer()
                        Text(id).font(.caption).foregroundStyle(.tertiary)
                    }
                    .tag(id)
                }
            }
            .frame(height: 110)
            .overlay {
                if ids.isEmpty { Text("No apps").foregroundStyle(.secondary) }
            }
            HStack(spacing: 0) {
                Button { add() } label: { Image(systemName: "plus").frame(width: 22, height: 18) }
                Button {
                    if let s = selection { ids.removeAll { $0 == s }; save() }
                } label: { Image(systemName: "minus").frame(width: 22, height: 18) }
                .disabled(selection == nil)
            }
            .buttonStyle(.borderless)
        }
        .onAppear { ids = UserDefaults.standard.stringArray(forKey: key) ?? [] }
    }

    private func appURL(_ id: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }

    private func name(_ id: String) -> String {
        guard let u = appURL(id) else { return id }
        return FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: "")
    }

    private func icon(_ id: String) -> NSImage {
        guard let u = appURL(id) else { return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage() }
        return NSWorkspace.shared.icon(forFile: u.path)
    }

    private func add() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.application]
        p.allowsMultipleSelection = true
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.prompt = "Add"
        guard p.runModal() == .OK else { return }
        for u in p.urls {
            if let id = Bundle(url: u)?.bundleIdentifier, !ids.contains(id) { ids.append(id) }
        }
        save()
    }

    private func save() { UserDefaults.standard.set(ids, forKey: key) }
}
