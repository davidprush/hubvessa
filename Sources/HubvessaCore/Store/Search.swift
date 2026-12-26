// Plain full-text search over messages, and the kinds a search can be narrowed to.
import Foundation

public enum SearchKind: String, Codable, Sendable, CaseIterable { case code, images, decisions, questions, pinned
    public var title: String { rawValue.capitalized }
    /// The same test at both ends, so an older helper's answer can be narrowed here.
    public func matches(_ m: Message) -> Bool {
        switch self {
        case .code: Self.holdsCode(m.body)
        case .images: m.files.contains(where: \.isPicture)
        case .decisions: m.decision
        case .questions: Self.asks(m.body)
        case .pinned: m.pinned
        }
    }
    static func holdsCode(_ t: String) -> Bool {
        func any(_ b: [MarkdownBlock]) -> Bool { b.contains { switch $0 { case .code: true; case .quote(let q): any(q); default: false } } }
        return (t.contains("```") || t.contains("~~~")) && any(Markdown.parse(t).blocks)
    }
    /// A sentence that ends in a question mark. One inside code or a web address does not count.
    static func asks(_ t: String) -> Bool {
        guard t.contains("?") else { return false }
        func ends(_ i: [Inline]) -> Bool { i.map { $0.code ? "x" : $0.text }.joined().range(of: "\\?[\"'”’)\\]!?]*(\\s|$)", options: .regularExpression) != nil }
        func any(_ b: [MarkdownBlock]) -> Bool { b.contains { switch $0 {
            case .heading(_, let i), .paragraph(let i): ends(i)
            case .list(let l): l.contains { ends($0.text) }
            case .table(let t): ([t.header] + t.rows).contains { $0.contains(where: ends) }
            case .quote, .code, .rule: false // a quoted question is someone else's
            } } }
        return any(Markdown.parse(t).blocks)
    }
    /// Narrows what SQLite looks at. matches decides.
    var sql: String {
        switch self {
        case .code: "(instr(m.body,'```')>0 OR instr(m.body,'~~~')>0)"
        case .images: "EXISTS(SELECT 1 FROM attachments WHERE message=m.id)"
        case .decisions: "m.decision=1"
        case .questions: "instr(m.body,'?')>0"
        case .pinned: "m.pinned=1"
        }
    }
}
extension Attachment {
    static let pictureKinds: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "tif", "tiff"]
    public var isPicture: Bool { Self.pictureKinds.contains((name as NSString).pathExtension.lowercased()) }
}
extension MessageStore {
    /// Every word must appear; the last one may be unfinished. Every kind must match too. With kinds, the text may be empty.
    public func search(_ text: String, kinds: [SearchKind] = [], limit: Int = 100) throws -> [Message] {
        let w = text.split(whereSeparator: \.isWhitespace).map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"*" }
        guard !w.isEmpty || !kinds.isEmpty else { return [] }
        let start = w.isEmpty ? "WHERE 1" : "JOIN words ON words.id=m.id WHERE words MATCH ?", rest = kinds.map { " AND " + $0.sql }.joined(), words: [Value] = w.isEmpty ? [] : [.text("body:(" + w.joined(separator: " AND ") + ")")]
        return try locked {
            var out: [Message] = [], before = Int.max
            while out.count < limit {
                let some = try messages("\(start)\(rest) AND m.seq<? ORDER BY m.seq DESC LIMIT ?", words + [.int(before), .int(limit)])
                out += some.filter { m in kinds.allSatisfy { $0.matches(m) } }
                guard some.count == limit, let last = some.last else { break }; before = last.seq
            }
            return Array(out.prefix(limit))
        }
    }
}
