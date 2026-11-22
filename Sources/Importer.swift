import AppKit
import UniformTypeIdentifiers

/// Turns anything dropped or pasted (files, file promises, images, links, colors, text) into shelf items.
enum Importer {
    static let jpeg = NSPasteboard.PasteboardType("public.jpeg")
    static let heic = NSPasteboard.PasteboardType("public.heic")
    static let urlName = NSPasteboard.PasteboardType("public.url-name")

    static var acceptedTypes: [NSPasteboard.PasteboardType] {
        [.fileURL, .URL, .string, .png, .tiff, .color, .rtf, jpeg, heic]
            + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
    }

    static func canImport(_ pb: NSPasteboard) -> Bool {
        guard let types = pb.types else { return false }
        let accepted = Set(acceptedTypes)
        return types.contains { accepted.contains($0) }
    }

    private static let promiseQueue: OperationQueue = {
        let q = OperationQueue()
        q.qualityOfService = .userInitiated
        return q
    }()

    static func importFrom(_ pb: NSPasteboard, completion: @escaping ([ShelfItem]) -> Void) {
        let stack = Prefs.stackMultiple

        // 1. Real files
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            completion(fileItems(urls, stack: stack))
            return
        }

        // 2. File promises (Photos, Mail, browsers…)
        if let receivers = pb.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver],
           !receivers.isEmpty {
            let dir = newContentDir()
            var received: [URL] = []
            var finalize: DispatchWorkItem?
            let schedule = {
                finalize?.cancel()
                let w = DispatchWorkItem {
                    let items = fileItems(received.sorted { $0.path < $1.path }, stack: stack, owned: true)
                    if items.isEmpty { try? FileManager.default.removeItem(at: dir) }
                    completion(items)
                }
                finalize = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
            }
            for r in receivers {
                r.receivePromisedFiles(atDestination: dir, options: [:], operationQueue: promiseQueue) { url, error in
                    DispatchQueue.main.async {
                        if error == nil { received.append(url) }
                        schedule()
                    }
                }
            }
            return
        }

        // 3. Image data
        for type in [NSPasteboard.PasteboardType.png, jpeg, heic, .tiff] {
            if let data = pb.data(forType: type), let item = imageItem(data, type: type) {
                completion([item])
                return
            }
        }

        // 4. Web links
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
           let u = urls.first, !u.isFileURL {
            let title = pb.string(forType: urlName)
            completion([linkItem(u, title: title)].compactMap { $0 })
            return
        }

        // 5. Colors
        if let c = (pb.readObjects(forClasses: [NSColor.self], options: nil) as? [NSColor])?.first {
            completion([colorItem(c)].compactMap { $0 })
            return
        }

        // 6. Text
        var text = pb.string(forType: .string)
        if text == nil, let rtf = pb.data(forType: .rtf) {
            text = NSAttributedString(rtf: rtf, documentAttributes: nil)?.string
        }
        if let s = text, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            completion([textOrLinkItem(s)].compactMap { $0 })
            return
        }
        completion([])
    }

    // MARK: Item makers

    static func newContentDir() -> URL {
        let d = ItemStore.shared.contentDir.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func fileItems(_ urls: [URL], stack: Bool, owned: Bool = false) -> [ShelfItem] {
        let refs = urls.map(FileRef.init(url:))
        if stack && refs.count > 1 { return [ShelfItem(kind: .stack, files: refs, owned: owned)] }
        return refs.map { ref in
            let isImage = UTType(filenameExtension: ref.url.pathExtension)?.conforms(to: .image) ?? false
            return ShelfItem(kind: owned && isImage ? .image : .file, files: [ref], owned: owned)
        }
    }

    static func textOrLinkItem(_ s: String) -> ShelfItem? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.contains(" "), !t.contains("\n"), let u = URL(string: t),
           let scheme = u.scheme?.lowercased(),
           ["http", "https", "ftp", "ftps", "mailto", "afp", "ssh", "telnet", "smb"].contains(scheme) {
            return linkItem(u, title: nil)
        }
        return textItem(s)
    }

    static func textItem(_ s: String) -> ShelfItem? {
        let firstLine = s.split(whereSeparator: \.isNewline).first.map(String.init) ?? s
        let name = sanitize(firstLine, fallback: "Text Snippet") + ".txt"
        let url = newContentDir().appendingPathComponent(name)
        guard (try? s.write(to: url, atomically: true, encoding: .utf8)) != nil else { return nil }
        return ShelfItem(kind: .text, files: [FileRef(url: url)], text: s, owned: true)
    }

    static func linkItem(_ u: URL, title: String?) -> ShelfItem? {
        let base = title?.isEmpty == false ? title! : (u.host ?? u.absoluteString)
        let name = sanitize(base, fallback: "Link") + ".webloc"
        let url = newContentDir().appendingPathComponent(name)
        guard let data = try? PropertyListSerialization.data(fromPropertyList: ["URL": u.absoluteString],
                                                             format: .xml, options: 0),
              (try? data.write(to: url)) != nil else { return nil }
        return ShelfItem(kind: .link, files: [FileRef(url: url)], text: u.absoluteString, owned: true)
    }

    static func imageItem(_ data: Data, type: NSPasteboard.PasteboardType, name: String? = nil) -> ShelfItem? {
        var bytes = data
        var ext = "png"
        switch type {
        case jpeg: ext = "jpg"
        case heic: ext = "heic"
        case .png: ext = "png"
        default:
            guard let rep = NSBitmapImageRep(data: data), let png = rep.representation(using: .png, properties: [:]) else { return nil }
            bytes = png
        }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let fileName = (name ?? "Image \(f.string(from: Date()))") + "." + ext
        let url = newContentDir().appendingPathComponent(fileName)
        guard (try? bytes.write(to: url)) != nil else { return nil }
        return ShelfItem(kind: .image, files: [FileRef(url: url)], owned: true)
    }

    static func colorItem(_ c: NSColor) -> ShelfItem? {
        let hex = c.hexString
        let url = newContentDir().appendingPathComponent("Color \(hex.replacingOccurrences(of: "#", with: "")).txt")
        let body = "\(hex)\n\(c.rgbString)\n\(c.hslString)\n"
        guard (try? body.write(to: url, atomically: true, encoding: .utf8)) != nil else { return nil }
        return ShelfItem(kind: .color, files: [FileRef(url: url)], text: hex, owned: true)
    }

    static func sanitize(_ s: String, fallback: String) -> String {
        var t = s.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix(".") { t.removeFirst() }
        if t.count > 40 { t = String(t.prefix(40)).trimmingCharacters(in: .whitespaces) + "…" }
        return t.isEmpty ? fallback : t
    }
}

