// Attachments are ordinary files next to the messages. One arrives in pieces and counts only when its SHA-256 matches.
import Foundation

extension MessageStore {
    func part(_ id: String) throws -> URL {
        guard UUID(uuidString: id) != nil else { throw HubError("The attachment id is not valid.") }
        return folder.appending(path: "incoming/\(id).part")
    }
    /// Adds one piece at `offset`. Offset 0 starts over. The last piece names the whole file's SHA-256.
    @discardableResult public func receive(_ id: String, name: String, offset: Int, data: Data, sha256: String?) throws -> Attachment? {
        try locked {
            let f = try part(id), fm = FileManager.default
            if let done = try attachment(id) { guard sha256 == nil || done.sha256 == sha256 else { throw HubError("A different file already uses this attachment id.") }; return done }
            guard offset + data.count <= Self.fileLimit else { throw HubError("\(name) is larger than 100 MB.") }
            try sql.mayWrite()
            if offset == 0 { guard fm.createFile(atPath: f.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw HubError("\(HubNames.machine) could not write the attachment.") } }
            let h = try FileHandle(forWritingTo: f); defer { try? h.close() }
            guard try h.seekToEnd() == UInt64(offset) else { throw HubError("Part of \(name) went missing on the way. Send it again.") }
            try h.write(contentsOf: data)
            guard let sha256 else { return nil }
            try h.synchronize()
            guard try Checksum.of(file: f) == sha256 else { try? fm.removeItem(at: f); throw HubError("\(name) did not arrive intact: its SHA-256 does not match. Send it again.") }
            let a = Attachment(id: id, name: FileName.safe(name), size: offset + data.count, sha256: sha256), to = path(a)
            try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if fm.fileExists(atPath: to.path) { try fm.removeItem(at: to) }
            try fm.moveItem(at: f, to: to)
            try sql.together { try sql.run("INSERT INTO attachments(id,name,size,sha256,added) VALUES(?,?,?,?,?)", [.text(id), .text(a.name), .int(a.size), .text(sha256), .real(now())]) }
            return a
        }
    }
    /// Stores a file that is already on this Mac.
    public func receive(file: URL) throws -> Attachment {
        let h: FileHandle
        do { h = try FileHandle(forReadingFrom: file) } catch { throw HubError("\(file.path) can't be read.") }
        defer { try? h.close() }
        let sum = try Checksum.of(file: file), id = UUID().uuidString, size = Int(try h.seekToEnd()); try h.seek(toOffset: 0)
        var at = 0
        while true {
            let d = try h.read(upToCount: 1 << 20) ?? Data(), last = at + d.count >= size || d.isEmpty
            if let a = try receive(id, name: file.lastPathComponent, offset: at, data: d, sha256: last ? sum : nil) { return a }
            at += d.count
        }
    }
    public func attachment(_ id: String) throws -> Attachment? {
        try locked { try sql.query("SELECT id,name,size,sha256 FROM attachments WHERE id=?", [.text(id)]) { Attachment(id: $0.text(0), name: $0.text(1), size: $0.int(2), sha256: $0.text(3)) }.first }
    }
    public func path(_ a: Attachment) -> URL { folder.appending(path: "attachments/\(a.id)/\(a.name)") }
    public func piece(_ id: String, offset: Int, length: Int) throws -> Data {
        guard let a = try attachment(id) else { throw HubError("That attachment is not in the store.") }
        guard let h = try? FileHandle(forReadingFrom: path(a)) else { throw HubError("\(a.name) is missing from \(HubNames.machine)'s store.") }
        defer { try? h.close() }
        try h.seek(toOffset: UInt64(max(0, offset)))
        return try h.read(upToCount: min(max(1, length), 1 << 20)) ?? Data()
    }
    /// Removes files that never became part of a message, once they are a day old.
    func clean() throws {
        try locked {
            let old = now() - 86400, fm = FileManager.default
            for a in try sql.query("SELECT id FROM attachments WHERE message IS NULL AND added<?", [.real(old)], { $0.text(0) }) {
                try sql.run("DELETE FROM attachments WHERE id=? AND message IS NULL", [.text(a)])
                if sql.changes == 1 { try? fm.removeItem(at: folder.appending(path: "attachments/\(a)")) }
            }
            for f in (try? fm.contentsOfDirectory(at: folder.appending(path: "incoming"), includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
                if let d = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, d.timeIntervalSince1970 < old { try? fm.removeItem(at: f) }
            }
        }
    }
}
