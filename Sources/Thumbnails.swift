import AppKit
import QuickLookThumbnailing

final class Thumbnails {
    static let shared = Thumbnails()
    private let cache = NSCache<NSString, NSImage>()

    init() { cache.countLimit = 400 }

    private func key(_ url: URL, _ size: CGFloat) -> NSString {
        let mod = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        return "\(url.path)|\(Int(size))|\(mod)|\(Prefs.quickLookIcons)" as NSString
    }

    /// Calls back immediately with the best image available now (cached thumbnail or Finder icon),
    /// then again on the main queue if a Quick Look thumbnail arrives.
    func image(for url: URL, size: CGFloat, completion: @escaping (NSImage) -> Void) {
        let k = key(url, size)
        if let img = cache.object(forKey: k) { completion(img); return }
        completion(NSWorkspace.shared.icon(forFile: url.path))
        guard Prefs.quickLookIcons, FileManager.default.fileExists(atPath: url.path) else { return }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size),
                                               scale: scale, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { [weak self] rep, _ in
            guard let rep else { return }
            let img = rep.nsImage
            DispatchQueue.main.async {
                self?.cache.setObject(img, forKey: k)
                completion(img)
            }
        }
    }

    func purge() { cache.removeAllObjects() }
}
