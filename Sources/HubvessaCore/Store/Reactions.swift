// Reactions: one person can add each of three to a message, once.
import Foundation

public struct Reaction: Codable, Equatable, Sendable {
    public static let all = ["👍", "👎", "❤️"]
    public var side: Side, name: String, emoji: String, added: Double
    public init(side: Side, name: String, emoji: String, added: Double) { self.side = side; self.name = name; self.emoji = emoji; self.added = added }
    /// The kept form of a typed reaction. A heart may arrive with or without the mark that makes it a coloured one.
    public static func known(_ s: String) -> String? {
        func bare(_ t: String) -> String { String(String.UnicodeScalarView(t.unicodeScalars.filter { $0.value != 0xFE0F })) }
        let t = bare(s.trimmingCharacters(in: .whitespaces)); return all.first { bare($0) == t }
    }
}
extension Message {
    public func reacted(_ s: Side, _ emoji: String) -> Bool { reactions?.contains { $0.side == s && $0.emoji == emoji } ?? false }
}
extension MessageStore {
    /// Adds the reaction, or takes it back when it is there. `on` asks for one of the two, so a repeated request changes nothing.
    @discardableResult public func react(_ id: String, _ emoji: String, by side: Side, name: String, on: Bool? = nil) throws -> Message {
        try locked { try sql.together {
            guard let e = Reaction.known(emoji) else { throw HubError("A reaction is one of \(Reaction.all.joined(separator: " ")).") }
            guard let m = try find(id) else { throw HubError("That message is not in the store.") }
            let has = m.reacted(side, e), want = on ?? !has
            guard want != has else { return m }
            if want { try sql.run("INSERT INTO reactions(message,side,name,emoji,added) VALUES(?,?,?,?,?)", [.text(id), .text(side.rawValue), .text(name), .text(e), .real(now())]) }
            else { try sql.run("DELETE FROM reactions WHERE message=? AND side=? AND emoji=?", [.text(id), .text(side.rawValue), .text(e)]) }
            try changed()
            return try find(id)!
        } }
    }
    /// Nil when there are none, so messages without any look the same to every version.
    func reactions(_ id: String) throws -> [Reaction]? {
        let r = try sql.query("SELECT side,name,emoji,added FROM reactions WHERE message=? ORDER BY added,side", [.text(id)]) { Reaction(side: Side(rawValue: $0.text(0)) ?? .owner, name: $0.text(1), emoji: $0.text(2), added: $0.real(3)) }
        return r.isEmpty ? nil : r
    }
}
