// The one line that shows which message a reply answers. It travels with the reply, so the original need not be loaded.
import Foundation

public struct Quote: Codable, Equatable, Sendable {
    public var id: String, from: Side, name: String, text: String
    public init(id: String, from: Side, name: String, text: String) { self.id = id; self.from = from; self.name = name; self.text = text }
    public init(_ m: Message) { self.init(id: m.id, from: m.from, name: m.name, text: Self.line(m.body, file: m.files.first?.name)) }

    /// The first words of a body without its Markdown signs, or the name of its first file.
    public static func line(_ body: String, file: String? = nil) -> String {
        for b in Markdown.parse(String(body.prefix(800))).blocks { if let t = first(b) { return t.count > 160 ? String(t.prefix(159)) + "…" : t } }
        return file ?? ""
    }
    private static func first(_ b: MarkdownBlock) -> String? {
        func plain(_ i: [Inline]) -> String? { let t = i.map(\.text).joined().split(whereSeparator: \.isWhitespace).joined(separator: " "); return t.isEmpty ? nil : t }
        switch b {
        case .heading(_, let t), .paragraph(let t): return plain(t)
        case .list(let l): return l.lazy.compactMap { plain($0.text) }.first
        case .code(let c): return c.code.split(whereSeparator: \.isNewline).lazy.compactMap { plain([Inline(String($0))]) }.first
        case .table(let t): return plain(t.header.flatMap { $0 + [Inline(" ")] })
        case .quote(let q): return q.lazy.compactMap { first($0) }.first
        case .rule: return nil
        }
    }
}
extension MessageStore {
    func quote(_ id: String) throws -> Quote? {
        try sql.query("SELECT side,name,body,(SELECT name FROM attachments WHERE message=m.id ORDER BY place LIMIT 1) FROM messages m WHERE id=?", [.text(id)]) { Quote(id: id, from: Side(rawValue: $0.text(0)) ?? .owner, name: $0.text(1), text: Quote.line($0.text(2), file: $0.textOrNil(3))) }.first
    }
}
