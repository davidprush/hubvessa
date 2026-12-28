// Sending and fetching attachments in pieces, with the SHA-256 checked at both ends.
import Foundation

public enum Transfer {
    static let piece = 1 << 19
    public static func send(_ file: URL, id: String, over hub: any Hub) async throws -> Attachment {
        let name = file.lastPathComponent
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder) else { throw HubError("\(name) is no longer where it was. Remove it or attach it again.") }
        guard !isFolder.boolValue else { throw HubError("\(name) is a folder. Compress it first, then attach the archive.") }
        guard let h = try? FileHandle(forReadingFrom: file) else { throw HubError("\(name) can't be read.") }
        defer { try? h.close() }
        let size = Int(try h.seekToEnd()); try h.seek(toOffset: 0)
        guard size <= MessageStore.fileLimit else { throw HubError("\(name) is larger than 100 MB.") }
        let sum = try Checksum.of(file: file)
        var at = 0
        while true {
            let d = try h.read(upToCount: piece) ?? Data(), last = d.isEmpty || at + d.count >= size
            var q = Request(.put); q.id = id; q.name = name; q.offset = at; q.data = d; q.sha256 = last ? sum : nil
            if let a = try await hub.call(q).attachment { guard a.sha256 == sum else { throw HubError("\(name) did not arrive intact. Send it again.") }; return a }
            guard !last else { throw HubError("\(HubNames.machine) did not confirm \(name). Send it again.") }
            at += d.count
        }
    }
    public static func target(_ a: Attachment, in folder: URL) -> URL { folder.appending(path: FileName.safe(a.name)) }
    /// Downloads next to the target first, and puts it in place only when the SHA-256 matches.
    @discardableResult public static func fetch(_ a: Attachment, into folder: URL, replace: Bool = false, from op: Request.Op = .get, over hub: any Hub) async throws -> URL {
        let fm = FileManager.default, to = target(a, in: folder), tmp = folder.appending(path: ".\(UUID().uuidString).hubvessa-download")
        do { try fm.createDirectory(at: folder, withIntermediateDirectories: true) } catch { throw HubError("The folder \(folder.path) can't be used. Choose another in Settings.") }
        guard replace || !fm.fileExists(atPath: to.path) else { throw HubError("\(to.lastPathComponent) is already in \(folder.lastPathComponent).") }
        guard fm.createFile(atPath: tmp.path, contents: nil), let h = try? FileHandle(forWritingTo: tmp) else { throw HubError("The folder \(folder.path) can't be written to. Choose another in Settings.") }
        defer { try? h.close(); try? fm.removeItem(at: tmp) }
        var at = 0
        while at < a.size {
            var q = Request(op); if op == .piece { q.path = a.id } else { q.id = a.id }; q.offset = at; q.limit = piece
            guard let d = try await hub.call(q).data, !d.isEmpty else { break }
            try h.write(contentsOf: d); at += d.count
        }
        try h.close()
        guard try Checksum.of(file: tmp) == a.sha256 else { throw HubError("\(a.name) did not match its SHA-256, so it was not saved. Try the download again.") }
        if fm.fileExists(atPath: to.path) { _ = try fm.replaceItemAt(to, withItemAt: tmp) } else { try fm.moveItem(at: tmp, to: to) }
        return to
    }
}
