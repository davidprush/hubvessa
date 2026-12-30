// Reads a message body as Markdown, one line at a time. No web view, no package, and nothing is fetched.
import Foundation

public enum Markdown {
    /// Quotes inside quotes stop being read as quotes below this level.
    static let deepest = 6

    public static func parse(_ body: String) -> MarkdownDocument {
        let lines = body.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        return MarkdownDocument(blocks(lines, level: 0))
    }

    private static func blocks(_ lines: [String], level: Int) -> [MarkdownBlock] {
        var out: [MarkdownBlock] = [], i = 0
        while i < lines.count {
            let line = lines[i]
            if blank(line) { i += 1; continue }
            if let f = fence(line) { out.append(.code(readCode(lines, &i, f))); continue }
            if let h = heading(line) { out.append(.heading(h.0, inline(h.1))); i += 1; continue }
            if isRule(line) { out.append(.rule); i += 1; continue }
            if level < deepest, quoted(line) != nil {
                var inner: [String] = []
                while i < lines.count, let q = quoted(lines[i]) { inner.append(q); i += 1 }
                out.append(.quote(blocks(inner, level: level + 1))); continue
            }
            if let t = readTable(lines, &i) { out.append(.table(t)); continue }
            if item(line) != nil { out.append(.list(readList(lines, &i))); continue }
            var text = [line]; i += 1
            while i < lines.count, !blank(lines[i]), !interrupts(lines, i, level) { text.append(lines[i]); i += 1 }
            out.append(.paragraph(inline(text.joined(separator: "\n"))))
        }
        return out
    }
    private static func interrupts(_ lines: [String], _ i: Int, _ level: Int) -> Bool {
        let l = lines[i]
        if fence(l) != nil || heading(l) != nil || isRule(l) || (level < deepest && quoted(l) != nil) || isTable(lines, i) { return true }
        // "2026. was a good year" in the middle of a paragraph is not a list. A list that starts at 1 is.
        guard let it = item(l) else { return false }
        if case .number(let n) = it.marker { return n == 1 }
        return true
    }

    // MARK: Lines

    private static func blank(_ l: String) -> Bool { l.allSatisfy(\.isWhitespace) }
    private static func indent(_ l: String) -> Int { var n = 0; for c in l { if c == " " { n += 1 } else if c == "\t" { n += 4 } else { break } }; return n }
    private static func heading(_ l: String) -> (Int, String)? {
        guard indent(l) < 4 else { return nil }
        let t = l.trimmingCharacters(in: .whitespaces), n = t.prefix { $0 == "#" }.count
        guard (1...6).contains(n) else { return nil }
        let rest = t.dropFirst(n)
        guard rest.first == " " || rest.first == "\t" else { return nil }
        var s = rest.trimmingCharacters(in: .whitespaces)
        // A closing row of # is part of the mark, not of the title.
        if let r = s.range(of: "(^|\\s)#+$", options: .regularExpression) { s = String(s[..<r.lowerBound]) }
        return s.isEmpty ? nil : (n, s)
    }
    private static func isRule(_ l: String) -> Bool {
        let t = l.filter { !$0.isWhitespace }
        guard t.count >= 3, let f = t.first, "-*_".contains(f), indent(l) < 4 else { return false }
        return t.allSatisfy { $0 == f }
    }
    private static func quoted(_ l: String) -> String? {
        guard indent(l) < 4 else { return nil }
        let t = l.drop { $0 == " " }
        guard t.first == ">" else { return nil }
        let r = t.dropFirst()
        return String(r.first == " " ? r.dropFirst() : r)
    }

    // MARK: Code

