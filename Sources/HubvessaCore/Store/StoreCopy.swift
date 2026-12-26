// A whole copy of the message store for the library. SQLite makes it in one step while the store stays in use.
import Foundation

extension MessageStore {
    /// The copy waits in incoming/ until it has been read to its end. One that never is goes after a day, like any unfinished file there.
    func makeCopy() throws -> Attachment {
        try locked {
            let id = UUID().uuidString, f = try part(id), fm = FileManager.default
            do { try sql.run("VACUUM INTO ?", [.text(f.path)]); try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: f.path) } catch { try? fm.removeItem(at: f); throw error }
            return Attachment(id: id, name: "messages.sqlite", size: try fm.attributesOfItem(atPath: f.path)[.size] as? Int ?? 0, sha256: try Checksum.of(file: f))
        }
    }
    func copyPiece(_ id: String, offset: Int, length: Int) throws -> Data {
        let f = try part(id); guard let h = try? FileHandle(forReadingFrom: f) else { throw HubError("The copy is not there any more. Export again.") }
        defer { try? h.close() }
        let whole = try h.seekToEnd(); try h.seek(toOffset: UInt64(max(0, offset)))
        let d = try h.read(upToCount: min(max(1, length), 1 << 20)) ?? Data()
        if UInt64(max(0, offset) + d.count) >= whole { try? FileManager.default.removeItem(at: f) }
        return d
    }
}
