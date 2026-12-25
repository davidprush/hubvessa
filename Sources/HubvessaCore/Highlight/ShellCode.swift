// Zsh, Bash and plain shell.
import Foundation

enum ShellCode {
    /// The word after these starts a new command.
    private static let openers: Set<String> = ["if", "then", "else", "elif", "do", "while", "until", "time", "!"]
    private static let words: Set<String> = openers.union(["fi", "for", "done", "case", "esac", "select", "function", "return", "break", "continue", "exit", "set", "unset", "shift", "trap", "eval", "exec", "source", "setopt", "unsetopt", "emulate", "autoload"])
    private static let declare: Set<String> = ["local", "export", "typeset", "declare", "readonly", "integer"]

    static func read(_ s: inout Scan) {
        var first = true, declaring = false, wantsIn = false, waiting: [(String, Bool)] = []
        while let c = s.at(s.i) {
            let b = s.at(s.i - 1), fresh = b == nil || b!.isWhitespace || "();|&`".contains(b!)
            if c.isNewline {
                s.take(.plain, to: s.i + 1); first = true; declaring = false
                for (end, tabs) in waiting { heredoc(&s, end, tabs) }; waiting = []
            } else if c == "#", fresh { s.take(.comment, to: s.lineEnd(s.i)) }
            else if c == "\\" { s.take(.plain, to: s.i + 2) }
            else if c == "'" { s.take(.string, to: s.quoted(s.i, "'", lines: true, escapes: false)); first = false }
            else if c == "\"" { s.take(.string, to: double(s, s.i, 0)); first = false }
            else if c == "$" {
                let n = s.at(s.i + 1)
                if n == "'" { s.take(.string, to: s.quoted(s.i + 1, "'", lines: true)) }
                else if n == "{" { s.take(.variable, to: brace(s, s.i + 2)) }
                else if n == "(" { s.take(.plain, to: s.i + 2); first = true; continue }
                else if let n, isName(n) { s.take(.variable, to: n.isNumber ? s.i + 2 : s.run(s.i + 1, isName)) }
                else if let n, "@*#?$!-".contains(n) { s.take(.variable, to: s.i + 2) }
                else { s.take(.plain, to: s.i + 1) }
                first = false
            }
            else if s.starts("<<<") { s.take(.plain, to: s.i + 3) }
            else if s.starts("<<") {
                var k = s.i + 2; let tabs = s.at(k) == "-"; if tabs { k += 1 }; k = s.run(k) { $0 == " " }
                if let q = s.at(k), q == "'" || q == "\"" { let e = s.quoted(k, q); waiting.append((String(s.s[(k + 1)..<max(k + 1, min(e - 1, s.s.count))]), tabs)); k = e }
                else { let e = s.run(k, isName); if e > k { waiting.append((String(s.s[k..<e]), tabs)) }; k = e }
                s.take(.plain, to: k)
            }
            else if c == "-", fresh, let n = s.at(s.i + 1), n.isLetter || n == "-" { s.take(.flag, to: s.run(s.i) { isName($0) || $0 == "-" }) }
            else if isName(c) || "./~%+@:,".contains(c) {
                let e = s.run(s.i) { isName($0) || "./~%+@:,-".contains($0) }, w = String(s.s[s.i..<e])
                if fresh, wantsIn, w == "in" { s.take(.keyword, to: e); wantsIn = false; first = true; continue }
                if fresh, first || declaring, isName(c), !c.isNumber, s.at(e) == "=" || (w.hasSuffix("+") && s.at(e) == "=") { s.take(.variable, to: e); s.take(.plain, to: s.i + 1); continue }
                if fresh, first, words.contains(w) { s.take(.keyword, to: e); first = openers.contains(w); wantsIn = ["for", "case", "select"].contains(w); continue }
                if fresh, first, declare.contains(w) { s.take(.keyword, to: e); declaring = true; first = false; continue }
                s.take(w.allSatisfy { $0.isASCII && $0.isNumber } ? .number : .plain, to: e); first = false
            }
            else { s.take(.plain, to: s.i + 1); if ";|&({!".contains(c) { first = true; declaring = false } else if !c.isWhitespace { first = c == ")" } }
        }
    }
    /// Text in double quotes, with any "$(…)" inside it, which may hold quotes of its own.
    private static func double(_ s: Scan, _ n: Int, _ deep: Int) -> Int {
        var k = n + 1
        while let c = s.at(k) {
            if c == "\\" { k += 2 } else if c == "\"" { return k + 1 } else if c == "$", s.at(k + 1) == "(", deep < 20 { k = inside(s, k + 2, deep + 1) } else { k += 1 }
        }
        return s.s.count
    }
    private static func inside(_ s: Scan, _ n: Int, _ deep: Int) -> Int {
        var k = n, open = 1
        while let c = s.at(k) {
            if c == "\\" { k += 2 } else if c == "\"" { k = double(s, k, deep) } else if c == "'" { k = s.quoted(k, "'", lines: true, escapes: false) }
            else { k += 1; if c == "(" { open += 1 } else if c == ")" { open -= 1; if open == 0 { return k } } }
        }
        return s.s.count
    }
    private static func brace(_ s: Scan, _ n: Int) -> Int {
        var k = n, open = 1
        while let c = s.at(k), !c.isNewline { k += 1; if c == "{" { open += 1 } else if c == "}" { open -= 1; if open == 0 { break } } }
        return k
    }
    private static func heredoc(_ s: inout Scan, _ end: String, _ tabs: Bool) {
        while !s.done {
            let e = s.lineEnd(s.i); var line = String(s.s[s.i..<e]); if tabs { line = String(line.drop { $0 == "\t" }) }
            s.take(.string, to: min(e + 1, s.s.count))
            if line == end { return }
        }
    }
}
