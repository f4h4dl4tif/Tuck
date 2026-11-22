import AppKit

// MARK: - Option enums

enum ShelfEdge: String, CaseIterable, Identifiable {
    case left, right
    var id: String { rawValue }
    var title: String { self == .left ? "Left" : "Right" }
}

enum AppearMode: String, CaseIterable, Identifiable {
    case dragStart, nearEdge, atCursor, manual
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dragStart: return "As soon as you start dragging"
        case .nearEdge: return "When the cursor reaches the screen edge"
        case .atCursor: return "Next to the mouse cursor"
        case .manual: return "Only with the shortcut or menu bar icon"
        }
    }
}

enum ScreenChoice: String, CaseIterable, Identifiable {
    case mouse, main
    var id: String { rawValue }
    var title: String { self == .mouse ? "Screen with the mouse cursor" : "Main screen" }
}

enum ShelfSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum HeightMode: String, CaseIterable, Identifiable {
    case automatic, biggest
    var id: String { rawValue }
    var title: String { self == .automatic ? "Fit to items" : "Biggest size" }
}

enum ThemeMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum IdleBehavior: String, CaseIterable, Identifiable {
    case stay, tuck, hide
    var id: String { rawValue }
    var title: String {
        switch self {
        case .stay: return "Stay on screen"
        case .tuck: return "Tuck away into a tab at the screen edge"
        case .hide: return "Hide completely"
        }
    }
}

// MARK: - Keys

enum PK {
    static let edge = "edge"
    static let appearMode = "appearMode"
    static let screen = "screenChoice"
    static let size = "shelfSize"
    static let height = "heightMode"
    static let theme = "theme"
    static let idle = "idleBehavior"
    static let hideWhenEmpty = "hideWhenEmpty"
    static let showNames = "showNames"
    static let showInfo = "showInfo"
    static let qlIcons = "quickLookIcons"
    static let removeAfterDrag = "removeAfterDragOut"
    static let stackMultiple = "stackMultiple"
    static let fnToggle = "fnToggle"
    static let pruneMissing = "pruneMissing"
    static let recentLimit = "recentlyRemovedLimit"
    static let showMenuBar = "showMenuBarIcon"
    static let showDock = "showDockIcon"
    static let verticalPos = "verticalPosition"
    static let clipEnabled = "clipboardEnabled"
    static let clipMax = "clipboardMax"
    static let clipSkipConcealed = "clipboardSkipConcealed"
    static let clipIgnored = "clipboardIgnoredApps"
    static let dragIgnored = "dragIgnoredApps"
    static let screenshots = "addScreenshots"
    static let onboarded = "didOnboard"
    static let hkShelfKey = "hotkeyShelfKey"
    static let hkShelfMods = "hotkeyShelfMods"
    static let hkClipKey = "hotkeyClipKey"
    static let hkClipMods = "hotkeyClipMods"
    static let hkPasteKey = "hotkeyPasteKey"
    static let hkPasteMods = "hotkeyPasteMods"
    static let menuBarDropShow = "menuBarDragShows"
}

// MARK: - Accessors

enum Prefs {
    static var d: UserDefaults { .standard }

    static let defaultClipIgnored = [
        "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
        "org.keepassxc.keepassxc", "com.apple.keychainaccess", "com.apple.Passwords",
        "com.lastpass.LastPass", "com.dashlane.dashlanephonefinal", "in.sinew.Enpass-Desktop",
    ]

