// A question a bot asks with a message. The app shows it as a card; the answer is an ordinary reply, so any helper can read it.
import Foundation

public struct Question: Codable, Equatable, Sendable {
    public struct Option: Codable, Equatable, Sendable { public var label: String, detail: String?; public init(_ l: String, _ d: String? = nil) { label = l; detail = d } }
    public var text: String, options: [Option], many = false, other = true
    public init(_ text: String, _ options: [Option], many: Bool = false, other: Bool = true) { self.text = text; self.options = options; self.many = many; self.other = other }
    public init(from d: Decoder) throws { let c = try d.container(keyedBy: CodingKeys.self); text = try c.decode(String.self, forKey: .text); options = try c.decode([Option].self, forKey: .options); many = try c.decodeIfPresent(Bool.self, forKey: .many) ?? false; other = try c.decodeIfPresent(Bool.self, forKey: .other) ?? true }
    public static let most = 4
    /// Short enough for one card. What does not fit belongs in the message.
    public static func check(_ q: [Question]) throws {
        guard (1...most).contains(q.count) else { throw HubError("Ask 1 to \(most) questions in one message.") }
        for x in q {
            guard !x.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, x.text.count <= 300 else { throw HubError("A question needs up to 300 letters.") }
            guard x.options.count <= 6, x.options.count >= 2 || x.options.isEmpty && x.other else { throw HubError("A question has 2 to 6 choices, or none and room for an answer.") }
            guard x.options.allSatisfy({ !$0.label.trimmingCharacters(in: .whitespaces).isEmpty && $0.label.count <= 80 && !$0.label.contains("\n") && ($0.detail?.count ?? 0) <= 200 }), Set(x.options.map(\.label)).count == x.options.count else { throw HubError("Each choice needs its own label of up to 80 letters.") }
        }
    }
    /// What the owner chose, as the text of the reply.
    public static func answer(_ q: [Question], _ a: [[String]]) -> String { q.count == 1 ? a[0].joined(separator: ", ") : zip(q, a).map { "**\($0.text)** \($1.joined(separator: ", "))" }.joined(separator: "\n") }
}
/// Bots named with @ in a message. The longest name wins, so "@Builder Two" is not "@Builder".
public enum Mentions {
    public static func of(_ text: String, _ bots: [Bot]) -> [Bot] {
        var out: [Bot] = []; let names = bots.sorted { $0.name.count > $1.name.count }; var i = text.startIndex
        while let at = text[i...].firstIndex(of: "@") {
            i = text.index(after: at); if at > text.startIndex, text[text.index(before: at)].isLetter || text[text.index(before: at)].isNumber { continue }
            if let b = names.first(where: { b in guard let r = text[i...].range(of: b.name, options: [.anchored, .caseInsensitive]) else { return false }; return r.upperBound == text.endIndex || !(text[r.upperBound].isLetter || text[r.upperBound].isNumber) }), !out.contains(where: { $0.id == b.id }) { out.append(b) }
        }
        return out
    }
}
