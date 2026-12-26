// The list of every exported file with its SHA-256, and checking a folder against it.
import Foundation

public struct LibraryFile: Codable, Equatable, Sendable {
    public var path: String, size: Int, sha256: String
    public init(path: String, size: Int, sha256: String) { self.path = path; self.size = size; self.sha256 = sha256 }
}
/// manifest.json: what the export is, for people and programs that read it later.
public struct LibraryManifest: Codable, Equatable, Sendable {
    public struct Thread: Codable, Equatable, Sendable { public var id: String, title: String, messages: Int }
    public static let name = "manifest.json", app = "hubvessa"
    public var app: String = "hubvessa", format: Int = 1
    public var version: String, exported: String, parts: [String], threads: [Thread], files: [LibraryFile], leftOut: [String]
}
public struct LibraryCheck: Codable, Equatable, Sendable {
    /// Files that belong together, for a short list on screen.
    public struct Group: Codable, Equatable, Sendable, Identifiable { public var name: String, files: Int, bytes: Int, ok: Bool; public var id: String { name } }
    public var files = 0, bytes = 0, changed: [String] = [], missing: [String] = [], extra: [String] = [], groups: [Group] = []
    public var ok: Bool { changed.isEmpty && missing.isEmpty && extra.isEmpty }
    public var line: String {
        guard !ok else { return "All \(files) files match \(LibrarySums.name)" }
        let parts = [(changed, "changed"), (missing, "missing"), (extra, "not in the list")].filter { !$0.0.isEmpty }.map { "\($0.0.count) \($0.1)" }
        return "This export does not match \(LibrarySums.name): " + parts.joined(separator: ", ")
    }
    /// Every difference by name.
    public var details: [String] { changed.map { "changed  \($0)" } + missing.map { "missing  \($0)" } + extra.map { "extra    \($0)" } }
}
public enum LibrarySums {
    public static let name = "SHA256SUMS.txt"
    /// The form that "shasum -a 256 -c" reads.
    public static func text(_ f: [LibraryFile]) -> String { f.map { "\($0.sha256)  \($0.path)\n" }.joined() }
    public static func read(_ t: String) throws -> [(path: String, sha256: String)] {
        try t.split(separator: "\n").map { l in
            let sum = String(l.prefix(64)), path = String(l.dropFirst(66)), parts = path.split(separator: "/", omittingEmptySubsequences: false)
            guard sum.count == 64, sum.allSatisfy({ $0.isASCII && $0.isHexDigit }), l.dropFirst(64).hasPrefix("  "), !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { throw HubError("\(name) has a line that is not a file and its SHA-256.") }
            return (path, sum.lowercased())
        }
    }
    /// Hashes every file in the folder again and compares it with the list. Nothing is changed.
    public static func check(_ folder: URL) throws -> LibraryCheck {
        guard let t = try? String(contentsOf: folder.appending(path: name), encoding: .utf8) else { throw HubError("There is no export to check at \(folder.path). \(name) is not there.") }
        let list = try read(t); guard !list.isEmpty else { throw HubError("\(name) is empty, so there is nothing to check.") }
        var out = LibraryCheck(), here: [String: Int] = [:], bad = Set<String>()
        guard let walk = FileManager.default.enumerator(atPath: folder.path) else { throw HubError("\(folder.path) can't be read.") }
        while let p = walk.nextObject() as? String {
            let a = walk.fileAttributes
            // The Finder leaves .DS_Store behind when a folder is looked at.
            if a?[.type] as? FileAttributeType == .typeDirectory || (p as NSString).lastPathComponent == ".DS_Store" || p == name { continue }
            here[p] = a?[.type] as? FileAttributeType == .typeRegular ? a?[.size] as? Int ?? 0 : -1
        }
        for f in list {
            try Task.checkCancellation()
            guard let size = here.removeValue(forKey: f.path) else { out.missing.append(f.path); bad.insert(f.path); continue }
            out.files += 1; out.bytes += max(0, size)
            // A link in place of a file is a change, whatever it leads to.
            if size < 0 || (try? Checksum.of(file: folder.appending(path: f.path))) != f.sha256 { out.changed.append(f.path); bad.insert(f.path) }
        }
        out.extra = here.keys.sorted()
        for f in list {
            let n = f.path.contains("/") && !f.path.hasPrefix("messages/") ? String(f.path.prefix { $0 != "/" }) + "/" : f.path, size = (try? FileManager.default.attributesOfItem(atPath: folder.appending(path: f.path).path)[.size] as? Int) ?? 0
            if let i = out.groups.firstIndex(where: { $0.name == n }) { out.groups[i].files += 1; out.groups[i].bytes += size; if bad.contains(f.path) { out.groups[i].ok = false } }
            else { out.groups.append(.init(name: n, files: 1, bytes: size, ok: !bad.contains(f.path))) }
        }
        return out
    }
}
