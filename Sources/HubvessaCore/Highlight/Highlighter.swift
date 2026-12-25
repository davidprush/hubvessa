// Splits code into coloured pieces. The pieces joined together are always exactly the code that went in.
import Foundation

public struct CodeToken: Equatable, Sendable {
    public enum Kind: Sendable { case plain, keyword, string, comment, flag, variable, number, type, key, added, removed, mark }
    public var kind: Kind, text: String
    public init(_ kind: Kind, _ text: String) { self.kind = kind; self.text = text }
}
public enum Highlighter {
    /// Longer code is shown in one colour, so one huge paste can't slow the window down.
    public static let longest = 200_000
    public static func tokens(_ code: String, _ language: CodeLanguage) -> [CodeToken] {
        guard language != .other, code.utf8.count <= longest else { return code.isEmpty ? [] : [CodeToken(.plain, code)] }
        var s = Scan(Array(code))
        switch language {
        case .zsh, .bash, .shell: ShellCode.read(&s)
        case .swift: ProgramCode.swift(&s)
        case .python: ProgramCode.python(&s)
        case .json: DataCode.json(&s)
        case .markdown: DataCode.markdown(&s)
        case .diff: DataCode.diff(&s)
        case .other: break
        }
        return s.finish()
    }
}
public enum HighlightCache {
    public static let limit = 3 << 20
    struct Key: Hashable, Sendable { let language: CodeLanguage, code: String }
    static let shared = BoundedCache<Key, [CodeToken]>(limit: limit)
    public static func tokens(_ b: CodeBlock) -> [CodeToken] { shared.value(Key(language: b.language, code: b.code), cost: { $0.reduce(b.code.utf8.count + 64) { $0 + $1.text.utf8.count + 40 } }) { Highlighter.tokens(b.code, b.language) } }
}

/// A place in the code, and the pieces found so far.
struct Scan {
    let s: [Character]
    var i = 0
    private var out: [CodeToken] = []
    init(_ s: [Character]) { self.s = s }
    var done: Bool { i >= s.count }
    func at(_ n: Int) -> Character? { n >= 0 && n < s.count ? s[n] : nil }
    func starts(_ t: String, at n: Int? = nil) -> Bool { var k = n ?? i; for c in t { guard at(k) == c else { return false }; k += 1 }; return true }
    /// Takes everything up to n as one piece.
    mutating func take(_ kind: CodeToken.Kind, to n: Int) {
        let e = min(max(n, i + 1), s.count); guard i < e else { return }
        let t = String(s[i..<e]); i = e
        if out.last?.kind == kind { out[out.count - 1].text += t } else { out.append(CodeToken(kind, t)) }
    }
    func lineEnd(_ n: Int) -> Int { var k = n; while k < s.count, !s[k].isNewline { k += 1 }; return k }
    func run(_ n: Int, _ ok: (Character) -> Bool) -> Int { var k = n; while k < s.count, ok(s[k]) { k += 1 }; return k }
    /// The place after a quoted text that starts at n and ends with the same mark. One line only unless it may go on.
    func quoted(_ n: Int, _ mark: Character, lines: Bool = false, escapes: Bool = true) -> Int {
        var k = n + 1
        while k < s.count { let c = s[k]; if escapes, c == "\\" { k += 2; continue }; if c == mark { return k + 1 }; if !lines, c.isNewline { return k }; k += 1 }
        return s.count
    }
    /// The place after the next t, or the end.
    func after(_ t: String, from n: Int, escapes: Bool = false) -> Int { var k = n; while k < s.count { if escapes, s[k] == "\\" { k += 2; continue }; if starts(t, at: k) { return k + t.count }; k += 1 }; return s.count }
    func number(_ n: Int) -> Int { var k = run(n) { $0.isASCII && ($0.isHexDigit || $0 == "_" || $0 == "x" || $0 == "o") }; if at(k) == ".", at(k + 1)?.isNumber == true { k = run(k + 1) { $0.isASCII && ($0.isNumber || $0 == "_" || $0 == "e") } }; return k }
    mutating func finish() -> [CodeToken] { if !done { take(.plain, to: s.count) }; return out }
}
func isName(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }
