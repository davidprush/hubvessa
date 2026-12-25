// Swift and Python.
import Foundation

enum ProgramCode {
    private static let swiftWords: Set<String> = ["actor", "any", "as", "associatedtype", "async", "await", "borrowing", "break", "case", "catch", "class", "consuming", "continue", "convenience", "default", "defer", "deinit", "do", "else", "enum", "extension", "fallthrough", "false", "fileprivate", "final", "for", "func", "guard", "if", "import", "in", "indirect", "init", "inout", "internal", "is", "lazy", "let", "mutating", "nil", "nonisolated", "nonmutating", "open", "operator", "override", "package", "private", "protocol", "public", "repeat", "required", "rethrows", "return", "self", "Self", "some", "static", "struct", "subscript", "super", "switch", "throw", "throws", "true", "try", "typealias", "unowned", "var", "weak", "where", "while"]
    private static let pythonWords: Set<String> = ["and", "as", "assert", "async", "await", "break", "class", "continue", "def", "del", "elif", "else", "except", "False", "finally", "for", "from", "global", "if", "import", "in", "is", "lambda", "match", "None", "nonlocal", "not", "or", "pass", "raise", "return", "self", "True", "try", "while", "with", "yield"]

    static func swift(_ s: inout Scan) {
        while let c = s.at(s.i) {
            if s.starts("//") { s.take(.comment, to: s.lineEnd(s.i)) }
            else if s.starts("/*") { // comments can sit inside comments
                var k = s.i + 2, open = 1
                while k < s.s.count, open > 0 { if s.starts("/*", at: k) { open += 1; k += 2 } else if s.starts("*/", at: k) { open -= 1; k += 2 } else { k += 1 } }
                s.take(.comment, to: k)
            }
            else if s.starts("\"\"\"") { s.take(.string, to: s.after("\"\"\"", from: s.i + 3, escapes: true)) }
            else if c == "\"" { s.take(.string, to: s.quoted(s.i, "\"")) }
            else if c == "#", let e = Optional(s.run(s.i) { $0 == "#" }), s.at(e) == "\"" { s.take(.string, to: s.after("\"" + String(repeating: "#", count: e - s.i), from: e + 1)) }
            else if c == "@" || c == "#", s.at(s.i + 1)?.isLetter == true { s.take(.keyword, to: s.run(s.i + 1, isName)) }
            else { word(&s, c, swiftWords) }
        }
    }
    static func python(_ s: inout Scan) {
        while let c = s.at(s.i) {
            if c == "#" { s.take(.comment, to: s.lineEnd(s.i)) }
            else if s.starts("\"\"\"") || s.starts("'''") { s.take(.string, to: s.after(String(repeating: c, count: 3), from: s.i + 3, escapes: true)) }
            else if c == "\"" || c == "'" { s.take(.string, to: s.quoted(s.i, c)) }
            else if c == "@", s.at(s.i + 1)?.isLetter == true, s.s[..<s.i].reversed().first(where: { $0 != " " && $0 != "\t" })?.isNewline ?? true { s.take(.keyword, to: s.run(s.i + 1) { isName($0) || $0 == "." }) }
            else if c.isLetter { // r"…", f'…' and the like
                let e = s.run(s.i, isName), w = String(s.s[s.i..<e])
                if e - s.i <= 2, let q = s.at(e), q == "\"" || q == "'", w.lowercased().allSatisfy({ "rbfu".contains($0) }) {
                    let three = String(repeating: q, count: 3)
                    s.take(.string, to: s.starts(three, at: e) ? s.after(three, from: e + 3, escapes: true) : s.quoted(e, q))
                } else { word(&s, c, pythonWords) }
            }
            else { word(&s, c, pythonWords) }
        }
    }
    private static func word(_ s: inout Scan, _ c: Character, _ words: Set<String>) {
        if c.isASCII, c.isNumber { s.take(.number, to: s.number(s.i)) }
        else if isName(c) {
            let e = s.run(s.i, isName), w = String(s.s[s.i..<e])
            // A member such as .default is a name, not the keyword.
            s.take(words.contains(w) && s.at(s.i - 1) != "." ? .keyword : c.isUppercase ? .type : .plain, to: e)
        } else { s.take(.plain, to: s.i + 1) }
    }
}
