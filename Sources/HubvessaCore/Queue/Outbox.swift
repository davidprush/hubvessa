// Messages written while HubMachine can't be reached. They are kept on this Mac, in order, until HubMachine has stored them.
import Foundation

public struct Queued: Codable, Equatable, Identifiable, Sendable {
    public var thread: String, name: String, draft: Draft, queued: Double, sizes: [String: Int] = [:]
    /// Why HubMachine turned it down. It then waits for Retry or Cancel, and the others go on.
    public var refused: String?
    public init(thread: String, name: String, draft: Draft, queued: Double, sizes: [String: Int] = [:]) { self.thread = thread; self.name = name; self.draft = draft; self.queued = queued; self.sizes = sizes }
    /// The id the message will have in the store, so sending it twice stores it once.
    public var id: String { draft.id }
    /// What the conversation shows until then.
    public var message: Message {
        var m = Message(id: id, thread: thread, from: .owner, name: name, body: draft.text.trimmingCharacters(in: .whitespacesAndNewlines), sent: queued, replyTo: draft.replyTo, decision: draft.decision, files: draft.files.map { Attachment(id: $0.id, name: $0.name, size: sizes[$0.id] ?? 0, sha256: "") })
        m.quote = draft.quote; return m
    }
}
public struct Outbox: Codable, Equatable, Sendable {
    public private(set) var items: [Queued] = []
    public init() {}
    /// The one to send now: the oldest that was not turned down.
    public var next: Queued? { items.first { $0.refused == nil } }
    public subscript(_ id: String) -> Queued? { items.first { $0.id == id } }
    public mutating func add(_ q: Queued) { if let i = items.firstIndex(where: { $0.id == q.id }) { items[i] = q } else { items.append(q) } }
    public mutating func remove(_ id: String) { items.removeAll { $0.id == id } }
    public mutating func refuse(_ id: String, _ why: String?) { if let i = items.firstIndex(where: { $0.id == id }) { items[i].refused = why } }
}
/// Copies of attached files, so a queued message still has them when the originals are moved or changed.
public struct OutboxFiles: Sendable {
    public let folder: URL
    public init(_ folder: URL) { self.folder = folder }
    /// Returns the draft with its files where they are kept, and their sizes.
    public func take(_ d: Draft) throws -> (Draft, [String: Int]) {
        let fm = FileManager.default; var d = d, sizes: [String: Int] = [:]
        for i in d.files.indices {
            let from = URL(fileURLWithPath: d.files[i].path), box = folder.appending(path: d.files[i].id), to = box.appending(path: from.lastPathComponent), n = from.lastPathComponent
            var isFolder: ObjCBool = false
            guard fm.fileExists(atPath: from.path, isDirectory: &isFolder) else { throw HubError("\(n) is no longer where it was. Remove it or attach it again.") }
            guard !isFolder.boolValue else { throw HubError("\(n) is a folder. Compress it first, then attach the archive.") }
            let size = try fm.attributesOfItem(atPath: from.path)[.size] as? Int ?? 0; guard size <= MessageStore.fileLimit else { throw HubError("\(n) is larger than 100 MB.") }
            sizes[d.files[i].id] = size
            guard from.standardizedFileURL.path != to.standardizedFileURL.path else { continue }
            try fm.createDirectory(at: box, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if fm.fileExists(atPath: to.path) { try fm.removeItem(at: to) }
            do { try fm.copyItem(at: from, to: to) } catch { throw HubError("\(n) can't be kept for later. \(error.localizedDescription)") }
            d.files[i].path = to.path
        }
        return (d, sizes)
    }
    /// Removes copies that nothing refers to any more.
    public func clear(keeping used: Set<String>) {
        for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where !used.contains(f.lastPathComponent) { try? FileManager.default.removeItem(at: f) }
    }
}
