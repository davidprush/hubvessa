// JSON, Markdown and diffs.
import Foundation

enum DataCode {
    static func json(_ s: inout Scan) {
        while let c = s.at(s.i) {
            if c == "\"" { let e = s.quoted(s.i, "\""), n = s.run(e) { $0.isWhitespace }; s.take(s.at(n) == ":" ? .key : .string, to: e) }
            else if s.starts("//") { s.take(.comment, to: s.lineEnd(s.i)) }
            else if c.isNumber || (c == "-" && s.at(s.i + 1)?.isNumber == true) { s.take(.number, to: s.run(s.i + 1) { $0.isNumber || "+-.eE".contains($0) }) }
            else if c.isLetter { let e = s.run(s.i, isName), w = String(s.s[s.i..<e]); s.take(["true", "false", "null"].contains(w) ? .keyword : .plain, to: e) }
            else { s.take(.plain, to: s.i + 1) }
        }
    }
    static func markdown(_ s: inout Scan) {
        var fence = false
        while !s.done {
            let e = s.lineEnd(s.i), b = s.run(s.i) { $0 == " " || $0 == "\t" }
            if s.starts("```", at: b) || s.starts("~~~", at: b) { fence.toggle(); s.take(.keyword, to: e) }
            else if fence { if e > s.i { s.take(.string, to: e) } }
            else if s.at(b) == "#", s.at(s.run(b) { $0 == "#" }) == " " { s.take(.keyword, to: e) }
            else if s.at(b) == ">" { s.take(.comment, to: e) }
            else {
                if b < e, "-*+".contains(s.s[b]), s.at(b + 1) == " " { if b > s.i { s.take(.plain, to: b) }; s.take(.flag, to: b + 1) }
                else { let d = s.run(b) { $0.isASCII && $0.isNumber }; if d > b, s.at(d) == ".", s.at(d + 1) == " " { if b > s.i { s.take(.plain, to: b) }; s.take(.flag, to: d + 1) } }
                while s.i < e {
                    let c = s.s[s.i]
                    if c == "`" { s.take(.string, to: min(e, s.quoted(s.i, "`", escapes: false))) }
                    else if s.starts("**") { let k = s.after("**", from: s.i + 2); if k <= e { s.take(.type, to: k) } else { s.take(.plain, to: min(e, s.i + 2)) } }
                    else if c == "[" { let k = s.run(s.i) { $0 != "]" && !$0.isNewline }; if s.starts("](", at: k) { s.take(.variable, to: min(e, s.after(")", from: k))) } else { s.take(.plain, to: s.i + 1) } }
                    else { s.take(.plain, to: s.i + 1) }
                }
            }
            if !s.done { s.take(.plain, to: s.i + 1) }
        }
    }
    static func diff(_ s: inout Scan) {
        while !s.done {
            let e = s.lineEnd(s.i)
            if e > s.i {
                let kind: CodeToken.Kind = if s.starts("+++ ") || s.starts("--- ") || s.starts("diff ") || s.starts("index ") { .comment } else if s.starts("@@") { .mark } else if s.starts("+") { .added } else if s.starts("-") { .removed } else { .plain }
                s.take(kind, to: e)
            }
            if !s.done { s.take(.plain, to: s.i + 1) }
        }
    }
}
