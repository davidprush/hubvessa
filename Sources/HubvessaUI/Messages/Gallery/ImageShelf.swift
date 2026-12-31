// Pictures sent in messages. Each one is fetched once, checked, kept on this Mac, and drawn from a small copy.
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import HubvessaCore

/// A decoded picture. Nothing changes it after it is made.
final class Picture: @unchecked Sendable {
    let image: CGImage
    init(_ i: CGImage) { image = i }
    var cost: Int { image.bytesPerRow * image.height }
    var size: CGSize { CGSize(width: image.width, height: image.height) }
}
/// Reads pictures one at a time and off the main thread, so opening a long thread never holds many large ones at once.
actor PictureReader {
    private var read = 0
    /// Reads a picture no larger than this on its long side, turned the right way up. The file is never held in memory in full size for a small copy.
    static func read(_ f: URL, longest: Int) throws -> Picture {
        try autoreleasepool {
            guard let s = CGImageSourceCreateWithURL(f as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: longest] as CFDictionary)
            else { throw HubError("This picture can't be shown.") }
            return Picture(i)
        }
    }
    /// The small copy is kept beside the original, so the original is read for it only once.
    func small(_ f: URL, keep: URL) throws -> Picture {
        if FileManager.default.fileExists(atPath: keep.path), let p = try? Self.read(keep, longest: ImageShelf.pixels) { return p }
        let p = try Self.read(f, longest: ImageShelf.pixels); read += 1
        // Reading large pictures leaves freed memory behind. It is handed back to macOS now and then.
        if read % 8 == 0 { malloc_zone_pressure_relief(nil, 0) }
        if let d = CGImageDestinationCreateWithURL(keep as CFURL, UTType.png.identifier as CFString, 1, nil) { CGImageDestinationAddImage(d, p.image, nil); if !CGImageDestinationFinalize(d) { try? FileManager.default.removeItem(at: keep) } }
        return p
    }
    func full(_ f: URL) throws -> Picture { try Self.read(f, longest: ImageShelf.fullPixels) }
    /// Drops the pictures used longest ago once the folder holds more than its limit.
    func trim(_ folder: URL, limit: Int) {
        let fm = FileManager.default
        var all = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []).map { d -> (URL, Date, Int) in
            let files = (fm.enumerator(at: d, includingPropertiesForKeys: [.fileSizeKey])?.compactMap { ($0 as? URL).flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } } ?? []).reduce(0, +)
            return (d, (try? d.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast, files)
        }.sorted { $0.1 > $1.1 }
        var total = all.reduce(0) { $0 + $1.2 }
        while total > limit, all.count > 1, let old = all.popLast() { try? fm.removeItem(at: old.0); total -= old.2 }
    }
}
/// Small pictures in memory. The app uses NSCache, which can drop them when memory is low.
/// Tests can use a deterministic bounded cache that drops only the least recently used pictures.
@MainActor final class PictureCache {
    private let system: NSCache<NSString, Picture>?
    private var entries: [(key: String, picture: Picture, cost: Int)] = []
    private var limit = 0
    init(deterministic: Bool = false) { system = deterministic ? nil : NSCache<NSString, Picture>() }
    var totalCostLimit: Int {
        get { system?.totalCostLimit ?? limit }
        set { limit = newValue; system?.totalCostLimit = newValue; trim() }
    }
    var countLimit: Int { system?.countLimit ?? 0 }
    func object(forKey key: NSString) -> Picture? {
        if let system { return system.object(forKey: key) }
        guard let i = entries.firstIndex(where: { $0.key == key as String }) else { return nil }
        let e = entries.remove(at: i); entries.append(e); return e.picture
    }
    func setObject(_ obj: Picture, forKey key: NSString, cost: Int) {
        if let system { system.setObject(obj, forKey: key, cost: cost); return }
        entries.removeAll { $0.key == key as String }
        entries.append((key as String, obj, cost)); trim()
    }
    func removeAllObjects() { system?.removeAllObjects(); entries.removeAll() }
    private func trim() {
        guard system == nil else { return }
        while limit > 0, !entries.isEmpty, entries.reduce(0, { $0 + $1.cost }) > limit { entries.removeFirst() }
    }
}

@MainActor final class ImageShelf {
    /// Small copies in memory: 32 MB at most. On disk: 512 MB at most.
    nonisolated static let memory = 32 * 1024 * 1024, disk = 512 << 20
    nonisolated static let pixels = 480, fullPixels = 6000
    let cache: PictureCache, folder: URL
    private let hub: () -> any Hub, reader = PictureReader()
    private var coming: [String: Task<URL, any Error>] = [:]
    init(_ folder: URL, cache: PictureCache? = nil, hub: @escaping () -> any Hub) { self.folder = folder; self.hub = hub; self.cache = cache ?? PictureCache(); self.cache.totalCostLimit = Self.memory }

    /// Named after the attachment and its SHA-256, so a changed file can never be mistaken for the one that is kept.
    static func key(_ a: Attachment) -> String { let ok = { (s: String) in s.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") } }; return "\(ok(a.id).prefix(64))-\(ok(a.sha256).prefix(64))" }
    func held(_ a: Attachment) -> Picture? { cache.object(forKey: Self.key(a) as NSString) }
    func small(_ a: Attachment) async throws -> Picture {
        if let p = held(a) { return p }
        let f = try await file(a), p = try await reader.small(f, keep: folder.appending(path: "\(Self.key(a))/small.png"))
        cache.setObject(p, forKey: Self.key(a) as NSString, cost: p.cost)
        return p
    }
    func full(_ a: Attachment) async throws -> Picture { try await reader.full(file(a)) }
    /// The checked original. Two views that want it at the same time share one download.
    func file(_ a: Attachment) async throws -> URL {
        let k = Self.key(a), box = folder.appending(path: k), to = Transfer.target(a, in: box.appending(path: "original"))
        if let t = coming[k] { return try await t.value }
        if let n = (try? FileManager.default.attributesOfItem(atPath: to.path))?[.size] as? Int, n == a.size { try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: box.path); return to }
        let h = hub(), t = Task { () throws -> URL in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            return try await Transfer.fetch(a, into: box.appending(path: "original"), replace: true, over: h)
        }
        coming[k] = t; defer { coming[k] = nil }
        let u = try await t.value
        await reader.trim(folder, limit: Self.disk)
        return u
    }
}
