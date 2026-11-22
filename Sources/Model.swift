import AppKit

extension Notification.Name {
    static let shelfItemsChanged = Notification.Name("TuckShelfItemsChanged")
}

struct FileRef: Codable, Hashable {
    var path: String
    var bookmark: Data?

    init(url: URL) {
        path = url.path
        bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    var url: URL { URL(fileURLWithPath: path) }

    /// Follows the file if it was moved or renamed since it was added.
    mutating func refresh() {
        guard let b = bookmark else { return }
        var stale = false
        guard let u = try? URL(resolvingBookmarkData: b, options: [.withoutUI, .withoutMounting],
                               relativeTo: nil, bookmarkDataIsStale: &stale) else { return }
        if u.path != path || stale {
            path = u.path
            if let nb = try? u.bookmarkData() { bookmark = nb }
        }
    }
}

enum ItemKind: String, Codable { case file, stack, text, image, link, color }

struct ShelfItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: ItemKind
    var files: [FileRef]
    var text: String? = nil
    var customName: String? = nil
    var locked = false
    var owned = false
    var added = Date()

    var urls: [URL] { files.map(\.url) }
    var url: URL { files.first?.url ?? URL(fileURLWithPath: "/") }
    var isStack: Bool { kind == .stack }

    var exists: Bool { files.contains { FileManager.default.fileExists(atPath: $0.path) } }
    var inTrash: Bool { files.contains { $0.path.contains("/.Trash/") } }

    var displayName: String {
        if let c = customName, !c.isEmpty { return c }
        switch kind {
        case .stack: return "\(files.count) Items"
        case .text, .link, .color: return url.deletingPathExtension().lastPathComponent
        case .file, .image: return url.lastPathComponent
        }
    }

    var info: String {
        switch kind {
        case .stack:
            return "Stack · \(files.count) items"
        case .text:
            return "\((text ?? "").count) characters"
        case .link:
            return URL(string: text ?? "")?.host ?? "Link"
        case .color:
            return text ?? "Color"
        case .file, .image:
            let u = url
            guard FileManager.default.fileExists(atPath: u.path) else { return "Missing" }
            let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .isPackageKey])
            if v?.isDirectory == true && v?.isPackage != true { return "Folder" }
            return ByteCountFormatter.string(fromByteCount: Int64(v?.fileSize ?? 0), countStyle: .file)
        }
    }
}

struct RemovedBatch: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var items: [ShelfItem]

    var title: String {
        let first = items.first?.displayName ?? "Items"
        return items.count > 1 ? "\(first) and \(items.count - 1) more" : first
    }
}

final class ItemStore {
    static let shared = ItemStore()

    private(set) var items: [ShelfItem] = []
    private(set) var removed: [RemovedBatch] = []

    let baseDir: URL
    let contentDir: URL
    private var stateURL: URL { baseDir.appendingPathComponent("shelf.json") }

    private struct State: Codable { var items: [ShelfItem]; var removed: [RemovedBatch] }

    init() {
        let fm = FileManager.default
        baseDir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tuck", isDirectory: true)
        contentDir = baseDir.appendingPathComponent("Content", isDirectory: true)
        try? fm.createDirectory(at: contentDir, withIntermediateDirectories: true)
        load()
    }

    func item(_ id: UUID) -> ShelfItem? { items.first { $0.id == id } }

    // MARK: Mutations

    func add(_ new: [ShelfItem]) {
        guard !new.isEmpty else { return }
        // Skip plain files that are already on the shelf.
        let existing = Set(items.filter { $0.kind == .file }.map { $0.url.path })
        let fresh = new.filter { !($0.kind == .file && existing.contains($0.url.path)) }
        guard !fresh.isEmpty else { return }
        items.insert(contentsOf: fresh, at: 0)
        changed()
    }

    func remove(_ ids: Set<UUID>) {
        let gone = items.filter { ids.contains($0.id) }
        guard !gone.isEmpty else { return }
        items.removeAll { ids.contains($0.id) }
        removed.insert(RemovedBatch(items: gone), at: 0)
        trimRemoved()
        changed()
    }

