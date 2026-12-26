// Text put at a prompt without running it. The two marks around it tell the shell that it was pasted, so a line break in it is only text.
import Foundation

public struct TerminalPaste: Equatable, Sendable {
    public static let begin = "\u{1b}[200~", end = "\u{1b}[201~"
    /// Without a line break at the end, and without control characters, which could end the paste early.
    public let text: String
    /// How many control characters were left out.
    public let removed: Int
    /// Nil when there is nothing to put at the prompt.
    public init?(_ code: String) {
        var out = String.UnicodeScalarView(), gone = 0, wasReturn = false
        for s in code.unicodeScalars {
            defer { wasReturn = s == "\r" }
            switch s.value {
            case 0x0a: if !wasReturn { out.append("\n") }
            case 0x0d: out.append("\n")
            case 0x09: out.append(s)
            case 0..<0x20, 0x7f...0x9f: gone += 1
            default: out.append(s)
            }
        }
        while out.last == "\n" { out.removeLast() }
        guard out.contains(where: { !$0.properties.isWhitespace }) else { return nil }
        text = String(out); removed = gone
    }
    public var lines: Int { text.unicodeScalars.reduce(1) { $0 + ($1 == "\n" ? 1 : 0) } }
    /// There is never a line break or return after the text or after the closing mark.
    public var bytes: [UInt8] { Array((Self.begin + text + Self.end).utf8) }
}
