// What the Coordinator is doing in a conversation right now. It ends with the Coordinator's next message there, or by itself after a while.
import Foundation

public struct Activity: Codable, Equatable, Sendable {
    public static let usual = 600.0, longest = 86_400.0
    public var thread: String, text: String, updated: Double, expires: Double
    public init(thread: String, text: String, updated: Double, expires: Double) { self.thread = thread; self.text = text; self.updated = updated; self.expires = expires }
}
extension MessageStore {
    /// Says what is being done, for `ttl` seconds at most. Setting it again replaces it and starts the time over.
    @discardableResult public func setActivity(_ thread: String, _ text: String, ttl: Double = Activity.usual) throws -> Activity {
        guard ttl.isFinite, ttl >= 1, ttl <= Activity.longest else { throw HubError("An activity lasts from 1 second to 24 hours.") }
        let line = String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(200))
        return try locked { try sql.together {
            try check(thread); let t = now(), a = Activity(thread: thread, text: line, updated: t, expires: t + ttl)
            try sql.run("DELETE FROM activity WHERE expires<=?", [.real(t)])
            try sql.run("INSERT OR REPLACE INTO activity(thread,text,updated,expires) VALUES(?,?,?,?)", [.text(thread), .text(line), .real(t), .real(a.expires)])
            return a
        } }
    }
    /// True when there was one that had not run out.
    @discardableResult public func clearActivity(_ thread: String) throws -> Bool {
        try locked { try sql.together { try check(thread); let had = try activity()[thread] != nil; try endActivity(thread); return had } }
    }
    func endActivity(_ thread: String) throws { try sql.run("DELETE FROM activity WHERE thread=?", [.text(thread)]) }
    /// By conversation. One that has run out is not there. Every look asks for this again, so it needs no change of `rev`.
    public func activity() throws -> [String: Activity] {
        let a = try locked { try sql.query("SELECT thread,text,updated,expires FROM activity WHERE expires>?", [.real(now())]) { Activity(thread: $0.text(0), text: $0.text(1), updated: $0.real(2), expires: $0.real(3)) } }
        return Dictionary(a.map { ($0.thread, $0) }, uniquingKeysWith: { a, _ in a })
    }
}
