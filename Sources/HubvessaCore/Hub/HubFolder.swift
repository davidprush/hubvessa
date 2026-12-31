// The hub's files on HubMachine, opened for reading only. Nothing in this folder of the source writes, moves or deletes.
import Foundation

public struct HubFile: Codable, Equatable, Identifiable, Sendable {
    public var path, name: String, size: Int, changed: Double, sha256: String? = nil
    public var id: String { path }
    public var kind: String {
        let e = (name as NSString).pathExtension.lowercased()
        let media = MediaKind(name: name)
        if [.image, .video, .audio].contains(media) { return media.title }
        return ["md": "Markdown", "txt": "Text", "log": "Log", "csv": "CSV", "json": "JSON", "jsonl": "JSON lines", "pdf": "PDF", "png": "Image", "jpg": "Image", "dmg": "Disk image", "zip": "Archive", "swift": "Swift", "sh": "Script", "zsh": "Script"][e] ?? (e.isEmpty ? "File" : String(e.uppercased().prefix(8)))
    }
}
public struct HubPlace: Codable, Equatable, Identifiable, Sendable { public var path, name: String, count: Int; public var id: String { path } }
public struct Listing: Codable, Equatable, Sendable { public var path: String, folders: [HubPlace] = [], files: [HubFile] = [], cut = false }
public struct FileLook: Codable, Equatable, Sendable { public var file: HubFile, text: String?, cut = false }
public struct FileHit: Codable, Equatable, Identifiable, Sendable { public var file: HubFile, line: String; public var id: String { file.path } }
public struct FileHits: Codable, Equatable, Sendable { public var hits: [FileHit] = [], complete = true }

/// Where else on HubMachine the hub may look. Kept on HubMachine in sources.json, so no machine's paths are in the app.
public struct Sources: Codable, Equatable, Sendable {
    public struct Folder: Codable, Equatable, Sendable { public var name, path: String }
    public var folders: [Folder] = [], jobs: String?, soaks: [String] = [], desks: [String] = []
    public var machines: [MachineConfig] = [], primaryBuilder = "", fallbackBuilder = ""
    public init() {}
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        folders = (try? c.decodeIfPresent([Folder].self, forKey: .folders)) ?? []; jobs = (try? c.decodeIfPresent(String.self, forKey: .jobs)) ?? nil
        soaks = (try? c.decodeIfPresent([String].self, forKey: .soaks)) ?? []; desks = (try? c.decodeIfPresent([String].self, forKey: .desks)) ?? []
        machines = (try? c.decodeIfPresent([MachineConfig].self, forKey: .machines)) ?? []
        primaryBuilder = (try? c.decodeIfPresent(String.self, forKey: .primaryBuilder)) ?? ""
        fallbackBuilder = (try? c.decodeIfPresent(String.self, forKey: .fallbackBuilder)) ?? ""
    }
    static func url(_ p: String) -> URL { URL(fileURLWithPath: (p as NSString).expandingTildeInPath) }
}

public struct HubFolder: Sendable {
    public let base: URL
    /// The folder that holds hub/ and sources.json, next to the message store.
    public init(_ base: URL) { self.base = base }
    public var root: URL { base.appending(path: "hub") }
    public var sources: Sources { (try? Data(contentsOf: base.appending(path: "sources.json"))).flatMap { try? JSONDecoder().decode(Sources.self, from: $0) } ?? Sources() }


    /// The archive source, when sources.json names one. Top-level project folders there are shown beside the named sources.
    static func archiveRoot(_ s: Sources) -> URL? {
        guard let a = s.folders.first(where: { $0.name == "archive" }) else { return nil }
        let u = Sources.url(a.path)
        return facts(u)?.folder == true ? u : nil
    }
    /// Top-level folders inside the archive source that are not already a hub folder or a named source.
    func discovered(_ s: Sources, already: [String]) -> [String] {
        guard let archive = Self.archiveRoot(s) else { return [] }
        let known = Set(already)
        return names(archive).filter { n in
            guard !known.contains(n), !Self.isPrivate(n) else { return false }
            return Self.facts(archive.appending(path: n))?.folder == true
        }
    }