    func removeAllUnlocked() {
        remove(Set(items.filter { !$0.locked }.map(\.id)))
    }

    func update(_ id: UUID, _ f: (inout ShelfItem) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        f(&items[i])
        changed()
    }

    func setLocked(_ ids: Set<UUID>, _ locked: Bool) {
        for i in items.indices where ids.contains(items[i].id) { items[i].locked = locked }
        changed()
    }

    func replace(_ ids: [UUID], with new: [ShelfItem]) {
        guard let first = items.firstIndex(where: { ids.contains($0.id) }) else { return }
        items.removeAll { ids.contains($0.id) }
        items.insert(contentsOf: new, at: min(first, items.count))
        changed()
    }

    func move(_ ids: [UUID], toIndex index: Int) {
        let moving = items.filter { ids.contains($0.id) }
        guard !moving.isEmpty else { return }
        let before = items[..<min(index, items.count)].filter { ids.contains($0.id) }.count
        items.removeAll { ids.contains($0.id) }
        let at = max(0, min(items.count, index - before))
        items.insert(contentsOf: moving, at: at)
        changed()
    }

    // MARK: Recently removed

    @discardableResult
    func restoreLast() -> Bool {
        guard let b = removed.first else { return false }
        restore(b.id)
        return true
    }

    func restore(_ batchID: UUID) {
        guard let i = removed.firstIndex(where: { $0.id == batchID }) else { return }
        var batch = removed.remove(at: i)
        for j in batch.items.indices {
            for k in batch.items[j].files.indices { batch.items[j].files[k].refresh() }
        }
        let alive = batch.items.filter { $0.exists }
        let present = Set(items.map(\.id))
        items.insert(contentsOf: alive.filter { !present.contains($0.id) }, at: 0)
        changed()
    }

    func clearRemoved() {
        let all = removed
        removed.removeAll()
        all.forEach { purgeOwned($0.items) }
        changed()
    }

    private func trimRemoved() {
        while removed.count > Prefs.recentLimit {
            let b = removed.removeLast()
            purgeOwned(b.items)
        }
    }

    /// Deletes app-owned content (snippets, images…) once nothing references it any more.
    private func purgeOwned(_ gone: [ShelfItem]) {
        let live = Set((items + removed.flatMap(\.items)).flatMap { $0.files.map(\.path) })
        for item in gone where item.owned {
            for f in item.files where !live.contains(f.path) {
                let dir = f.url.deletingLastPathComponent()
                if dir.path.hasPrefix(contentDir.path), dir.path != contentDir.path {
                    try? FileManager.default.removeItem(at: dir)
                }
            }
        }
    }

    // MARK: Maintenance

    func refreshRefs() {
        var dirty = false
        for i in items.indices {
            for j in items[i].files.indices {
                let before = items[i].files[j].path
                items[i].files[j].refresh()
                if before != items[i].files[j].path { dirty = true }
            }
        }
        if Prefs.pruneMissing {
            let missing = items.filter { !$0.exists }.map(\.id)
            if !missing.isEmpty { remove(Set(missing)); return }
        }
        if dirty { changed() }
    }

    func clearAllStorage() {
        items.removeAll()
        removed.removeAll()
        try? FileManager.default.removeItem(at: contentDir)
        try? FileManager.default.createDirectory(at: contentDir, withIntermediateDirectories: true)
        changed()
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: stateURL),
              let s = try? JSONDecoder().decode(State.self, from: data) else { return }
        items = s.items
        removed = s.removed
    }

    private func save() {
        let s = State(items: items, removed: removed)
        if let data = try? JSONEncoder().encode(s) { try? data.write(to: stateURL, options: .atomic) }
    }

    private func changed() {
        save()
        NotificationCenter.default.post(name: .shelfItemsChanged, object: nil)
    }
}