    private struct Fence { var mark: Character, count: Int, indent: Int, info: String }
    private static func fence(_ l: String) -> Fence? {
        let t = l.trimmingCharacters(in: .whitespaces)
        guard let c = t.first, c == "`" || c == "~" else { return nil }
        let n = t.prefix { $0 == c }.count, info = t.dropFirst(n).trimmingCharacters(in: .whitespaces)
        guard n >= 3, c == "~" || !info.contains("`") else { return nil }
        return Fence(mark: c, count: n, indent: indent(l), info: info)
    }
    private static func readCode(_ lines: [String], _ i: inout Int, _ f: Fence) -> CodeBlock {
        var code: [String] = []; i += 1
        while i < lines.count {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            if t.count >= f.count, t.allSatisfy({ $0 == f.mark }) { i += 1; break }
            // Only the fence's own indent is taken off, so the code keeps its shape.
            var l = Substring(lines[i]), n = f.indent
            while n > 0, l.first == " " { l = l.dropFirst(); n -= 1 }
            code.append(String(l)); i += 1
        }
        let text = code.joined(separator: "\n")
        return CodeBlock(CodeLanguage(info: f.info, code: text), text)
    }

    // MARK: Lists

    private struct Item { var indent: Int, marker: ListItem.Marker, text: String }
    private static func item(_ l: String) -> Item? {
        let t = l.drop { $0 == " " || $0 == "\t" }
        guard let c = t.first else { return nil }
        if "-*+".contains(c) {
            let r = t.dropFirst()
            guard r.first == " " || r.first == "\t" else { return nil }
            let s = r.trimmingCharacters(in: .whitespaces)
            guard !s.isEmpty else { return nil }
            for (m, done) in [("[ ]", false), ("[x]", true), ("[X]", true)] where s.hasPrefix(m + " ") { return Item(indent: indent(l), marker: .task(done), text: String(s.dropFirst(4))) }
            return Item(indent: indent(l), marker: .bullet, text: s)
        }
        let d = t.prefix { $0.isASCII && $0.isNumber }, r = t.dropFirst(d.count)
        guard (1...9).contains(d.count), let n = Int(d), r.first == "." || r.first == ")", r.dropFirst().first == " " else { return nil }
        let s = r.dropFirst(2).trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? nil : Item(indent: indent(l), marker: .number(n), text: s)
    }
    private static func readList(_ lines: [String], _ i: inout Int) -> [ListItem] {
        var found: [(Int, ListItem.Marker, String)] = [], indents: [Int] = [], next: [Int: Int] = [:]
        while i < lines.count {
            let l = lines[i]
            if blank(l) { // one blank line between items does not end the list
                var j = i + 1; while j < lines.count, blank(lines[j]) { j += 1 }
                guard j < lines.count, item(lines[j]) != nil, !isRule(lines[j]) else { break }
                i = j; continue
            }
            if isRule(l) || fence(l) != nil { break }
            if let it = item(l) {
                while let last = indents.last, it.indent < last { indents.removeLast() }
                if indents.isEmpty || it.indent > indents.last! + 1 { indents.append(it.indent) }
                let depth = min(indents.count - 1, 5); var mark = it.marker
                for k in next.keys where k > depth { next[k] = nil }
                if case .number(let n) = mark { let v = next[depth] ?? n; mark = .number(v); next[depth] = v + 1 } else { next[depth] = nil }
                found.append((depth, mark, it.text)); i += 1
            } else if indent(l) >= 2, !found.isEmpty { found[found.count - 1].2 += "\n" + l.trimmingCharacters(in: .whitespaces); i += 1 }
            else { break }
        }
        return found.map { ListItem(depth: $0.0, marker: $0.1, text: inline($0.2)) }
    }

    // MARK: Tables

