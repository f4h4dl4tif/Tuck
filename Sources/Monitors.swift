import AppKit
import Carbon

/// Notices when a drag starts anywhere on the system, by watching the drag pasteboard
/// change while the mouse button is held down. Needs no special permissions.
final class DragMonitor {
    var onStart: (() -> Void)?
    var onMove: ((NSPoint) -> Void)?
    var onEnd: (() -> Void)?

    private var downCount = NSPasteboard(name: .drag).changeCount
    private var pressTimer: Timer?
    private(set) var dragging = false
    private var monitors: [Any] = []

    func start() {
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in self?.mouseDown() }) {
            monitors.append(m)
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged, handler: { [weak self] _ in self?.check() }) {
            monitors.append(m)
        }
    }

    private func mouseDown() {
        downCount = NSPasteboard(name: .drag).changeCount
        if dragging { dragging = false; onEnd?() }
        pressTimer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        pressTimer = t
    }

    private func check() {
        guard !dragging, pressTimer != nil else { return }
        let pb = NSPasteboard(name: .drag)
        guard pb.changeCount != downCount else { return }
        downCount = pb.changeCount
        guard Importer.canImport(pb) else { return }
        dragging = true
        onStart?()
    }

    private func tick() {
        if NSEvent.pressedMouseButtons & 1 == 0 {
            pressTimer?.invalidate()
            pressTimer = nil
            if dragging {
                dragging = false
                onEnd?()
            }
            return
        }
        if dragging { onMove?(NSEvent.mouseLocation) } else { check() }
    }
}

// MARK: - Global hot keys (Carbon; no Accessibility permission required)

final class HotKeys {
    static let shared = HotKeys()

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: (Bool) -> Void] = [:]
    private var pressed = Set<UInt32>()
    private var installed = false
    var suspended = false

    func install() {
        guard !installed else { return }
        installed = true
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            guard let event else { return noErr }
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            HotKeys.shared.fire(hk.id, down: down)
            return noErr
        }, 2, &specs, nil, nil)
    }

    private func fire(_ id: UInt32, down: Bool) {
        guard !suspended else { return }
        if down {
            guard !pressed.contains(id) else { return } // ignore auto-repeat
            pressed.insert(id)
        } else {
            pressed.remove(id)
        }
        handlers[id]?(down)
    }

    func register(id: UInt32, keyCode: Int, mods: Int, handler: @escaping (Bool) -> Void) {
        unregister(id: id)
        guard keyCode >= 0 else { return }
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x5455_434B), id: id) // 'TUCK'
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(mods), hkID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref {
            refs[id] = ref
            handlers[id] = handler
        }
    }

    func unregister(id: UInt32) {
        if let r = refs[id] { UnregisterEventHotKey(r) }
        refs[id] = nil
        handlers[id] = nil
    }
}

enum KeyNames {
    static let functionKeys: [Int: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9",
        109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17",
        79: "F18", 80: "F19", 90: "F20",
    ]
    static let special: [Int: String] = [
        49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 53: "⎋", 117: "⌦", 123: "←", 124: "→", 125: "↓", 126: "↑",
        115: "↖", 119: "↘", 116: "⇞", 121: "⇟", 76: "⌤",
    ]

    static func isFunctionKey(_ code: Int) -> Bool { functionKeys[code] != nil }

    static func carbonMods(_ f: NSEvent.ModifierFlags) -> Int {
        var m = 0
        if f.contains(.command) { m |= cmdKey }
        if f.contains(.option) { m |= optionKey }
        if f.contains(.control) { m |= controlKey }
        if f.contains(.shift) { m |= shiftKey }
        return m
    }

    static func string(keyCode: Int, mods: Int) -> String {
        guard keyCode >= 0 else { return "" }
        var s = ""
        if mods & controlKey != 0 { s += "⌃" }
        if mods & optionKey != 0 { s += "⌥" }
        if mods & shiftKey != 0 { s += "⇧" }
        if mods & cmdKey != 0 { s += "⌘" }
        return s + keyName(keyCode)
    }

    static func keyName(_ code: Int) -> String {
        if let f = functionKeys[code] { return f }
        if let s = special[code] { return s }
        guard let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return "#\(code)" }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return "#\(code)" }
            var dead: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var len = 0
            UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &len, &chars)
            return String(utf16CodeUnits: chars, count: len).uppercased()
        }
    }
}

// MARK: - Screenshot watcher

/// Adds new screenshots to the shelf as they are saved.
final class ScreenshotWatcher {
    private var source: DispatchSourceFileSystemObject?
    private var known = Set<String>()
    private var dir: URL?
    private var started = Date()
    var onNew: (([URL]) -> Void)?

    static func screenshotFolder() -> URL {
        if let loc = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location") {
            let u = URL(fileURLWithPath: (loc as NSString).expandingTildeInPath, isDirectory: true)
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir), isDir.boolValue { return u }
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }

    var isRunning: Bool { source != nil }

    func start() {
        stop()
        let d = Self.screenshotFolder()
        dir = d
        started = Date()
        known = Set((try? FileManager.default.contentsOfDirectory(atPath: d.path)) ?? [])
        let fd = open(d.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        s.setEventHandler { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.scan() }
        }
        s.setCancelHandler { close(fd) }
        s.resume()
        source = s
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    private func scan() {
        guard let d = dir, let names = try? FileManager.default.contentsOfDirectory(atPath: d.path) else { return }
        var fresh: [URL] = []
        for n in names where !known.contains(n) && !n.hasPrefix(".") {
            known.insert(n)
            let u = d.appendingPathComponent(n)
            guard isScreenCapture(u) else { continue }
            let created = (try? u.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            if created >= started.addingTimeInterval(-2) { fresh.append(u) }
        }
        if !fresh.isEmpty { onNew?(fresh) }
    }

    private func isScreenCapture(_ u: URL) -> Bool {
        let attr = "com.apple.metadata:kMDItemIsScreenCapture"
        if getxattr(u.path, attr, nil, 0, 0, 0) > 0 { return true }
        let n = u.lastPathComponent
        return n.hasPrefix("Screenshot") || n.hasPrefix("Screen Shot") || n.hasPrefix("Screen Recording")
    }
}
