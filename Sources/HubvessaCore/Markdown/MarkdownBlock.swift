// What a message body is made of once it has been read as Markdown.
import Foundation

/// A stretch of text with one look.
public struct Inline: Equatable, Sendable {
    public var text: String, bold = false, italic = false, strike = false, code = false, link: URL?
    public init(_ text: String, bold: Bool = false, italic: Bool = false, strike: Bool = false, code: Bool = false, link: URL? = nil) {
        self.text = text; self.bold = bold; self.italic = italic; self.strike = strike; self.code = code; self.link = link
    }
}
public struct ListItem: Equatable, Sendable {
    public enum Marker: Equatable, Sendable { case bullet, number(Int), task(Bool) }
    public var depth: Int, marker: Marker, text: [Inline]
    public init(depth: Int, marker: Marker, text: [Inline]) { self.depth = depth; self.marker = marker; self.text = text }
}
public struct CodeBlock: Equatable, Sendable {
    public var language: CodeLanguage, code: String
    public init(_ language: CodeLanguage, _ code: String) { self.language = language; self.code = code }
}
public struct MarkdownTable: Equatable, Sendable {
    public enum Align: Equatable, Sendable { case left, center, right }
    /// Every row has as many cells as the header.
    public var header: [[Inline]], align: [Align], rows: [[[Inline]]]
}
public indirect enum MarkdownBlock: Equatable, Sendable {
    case heading(Int, [Inline])
    /// Line breaks inside a paragraph are kept as they were typed.
    case paragraph([Inline])
    case list([ListItem])
    case code(CodeBlock)
    case table(MarkdownTable)
    case quote([MarkdownBlock])
    case rule
}
/// A whole message body, ready to draw.
public struct MarkdownDocument: Equatable, Sendable {
    public var blocks: [MarkdownBlock]
    /// Code and tables read better in a wider bubble.
    public var wide: Bool { blocks.contains { switch $0 { case .code, .table: true; default: false } } }
    /// Roughly how many bytes this takes, so the cache can keep to its limit.
    public let cost: Int
    init(_ b: [MarkdownBlock]) { blocks = b; cost = b.reduce(64) { $0 + Self.cost($1) } }
    private static func cost(_ i: [Inline]) -> Int { i.reduce(32) { $0 + $1.text.utf8.count + 96 } }
    private static func cost(_ b: MarkdownBlock) -> Int {
        switch b {
        case .heading(_, let t), .paragraph(let t): 48 + cost(t)
        case .list(let l): l.reduce(48) { $0 + 48 + cost($1.text) }
        case .code(let c): 64 + c.code.utf8.count
        case .table(let t): ([t.header] + t.rows).reduce(64) { $0 + $1.reduce(32) { $0 + cost($1) } }
        case .quote(let q): q.reduce(48) { $0 + cost($1) }
        case .rule: 16
        }
    }
}
