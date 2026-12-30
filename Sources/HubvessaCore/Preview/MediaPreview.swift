// What Records → Files can show, and the checked copies kept on this Mac.
import Foundation

public enum MediaKind: String, Equatable, Sendable {
    case image, video, audio, pdf, svg, unsupportedMedia, other

    public static let images: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "gif", "webp", "tif", "tiff", "bmp"]
    public static let videos: Set<String> = ["mp4", "mov", "m4v"]
    public static let audios: Set<String> = ["mp3", "m4a", "aac", "wav", "wave", "aiff", "aif", "aifc", "flac", "caf"]
    public static let unsupported: Set<String> = ["webm", "mkv", "avi", "ogg", "oga", "ogv", "opus", "wma", "wmv"]

    public init(name: String) {
        let e = (name as NSString).pathExtension.lowercased()
        if Self.images.contains(e) { self = .image }
        else if Self.videos.contains(e) { self = .video }
        else if Self.audios.contains(e) { self = .audio }
        else if e == "pdf" { self = .pdf }
        else if e == "svg" { self = .svg }
        else if Self.unsupported.contains(e) { self = .unsupportedMedia }
        else { self = .other }
    }

    public var loads: Bool { [.image, .video, .audio, .pdf].contains(self) }
    public var limit: Int {
        switch self {
        case .image, .pdf: 50 * 1024 * 1024
        case .audio: 100 * 1024 * 1024
        case .video: 200 * 1024 * 1024
        default: 0
        }
    }
    public var title: String {
        switch self {
        case .image: "Image"
        case .video: "Video"
        case .audio: "Audio"
        case .pdf: "PDF"
        case .svg: "SVG source"
        case .unsupportedMedia, .other: "File"
        }
    }
    public func asksFirst(_ size: Int) -> Bool { loads && size > limit }
}

public actor PreviewCache {
    public static let cap = 1024 * 1024 * 1024
    public let folder: URL
    public let limit: Int
    private var coming: [String: Task<URL, any Error>] = [:]
    private var reserved: [String: Int] = [:]
    private var cleaned = false

    public init(_ folder: URL, limit: Int = PreviewCache.cap) { self.folder = folder; self.limit = limit }

    public static func key(_ f: HubFile) -> String {
        Checksum.of(Data((f.path + "\0" + (f.sha256 ?? "")).utf8))
    }
    public static func location(_ f: HubFile, in folder: URL) -> URL {
        let e = (f.name as NSString).pathExtension.lowercased()
        let safe = String(e.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(8))
        return folder.appending(path: key(f)).appending(path: "preview." + (safe.isEmpty ? "bin" : safe))
    }

    public func cached(_ f: HubFile) -> URL? {
        guard let sum = f.sha256, !sum.isEmpty else { return nil }
        let fm = FileManager.default, u = Self.location(f, in: folder), box = u.deletingLastPathComponent()
        guard fm.fileExists(atPath: u.path) else { return nil }
        guard let size = (try? fm.attributesOfItem(atPath: u.path))?[.size] as? Int, size == f.size,
              (try? Checksum.of(file: u)) == sum else {
            try? fm.removeItem(at: box)
            return nil
        }
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: box.path)
        return u
    }

    public func fetch(_ f: HubFile, over hub: any Hub, progress: @escaping @Sendable (Int) -> Void = { _ in }) async throws -> URL {
        guard let sum = f.sha256, !sum.isEmpty else { throw HubError("\(f.name) has no SHA-256, so it was not shown.") }
        guard f.size >= 0, f.size <= limit else { throw HubError("\(f.name) is larger than the preview cache can hold. Download it to open it.") }
        if !cleaned {
            cleaned = true
            let fm = FileManager.default
            for d in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
                if fm.fileExists(atPath: d.appending(path: ".transfer").path) { try? fm.removeItem(at: d) }
            }
        }
        let k = Self.key(f)
        if let t = coming[k] { return try await t.value }
        if let u = cached(f) { return u }
        let target = Self.location(f, in: folder), box = target.deletingLastPathComponent()
        let t = Task<URL, any Error> {
            let fm = FileManager.default
            try fm.createDirectory(at: box, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let tmp = box.appending(path: ".transfer")
            guard fm.createFile(atPath: tmp.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw HubError("The preview cache can't be written to.") }
            do {
                let h = try FileHandle(forWritingTo: tmp)
                defer { try? h.close() }
                var at = 0
                while at < f.size {
                    try Task.checkCancellation()
                    var q = Request(.piece); q.path = f.path; q.offset = at; q.limit = min(512 * 1024, f.size - at)
                    guard let d = try await hub.call(q).data, !d.isEmpty else { break }
                    guard at + d.count <= f.size else { throw HubError("\(f.name) changed while it was being copied. Choose it again.") }
                    try h.write(contentsOf: d); at += d.count
                    progress(at)
                }
                try h.close()
                let size = (try fm.attributesOfItem(atPath: tmp.path))[.size] as? Int
                guard size == f.size, try Checksum.of(file: tmp) == sum else { throw HubError("\(f.name) did not match its SHA-256, so it was not shown.") }
                if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
                try fm.moveItem(at: tmp, to: target)
                return target
            } catch {
                try? fm.removeItem(at: box)
                throw error
            }
        }
        // Make room before fetching, so temporary files do not push the cache far past its cap.
        trim(extra: f.size, keeping: "")
        coming[k] = t; reserved[k] = f.size
        defer { coming[k] = nil; reserved[k] = nil }
        let u = try await t.value
        trim(extra: 0, keeping: k)
        return u
    }

    private func entries() -> [(url: URL, date: Date, size: Int)] {
        let fm = FileManager.default
        let all = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return all.map { d in
            let files = (try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            let n = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
            return (d, (try? d.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast, n)
        }.sorted { $0.date < $1.date }
    }

    public func total() -> Int { entries().reduce(0) { $0 + $1.size } }

    private func trim(extra: Int, keeping: String) {
        let all = entries()
        // Space promised to transfers still running counts as used.
        var total = all.reduce(0) { $0 + max($1.size, reserved[$1.url.lastPathComponent] ?? 0) }
        for e in all where total + extra > limit {
            let name = e.url.lastPathComponent
            if name == keeping || coming[name] != nil { continue }
            try? FileManager.default.removeItem(at: e.url)
            total -= e.size
        }
    }
}