    /// Hidden files and anything that looks like a key or a password file are never listed, searched, shown or sent.
    static func isPrivate(_ n: String) -> Bool {
        let l = n.lowercased()
        return l.hasPrefix(".") || l.hasPrefix("id_") || l.hasSuffix("_ed25519") || l.hasSuffix("_rsa") || l.contains("credential") || l.contains("secret") || ["authorized_keys", "known_hosts"].contains(l) || ["pem", "key", "p12", "pfx", "keychain", "keychain-db", "env", "sqlite", "sqlite-wal", "sqlite-shm"].contains((l as NSString).pathExtension)
    }
    /// Turns a path such as "roadmap/notes.md" into a file, and refuses everything outside the hub's folders.
    func place(_ path: String, _ known: Sources? = nil) throws -> URL {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init), no = HubError("That is not in the hub's folders.")
        guard !path.contains("\0"), !parts.contains(where: { $0 == ".." || Self.isPrivate($0) }) else { throw no }
        var top = root, rest = parts[...]
        let knownSources = known ?? sources
        if let f = parts.first, let s = knownSources.folders.first(where: { $0.name == f }) { top = Sources.url(s.path); rest = rest.dropFirst() }
        else if let f = parts.first, !FileManager.default.fileExists(atPath: root.appending(path: f).path), let archive = Self.archiveRoot(knownSources) {
            let found = archive.appending(path: f)
            if Self.facts(found)?.folder == true, !Self.isPrivate(f) { top = found; rest = rest.dropFirst() }
        }
        let u = rest.reduce(top) { $0.appending(path: $1) }
        func real(_ u: URL) -> String? { realpath(u.path, nil).map { p in defer { free(p) }; return String(cString: p) } }
        guard let r = real(u) else { throw HubError("\(parts.last ?? "The hub folder") is not on \(HubNames.machine).") }
        guard let t = real(top), r == t || r.hasPrefix(t == "/" ? t : t + "/") else { throw no }
        // A link inside the folder may not lead to a private file either.
        guard !r.dropFirst(t.count).split(separator: "/").contains(where: { Self.isPrivate(String($0)) }) else { throw no }
        return URL(fileURLWithPath: r)
    }
    private static func facts(_ u: URL) -> (folder: Bool, file: Bool, size: Int, changed: Double)? {
        var s = stat(); guard stat(u.path, &s) == 0 else { return nil }
        return (s.st_mode & S_IFMT == S_IFDIR, s.st_mode & S_IFMT == S_IFREG, Int(s.st_size), Double(s.st_mtimespec.tv_sec) + Double(s.st_mtimespec.tv_nsec) / 1e9)
    }
    private func names(_ u: URL, sorted: Bool = true) -> [String] { let n = ((try? FileManager.default.contentsOfDirectory(atPath: u.path)) ?? []).filter { !Self.isPrivate($0) }; return sorted ? n.sorted { $0.localizedStandardCompare($1) == .orderedAscending } : n.sorted() }

    public func list(_ path: String) throws -> Listing {
        let path = path.split(separator: "/").joined(separator: "/")
        var l = Listing(path: path), all = path.isEmpty ? (try? place(path)).map { names($0) } ?? [] : names(try place(path)), room = 32 << 20; let s = sources
        if path.isEmpty {
            all += s.folders.map(\.name).filter { !Self.isPrivate($0) && !all.contains($0) }
            all += discovered(s, already: all)
        }
        l.cut = all.count > 2000
        for n in all.prefix(2000) {
            let p = path.isEmpty ? n : "\(path)/\(n)"
            guard let u = try? place(p, s), let f = Self.facts(u) else { continue }
            if f.folder { l.folders.append(HubPlace(path: p, name: n, count: names(u, sorted: false).count)) }
            else if f.file {
                // Small files are hashed for the list; a large one when it is chosen.
                let sum = f.size <= room && f.size <= 4 << 20 ? Sums.of(u, f.size, f.changed) : nil; if sum != nil { room -= f.size }
                l.files.append(HubFile(path: p, name: n, size: f.size, changed: f.changed, sha256: sum))
            }
        }
        return l
    }
    public func look(_ path: String) throws -> FileLook {
        let u = try place(path)
        guard let f = Self.facts(u), f.file else { throw HubError("\(u.lastPathComponent) is not a file.") }
        guard let sum = Sums.of(u, f.size, f.changed) else { throw HubError("\(u.lastPathComponent) can't be read on \(HubNames.machine).") }
        let head = try piece(path, offset: 0, length: 48 << 10), plain = !head.contains(0) && u.pathExtension.lowercased() != "pdf"
        return FileLook(file: HubFile(path: path, name: u.lastPathComponent, size: f.size, changed: f.changed, sha256: sum), text: plain ? String(decoding: head, as: UTF8.self) : nil, cut: f.size > head.count)
    }
    public func piece(_ path: String, offset: Int, length: Int) throws -> Data {
        let u = try place(path), fd = open(u.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw HubError("\(u.lastPathComponent) can't be read on \(HubNames.machine).") }
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        guard Self.facts(u)?.file == true else { throw HubError("\(u.lastPathComponent) is not a file.") }
        try h.seek(toOffset: UInt64(max(0, offset)))
        return try h.read(upToCount: min(max(1, length), 1 << 20)) ?? Data()
    }
    /// A small text file, for the tabs that show what is written in it.
    func text(_ path: String) -> String? {
        guard let u = try? place(path), let f = Self.facts(u), f.file, f.size <= 32 << 20 else { return nil }
        return (try? Data(contentsOf: u)).map { String(decoding: $0, as: UTF8.self) }
    }
    /// True when the file can be read but holds bytes that are not UTF-8, which the text then shows as replacement characters.
    func badText(_ path: String) -> Bool {
        guard let u = try? place(path), let f = Self.facts(u), f.file, f.size <= 32 << 20, let d = try? Data(contentsOf: u) else { return false }
        return String(data: d, encoding: .utf8) == nil
    }
    /// Names in a hub folder that the list leaves out, such as a link that leads outside the hub.
    func leftOut(_ path: String) -> [String] {
        guard let dir = try? place(path) else { return [] }
        let shown = Set(((try? list(path))?.files ?? []).map(\.name) + ((try? list(path))?.folders ?? []).map(\.name))
        return names(dir).filter { !shown.contains($0) }
    }
    func changed(_ path: String) -> Double { (try? place(path)).flatMap(Self.facts)?.changed ?? 0 }

    /// Plain full-text search: every word must be in the name or the text. It stops after a few seconds and says so.
    public func find(_ query: String, in start: String = "", seconds: Double = 4) -> FileHits {
        let words = Words(query); var out = FileHits(); guard !words.isEmpty else { return out }
        // The hub first, then each other folder, top level first. Links are not followed.
        let end = Date().addingTimeInterval(seconds), s = sources; var looked = 0
        let from = start.split(separator: "/").joined(separator: "/")
        for (path, top) in [(from, try? place(from, s))] + (from.isEmpty ? s.folders.map { ($0.name, try? place($0.name, s)) } : []) {
            guard let top else { continue }
            var todo = [(path, top)], next = 0
            while next < todo.count {
                let (path, u) = todo[next]; next += 1
                for n in names(u, sorted: false) {
                    guard Date() < end, looked < 60_000, out.hits.count < 300 else { out.complete = false; return out }
                    let p = path.isEmpty ? n : "\(path)/\(n)", v = u.appending(path: n)
                    var l = stat(); guard lstat(v.path, &l) == 0, l.st_mode & S_IFMT != S_IFLNK, let f = Self.facts(v) else { continue }
                    if f.folder { if n != "node_modules" && n != "DerivedData" { todo.append((p, v)) }; continue }
                    guard f.file else { continue }
                    looked += 1
                    let file = HubFile(path: p, name: n, size: f.size, changed: f.changed)
                    if words.areIn(n) { out.hits.append(FileHit(file: file, line: "name matches")); continue }
                    guard f.size <= 2 << 20, Self.readable.contains(v.pathExtension.lowercased()), let d = try? Data(contentsOf: v), !d.prefix(4096).contains(0), words.mayBeIn(d) else { continue }
                    let t = String(decoding: d, as: UTF8.self)
                    if words.areIn(t) { out.hits.append(FileHit(file: file, line: words.line(in: t))) }
                }
            }
        }
        return out
    }
    static let readable: Set<String> = ["md", "txt", "log", "csv", "json", "jsonl", "swift", "sh", "zsh", "py", "yml", "yaml", "toml", "html", "css", "js", "ts", "tsx", "plist", "xml", ""]
}
/// The words of a search, compared without case or accents.
public struct Words: Sendable {
    private let all: [String]
    public init(_ q: String) { all = q.split(whereSeparator: \.isWhitespace).map(String.init) }
    public var isEmpty: Bool { all.isEmpty }
    public func areIn(_ t: String) -> Bool { all.allSatisfy { t.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil } }
    /// A quick look at plain ASCII text, which most files are. Anything else is left to the full comparison.
    func mayBeIn(_ d: Data) -> Bool {
        guard all.allSatisfy({ $0.allSatisfy(\.isASCII) }) else { return true }
        var b = [UInt8](d); for i in b.indices { if b[i] >= 128 { return true }; if b[i] >= 65, b[i] <= 90 { b[i] += 32 } }
        return all.allSatisfy { w in let n = Array(w.lowercased().utf8); return memmem(b, b.count, n, n.count) != nil }
    }
    func line(in t: String) -> String {
        guard let w = all.first, let r = t.range(of: w, options: [.caseInsensitive, .diacriticInsensitive]) else { return "" }
        return String(t[t.lineRange(for: r)].trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
    }
}
/// SHA-256 of files already seen, so an unchanged file is hashed once.
enum Sums {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [String: String] = [:]
    static func of(_ u: URL, _ size: Int, _ changed: Double) -> String? {
        let k = "\(u.path)|\(size)|\(changed)"
        if let s = lock.withLock({ known[k] }) { return s }
        guard let s = try? Checksum.of(file: u) else { return nil }
        lock.withLock { if known.count > 20_000 { known = [:] }; known[k] = s }
        return s
    }
}