// MARK: - Writing items back out (drag & copy)

enum PasteboardWriters {
    static func writers(for item: ShelfItem) -> [NSPasteboardWriting] {
        switch item.kind {
        case .file, .stack:
            return item.urls.map { $0 as NSURL }
        case .image:
            return item.owned ? [ContentPromise(item: item)] : [item.url as NSURL]
        case .text, .link, .color:
            return [ContentPromise(item: item)]
        }
    }

    static func copy(_ items: [ShelfItem], to pb: NSPasteboard = .general) {
        pb.clearContents()
        if items.count == 1, let item = items.first {
            switch item.kind {
            case .text:
                pb.setString(item.text ?? "", forType: .string)
                return
            case .link:
                if let u = URL(string: item.text ?? "") {
                    pb.writeObjects([u as NSURL])
                    pb.setString(u.absoluteString, forType: .string)
                }
                return
            case .color:
                if let c = NSColor(hex: item.text ?? "") { pb.writeObjects([c]) }
                pb.setString(item.text ?? "", forType: .string)
                return
            case .image:
                if let img = NSImage(contentsOf: item.url) { pb.writeObjects([item.url as NSURL, img]); return }
            default: break
            }
        }
        pb.writeObjects(items.flatMap { $0.urls.map { $0 as NSURL } })
    }
}

/// A file promise that also carries a native representation, so dropping a text snippet into
/// a text field inserts text, while dropping it into Finder creates a file.
final class ContentPromise: NSFilePromiseProvider, NSFilePromiseProviderDelegate {
    let item: ShelfItem

    init(item: ShelfItem) {
        self.item = item
        super.init()
        fileType = UTType(filenameExtension: item.url.pathExtension)?.identifier ?? UTType.data.identifier
        delegate = self
    }

    override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        var t = super.writableTypes(for: pasteboard)
        switch item.kind {
        case .text: t.append(.string)
        case .link: t += [.URL, .string]
        case .color: t += [.color, .string]
        case .image: t += [.png, .tiff]
        default: break
        }
        return t
    }

    override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        switch type {
        case .string: return item.text
        case .URL: return (URL(string: item.text ?? "") as NSURL?)?.pasteboardPropertyList(forType: .URL)
        case .color: return NSColor(hex: item.text ?? "")?.pasteboardPropertyList(forType: .color)
        case .png:
            if item.url.pathExtension.lowercased() == "png" { return try? Data(contentsOf: item.url) }
            return NSImage(contentsOf: item.url)?.pngData
        case .tiff: return NSImage(contentsOf: item.url)?.tiffRepresentation
        default: return super.pasteboardPropertyList(forType: type)
        }
    }

    func filePromiseProvider(_ p: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        item.url.lastPathComponent
    }

    func filePromiseProvider(_ p: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping (Error?) -> Void) {
        do {
            try FileManager.default.copyItem(at: item.url, to: url)
            completionHandler(nil)
        } catch {
            completionHandler(error)
        }
    }
}

// MARK: - Helpers

extension NSImage {
    var pngData: Data? {
        guard let tiff = tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    func tinted(_ color: NSColor) -> NSImage {
        let img = NSImage(size: size, flipped: false) { r in
            self.draw(in: r)
            color.set()
            r.fill(using: .sourceAtop)
            return true
        }
        return img
    }
}

extension NSColor {
    private var rgb: NSColor { usingColorSpace(.sRGB) ?? self }

    var hexString: String {
        let c = rgb
        return String(format: "#%02X%02X%02X", Int(round(c.redComponent * 255)),
                      Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
    }

    var rgbString: String {
        let c = rgb
        return "rgb(\(Int(round(c.redComponent * 255))), \(Int(round(c.greenComponent * 255))), \(Int(round(c.blueComponent * 255))))"
    }

    var hslString: String {
        let c = rgb
        let r = c.redComponent, g = c.greenComponent, b = c.blueComponent
        let mx = max(r, g, b), mn = min(r, g, b)
        let l = (mx + mn) / 2
        var h: CGFloat = 0, s: CGFloat = 0
        if mx != mn {
            let d = mx - mn
            s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
            switch mx {
            case r: h = (g - b) / d + (g < b ? 6 : 0)
            case g: h = (b - r) / d + 2
            default: h = (r - g) / d + 4
            }
            h /= 6
        }
        return "hsl(\(Int(round(h * 360))), \(Int(round(s * 100)))%, \(Int(round(l * 100)))%)"
    }

    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = Int(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}