    /// Splits at each | that is not escaped and not inside a code span.
    static func cells(_ l: String) -> [String] {
        var out: [String] = [], now = "", code = false, skip = false
        for c in l.trimmingCharacters(in: .whitespaces) {
            if skip { if c != "|" { now.append("\\") }; now.append(c); skip = false; continue }
            if c == "\\" { skip = true; continue }
            if c == "`" { code.toggle() }
            if c == "|", !code { out.append(now); now = "" } else { now.append(c) }
        }
        if skip { now.append("\\") }
        out.append(now)
        if out.first?.allSatisfy(\.isWhitespace) == true { out.removeFirst() }
        if out.last?.allSatisfy(\.isWhitespace) == true { out.removeLast() }
        return out.map { $0.trimmingCharacters(in: .whitespaces) }
    }
    private static func aligns(_ l: String) -> [MarkdownTable.Align]? {
        guard l.contains("-"), l.allSatisfy({ "|-: \t".contains($0) }) else { return nil }
        var a: [MarkdownTable.Align] = []
        for c in cells(l) {
            guard c.contains("-"), c.drop(while: { $0 == ":" }).allSatisfy({ $0 == "-" || $0 == ":" }) else { return nil }
            a.append(c.hasPrefix(":") && c.hasSuffix(":") ? .center : c.hasSuffix(":") ? .right : .left)
        }
        return a.isEmpty ? nil : a
    }
    private static func isTable(_ lines: [String], _ i: Int) -> Bool {
        guard i + 1 < lines.count, lines[i].contains("|"), lines[i + 1].contains("|"), let a = aligns(lines[i + 1]) else { return false }
        return cells(lines[i]).count == a.count
    }
    private static func readTable(_ lines: [String], _ i: inout Int) -> MarkdownTable? {
        guard isTable(lines, i), let a = aligns(lines[i + 1]) else { return nil }
        var t = MarkdownTable(header: cells(lines[i]).map(inline), align: a, rows: []); i += 2
        while i < lines.count, !blank(lines[i]), lines[i].contains("|"), fence(lines[i]) == nil {
            var r = Array(cells(lines[i]).prefix(a.count)); while r.count < a.count { r.append("") }
            t.rows.append(r.map(inline)); i += 1
        }
        return t
    }

    // MARK: Inside a line

    /// Bold, italic, strikethrough, code and links. Foundation reads them; anything it does not know stays as typed.
    public static func inline(_ s: String) -> [Inline] {
        guard s.contains(where: { "*_~`[<\\&!".contains($0) }) else { return linked([Inline(s)]) }
        guard let a = try? AttributedString(markdown: s, options: .init(allowsExtendedAttributes: false, interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)), !a.characters.isEmpty || s.isEmpty else { return linked([Inline(s)]) }
        var out: [Inline] = []
        for r in a.runs {
            let k = r.inlinePresentationIntent ?? []
            var n = Inline(String(a[r.range].characters), bold: k.contains(.stronglyEmphasized), italic: k.contains(.emphasized), strike: k.contains(.strikethrough), code: k.contains(.code), link: r.link.flatMap(safe))
            if let l = out.last { let t = n.text; n.text = l.text; if n == l { out[out.count - 1].text += t; continue }; n.text = t }
            out.append(n)
        }
        return linked(out)
    }
    /// Only web and mail addresses, and valid navigation links inside Hubvessa, can be clicked.
    public static func safe(_ u: URL) -> URL? {
        let s = u.scheme?.lowercased() ?? ""
        if s == "hubvessa" { return DeepLink.parse(u) == nil ? nil : u }
        return ["http", "https", "mailto"].contains(s) ? u : nil
    }
    /// Web addresses written out in full become links too.
    private static func linked(_ runs: [Inline]) -> [Inline] {
        runs.flatMap { r -> [Inline] in
            guard !r.code, r.link == nil, r.text.contains("://") else { return [r] }
            var out: [Inline] = [], rest = Substring(r.text)
            while let f = rest.range(of: "(?:https?|hubvessa)://[^\\s<>\"'`|\\])]+", options: [.regularExpression, .caseInsensitive]) {
                var end = f.upperBound; while end > f.lowerBound, ".,;:!?*_".contains(rest[rest.index(before: end)]) { end = rest.index(before: end) }
                if f.lowerBound > rest.startIndex { var p = r; p.text = String(rest[..<f.lowerBound]); out.append(p) }
                var l = r; l.text = String(rest[f.lowerBound..<end]); l.link = URL(string: l.text).flatMap(safe); out.append(l)
                rest = rest[end...]
            }
            if !rest.isEmpty { var p = r; p.text = String(rest); out.append(p) }
            return out
        }
    }
}
