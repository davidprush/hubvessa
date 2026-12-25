// The message store on HubMachine: conversations, messages, delivery times and plain full-text search in one SQLite file.
import Foundation

public final class MessageStore: @unchecked Sendable {
    /// `version` is the form of the tables. `oldest` is the oldest form whose helpers can still use this store: 2 only adds tables, so 0.6.0 reads and writes it as before.
    public static let version = 2, oldest = 1, fileLimit = 100 << 20
    public let folder: URL
    let lock = NSRecursiveLock()
    let sql: SQL
    var now: () -> Double = { Date().timeIntervalSince1970 }

    /// Where the store lives in the account that keeps it. HUBVESSA_STORE points checks somewhere else.
    public static func home(_ env: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        env["HUBVESSA_STORE"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Hubvessa/store")
    }
    public init(_ folder: URL) throws {
        self.folder = folder
        let fm = FileManager.default, own: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        for f in [folder, folder.appending(path: "attachments"), folder.appending(path: "incoming")] {
            do { try fm.createDirectory(at: f, withIntermediateDirectories: true, attributes: own); try fm.setAttributes(own, ofItemAtPath: f.path) } catch { throw HubError("The message store folder can't be prepared at \(f.path). \(error.localizedDescription)") }
        }
        sql = try SQL(folder.appending(path: "messages.sqlite").path)
        try sql.together {
            try sql.run("CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value INTEGER NOT NULL)")
            let v = try sql.query("SELECT value FROM meta WHERE key='version'") { $0.int(0) }.first
            if let v, v > Self.version { throw HubError("This message store was made by a newer Hubvessa. Update hubvessactl on HubMachine.") }
            if v == nil { try create() }
            // Version 2, from 0.7.0. Nothing that was there is changed.
            guard try schema < 2 else { return }
            try sql.run("CREATE TABLE IF NOT EXISTS reactions(message TEXT NOT NULL, side TEXT NOT NULL, name TEXT NOT NULL, emoji TEXT NOT NULL, added REAL NOT NULL, PRIMARY KEY(message, side, emoji))")
            try sql.run("CREATE TABLE IF NOT EXISTS activity(thread TEXT PRIMARY KEY, text TEXT NOT NULL, updated REAL NOT NULL, expires REAL NOT NULL)")
            try sql.run("INSERT OR REPLACE INTO meta VALUES('schema',2)")
        }
        try clean()
    }
    /// The tables of version 1.
    private func create() throws {
        try sql.run("CREATE TABLE threads(id TEXT PRIMARY KEY, title TEXT NOT NULL, place INTEGER NOT NULL)")
        try sql.run("""
            CREATE TABLE messages(seq INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT NOT NULL UNIQUE, thread TEXT NOT NULL REFERENCES threads(id), side TEXT NOT NULL, name TEXT NOT NULL, body TEXT NOT NULL,
            sent REAL NOT NULL, stored REAL NOT NULL, read REAL, replied REAL, reply_to TEXT, decision INTEGER NOT NULL DEFAULT 0, pinned INTEGER NOT NULL DEFAULT 0, cites TEXT NOT NULL DEFAULT '[]')
            """)
        try sql.run("CREATE INDEX by_thread ON messages(thread, seq)")
        try sql.run("CREATE TABLE attachments(id TEXT PRIMARY KEY, message TEXT, place INTEGER NOT NULL DEFAULT 0, name TEXT NOT NULL, size INTEGER NOT NULL, sha256 TEXT NOT NULL, added REAL NOT NULL)")
        try sql.run("CREATE INDEX by_message ON attachments(message)")
        try sql.run("CREATE VIRTUAL TABLE words USING fts5(id UNINDEXED, body)")
        for (i, t) in [("strategist", "Strategist"), ("decisions", "Decisions"), ("daily-plan", "Daily plan")].enumerated() { try sql.run("INSERT INTO threads VALUES(?,?,?)", [.text(t.0), .text(t.1), .int(i)]) }
        try sql.run("INSERT INTO meta VALUES('version',?),('rev',1)", [.int(Self.oldest)])
    }
    /// The form of the tables in this file. Stores from before 0.7.0 do not say, and are 1.
    public var schema: Int { get throws { try locked { try sql.query("SELECT value FROM meta WHERE key='schema'") { $0.int(0) }.first ?? 1 } } }
    func check(_ thread: String) throws { guard !(try sql.query("SELECT 1 FROM threads WHERE id=?", [.text(thread)]) { _ in }).isEmpty else { throw HubError("There is no conversation called \(thread).") } }
    func locked<T>(_ f: () throws -> T) rethrows -> T { lock.lock(); defer { lock.unlock() }; return try f() }
    func changed() throws { try sql.run("UPDATE meta SET value=value+1 WHERE key='rev'") }
    /// Goes up with every change, so a reader can tell cheaply whether anything is new.
    public var rev: Int { get throws { try locked { try sql.query("SELECT value FROM meta WHERE key='rev'") { $0.int(0) }.first ?? 0 } } }

    // MARK: Writing

    /// Stores a message once. Sending the same id again returns the stored copy, so a lost answer never makes a duplicate.
    @discardableResult public func add(_ m: Message) throws -> Message {
        try locked {
            if let old = try find(m.id) { guard old.from == m.from, old.thread == m.thread, old.body == m.body else { throw HubError("A different message already uses this id.") }; return old }
            guard UUID(uuidString: m.id) != nil else { throw HubError("The message id is not valid.") }
            guard !m.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !m.files.isEmpty else { throw HubError("The message is empty.") }
            guard m.body.utf8.count <= 200_000 else { throw HubError("The message is too long. Attach it as a file instead.") }
            try check(m.thread)
            let t = now()
            try sql.together {
                let cites = String(decoding: try JSONEncoder().encode(m.cites), as: UTF8.self)
                try sql.run("INSERT INTO messages(id,thread,side,name,body,sent,stored,reply_to,decision,cites) VALUES(?,?,?,?,?,?,?,?,?,?)",
                            [.text(m.id), .text(m.thread), .text(m.from.rawValue), .text(m.name), .text(m.body), .real(m.sent), .real(t), .opt(m.replyTo), .int(m.decision ? 1 : 0), .text(cites)])
                var words = m.body
                for (i, f) in m.files.enumerated() {
                    try sql.run("UPDATE attachments SET message=?, place=? WHERE id=? AND message IS NULL", [.text(m.id), .int(i), .text(f.id)])
                    guard sql.changes == 1 else { throw HubError("The attachment \(f.name) is not on HubMachine. Send it again.") }
                    words += "\n" + f.name
                }
                try sql.run("INSERT INTO words VALUES(?,?)", [.text(m.id), .text(words)])
                if let r = m.replyTo {
                    guard let o = try find(r), o.thread == m.thread else { throw HubError("The message being answered is not in this conversation.") }
                    // The answered message is replied to. So are earlier ones the replier had already read. Quoting one's own message answers nothing.
                    if o.from == m.from.other { try sql.run("UPDATE messages SET read=COALESCE(read,?), replied=COALESCE(replied,?) WHERE thread=? AND side=? AND (id=? OR (seq<? AND read IS NOT NULL))", [.real(t), .real(t), .text(m.thread), .text(o.from.rawValue), .text(r), .int(o.seq)]) }
                }
                if m.from == .strategist { try endActivity(m.thread) }
                try changed()
            }
            return try find(m.id)!
        }
    }
    /// Marks messages from the other side as read. With no ids, everything up to `through` in the conversation.
    @discardableResult public func markRead(by reader: Side, thread: String? = nil, ids: [String] = [], through: Int? = nil) throws -> Int {
        try locked { try sql.together {
            var n = 0
            if ids.isEmpty {
                try sql.run("UPDATE messages SET read=? WHERE side=? AND read IS NULL AND (? IS NULL OR thread=?) AND seq<=?", [.real(now()), .text(reader.other.rawValue), .opt(thread), .opt(thread), .int(through ?? Int.max)]); n = sql.changes
            } else {
                for i in ids { try sql.run("UPDATE messages SET read=? WHERE id=? AND side=? AND read IS NULL", [.real(now()), .text(i), .text(reader.other.rawValue)]); n += sql.changes }
            }
            if n > 0 { try changed() }
            return n
        } }
    }
    public func flag(_ id: String, pinned: Bool? = nil, decision: Bool? = nil) throws {
        try locked { try sql.together {
            guard try find(id) != nil else { throw HubError("That message is not in the store.") }
            if let pinned { try sql.run("UPDATE messages SET pinned=? WHERE id=?", [.int(pinned ? 1 : 0), .text(id)]) }
            if let decision { try sql.run("UPDATE messages SET decision=? WHERE id=?", [.int(decision ? 1 : 0), .text(id)]) }
            try changed()
        } }
    }

    // MARK: Reading

    static let columns = "m.id,m.seq,m.thread,m.side,m.name,m.body,m.sent,m.stored,m.read,m.replied,m.reply_to,m.decision,m.pinned,m.cites"
    func messages(_ rest: String, _ v: [Value]) throws -> [Message] {
        var out = try sql.query("SELECT \(Self.columns) FROM messages m \(rest)", v) { r in
            var m = Message(id: r.text(0), thread: r.text(2), from: Side(rawValue: r.text(3)) ?? .owner, name: r.text(4), body: r.text(5), sent: r.real(6), replyTo: r.textOrNil(10), decision: r.int(11) == 1)
            m.seq = r.int(1); m.stored = r.realOrNil(7); m.read = r.realOrNil(8); m.replied = r.realOrNil(9); m.pinned = r.int(12) == 1
            m.cites = (try? JSONDecoder().decode([String].self, from: Data(r.text(13).utf8))) ?? []
            return m
        }
        for i in out.indices { out[i].files = try sql.query("SELECT id,name,size,sha256 FROM attachments WHERE message=? ORDER BY place", [.text(out[i].id)]) { Attachment(id: $0.text(0), name: $0.text(1), size: $0.int(2), sha256: $0.text(3)) }; out[i].reactions = try reactions(out[i].id); if let r = out[i].replyTo { out[i].quote = try quote(r) } }
        return out
    }
    public func find(_ id: String) throws -> Message? { try locked { try messages("WHERE m.id=?", [.text(id)]).first } }
    /// Messages the reader has not read yet, oldest first. Looking does not mark them.
    public func unread(for reader: Side) throws -> [Message] { try locked { try messages("WHERE m.side=? AND m.read IS NULL ORDER BY m.seq", [.text(reader.other.rawValue)]) } }
    public func snapshot(for reader: Side, thread: String?, limit: Int = 300) throws -> Snapshot {
        try locked {
            var s = Snapshot(); s.rev = try rev
            s.threads = try sql.query("SELECT t.id,t.title,(SELECT COUNT(*) FROM messages WHERE thread=t.id),(SELECT COUNT(*) FROM messages WHERE thread=t.id AND side=? AND read IS NULL) FROM threads t ORDER BY t.place", [.text(reader.other.rawValue)]) { Conversation(id: $0.text(0), title: $0.text(1), total: $0.int(2), unread: $0.int(3)) }
            for i in s.threads.indices { s.threads[i].newest = try messages("WHERE m.thread=? AND m.side=? ORDER BY m.seq DESC LIMIT 1", [.text(s.threads[i].id), .text(reader.other.rawValue)]).first }
            if let thread { s.messages = try messages("WHERE m.thread=? ORDER BY m.seq DESC LIMIT ?", [.text(thread), .int(max(1, limit))]).reversed() }
            s.pinned = try messages("WHERE m.pinned=1 ORDER BY m.seq DESC LIMIT 20", [])
            return s
        }
    }
    /// Plain full-text search. Every word must appear; the last one may be unfinished.
    public func search(_ text: String, limit: Int = 100) throws -> [Message] {
        let w = text.split(whereSeparator: \.isWhitespace).map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"*" }
        guard !w.isEmpty else { return [] }
        return try locked { try messages("JOIN words ON words.id=m.id WHERE words MATCH ? ORDER BY m.seq DESC LIMIT ?", [.text("body:(" + w.joined(separator: " AND ") + ")"), .int(limit)]) }
    }
}