    static func register() {
        d.register(defaults: [
            PK.edge: ShelfEdge.right.rawValue,
            PK.appearMode: AppearMode.dragStart.rawValue,
            PK.screen: ScreenChoice.mouse.rawValue,
            PK.size: ShelfSize.medium.rawValue,
            PK.height: HeightMode.automatic.rawValue,
            PK.theme: ThemeMode.system.rawValue,
            PK.idle: IdleBehavior.stay.rawValue,
            PK.hideWhenEmpty: true,
            PK.showNames: true,
            PK.showInfo: true,
            PK.qlIcons: true,
            PK.removeAfterDrag: true,
            PK.stackMultiple: true,
            PK.fnToggle: true,
            PK.pruneMissing: false,
            PK.recentLimit: 20,
            PK.showMenuBar: true,
            PK.showDock: false,
            PK.verticalPos: 0.5,
            PK.clipEnabled: true,
            PK.clipMax: 50,
            PK.clipSkipConcealed: true,
            PK.clipIgnored: defaultClipIgnored,
            PK.dragIgnored: [String](),
            PK.screenshots: false,
            PK.onboarded: false,
            PK.hkShelfKey: 96, // F5
            PK.hkShelfMods: 0,
            PK.hkClipKey: 9, // V
            PK.hkClipMods: 256 | 2048 | 4096, // ⌃⌥⌘
            PK.hkPasteKey: -1,
            PK.hkPasteMods: 0,
            PK.menuBarDropShow: true,
        ])
    }

    private static func e<T: RawRepresentable>(_ k: String, _ def: T) -> T where T.RawValue == String {
        T(rawValue: d.string(forKey: k) ?? "") ?? def
    }

    static var edge: ShelfEdge { get { e(PK.edge, .right) } set { d.set(newValue.rawValue, forKey: PK.edge) } }
    static var appearMode: AppearMode { e(PK.appearMode, .dragStart) }
    static var screenChoice: ScreenChoice { e(PK.screen, .mouse) }
    static var size: ShelfSize { e(PK.size, .medium) }
    static var heightMode: HeightMode { e(PK.height, .automatic) }
    static var theme: ThemeMode { e(PK.theme, .system) }
    static var idle: IdleBehavior { e(PK.idle, .stay) }
    static var hideWhenEmpty: Bool { d.bool(forKey: PK.hideWhenEmpty) }
    static var showNames: Bool { d.bool(forKey: PK.showNames) }
    static var showInfo: Bool { d.bool(forKey: PK.showInfo) }
    static var quickLookIcons: Bool { d.bool(forKey: PK.qlIcons) }
    static var removeAfterDrag: Bool { d.bool(forKey: PK.removeAfterDrag) }
    static var stackMultiple: Bool { d.bool(forKey: PK.stackMultiple) }
    static var fnToggle: Bool { d.bool(forKey: PK.fnToggle) }
    static var pruneMissing: Bool { d.bool(forKey: PK.pruneMissing) }
    static var recentLimit: Int { max(1, d.integer(forKey: PK.recentLimit)) }
    static var showMenuBar: Bool { d.bool(forKey: PK.showMenuBar) }
    static var showDock: Bool { d.bool(forKey: PK.showDock) }
    static var verticalPos: Double { get { d.double(forKey: PK.verticalPos) } set { d.set(newValue, forKey: PK.verticalPos) } }
    static var clipEnabled: Bool { d.bool(forKey: PK.clipEnabled) }
    static var clipMax: Int { min(200, max(5, d.integer(forKey: PK.clipMax))) }
    static var clipSkipConcealed: Bool { d.bool(forKey: PK.clipSkipConcealed) }
    static var clipIgnored: [String] { d.stringArray(forKey: PK.clipIgnored) ?? [] }
    static var dragIgnored: [String] { d.stringArray(forKey: PK.dragIgnored) ?? [] }
    static var screenshots: Bool { d.bool(forKey: PK.screenshots) }
    static var onboarded: Bool { get { d.bool(forKey: PK.onboarded) } set { d.set(newValue, forKey: PK.onboarded) } }
    static var menuBarDragShows: Bool { d.bool(forKey: PK.menuBarDropShow) }

    static func shortcut(_ keyK: String, _ modK: String) -> (key: Int, mods: Int) {
        (d.integer(forKey: keyK), d.integer(forKey: modK))
    }

    static func resetAll() {
        if let id = Bundle.main.bundleIdentifier { d.removePersistentDomain(forName: id) }
        d.set(true, forKey: PK.onboarded)
    }
}
