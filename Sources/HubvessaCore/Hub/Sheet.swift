// Reads the plain Markdown the hub's records are kept in: headings, bullets, "Name: value" lines and tables.
import Foundation

struct Sheet {
    struct Part {
        var level: Int, title: String, lines: [String] = []
        var bullets: [String] { lines.compactMap { l in ["- ", "* "].contains(where: l.hasPrefix) ? String(l.dropFirst(2)).trimmingCharacters(in: .whitespaces) : nil } }
        /// Every content line that is not blank, so a line that is not a bullet is not lost.
        var content: [String] { lines.filter { !$0.isEmpty } }
        /// The rows of a table, without its heading row.
        var rows: [[String]] {
            let t = lines.filter { $0.hasPrefix("|") }.map { l in l.trimmingCharacters(in: CharacterSet(charactersIn: "| ")).replacingOccurrences(of: "\\|", with: "\u{1}").split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\u{1}", with: "|") } }
            return Array(t.filter { !$0.allSatisfy { !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } } }.dropFirst())
        }
        /// The words in a table's heading row, in lower case.
        var columns: [String] { lines.first { $0.hasPrefix("|") }.map { l in l.trimmingCharacters(in: CharacterSet(charactersIn: "| ")).split(separator: "|", omittingEmptySubsequences: false).map { Sheet.plain(String($0)) } } ?? [] }
        /// Finds a column by one of its names. Without one it is where the standard form has it, unless another name is there.
        func column(_ i: Int, _ names: [[String]]) -> Int? {
            let c = columns; if let k = c.firstIndex(where: names[i].contains) { return k }
            return c.indices.contains(i) && names.contains { $0.contains(c[i]) } ? nil : i
        }
        /// List items in any common style: -, *, +, a round bullet, or a number. Read only where the standard - and * are not used.
        var items: [String] {
            lines.compactMap { l in
                if ["- ", "* "].contains(where: l.hasPrefix) { return String(l.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
                return l.firstMatch(of: /^(?:[+•‣◦–]|\d{1,3}[.)])\s+(.+)$/).map { String($0.1).trimmingCharacters(in: .whitespaces) }
            }
        }
        /// Every content line outside code blocks, with any bullet or number taken off, so no line of a list is lost.
        var keptLines: [String] {
            var fence = false
            return content.compactMap { l in
                if let f = l.first, f == "\u{60}" || f == "~", l.prefix(while: { $0 == f }).count >= 3 { fence.toggle(); return nil }
                if fence { return nil }
                if ["- ", "* "].contains(where: l.hasPrefix) { return String(l.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
                return l.firstMatch(of: /^(?:[+•‣◦–]|\d{1,3}[.)])\s+(.+)$/).map { String($0.1).trimmingCharacters(in: .whitespaces) } ?? l
            }
        }
        /// The list items in any bullet style, and nothing else, outside code blocks.
        var keptItems: [String] {
            var fence = false
            return content.compactMap { l in
                if let f = l.first, f == "\u{60}" || f == "~", l.prefix(while: { $0 == f }).count >= 3 { fence.toggle(); return nil }
                if fence { return nil }
                if ["- ", "* "].contains(where: l.hasPrefix) { return String(l.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
                return l.firstMatch(of: /^(?:[+•‣◦–]|\d{1,3}[.)])\s+(.+)$/).map { String($0.1).trimmingCharacters(in: .whitespaces) }
            }
        }
        var hasCodeBlock: Bool { content.contains { l in if let f = l.first, f == "\u{60}" || f == "~" { return l.prefix(while: { $0 == f }).count >= 3 }; return false } }
        var isBlank: Bool { lines.allSatisfy(\.isEmpty) }
        func value(_ name: String) -> String? { lines.first { $0.lowercased().hasPrefix(name.lowercased() + ":") }.map { String($0.dropFirst(name.count + 1)).trimmingCharacters(in: .whitespaces) } }
        var text: String { lines.filter { !$0.isEmpty && !$0.hasPrefix("|") && !$0.hasPrefix("- ") && !$0.hasPrefix("* ") }.joined(separator: " ") }
    }
    var title = "", parts: [Part] = [], head: [String: String] = [:]
    init(_ text: String) {
        var t = text
        if t.hasPrefix("\u{FEFF}") { t.removeFirst() }
        var lines = t.components(separatedBy: .newlines)[...]
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") {
            let body = lines[1..<end]
            let valid = !body.isEmpty && body.allSatisfy { l in
                let trimmed = l.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { return true }
                guard let i = trimmed.firstIndex(of: ":") else { return false }
                let key = trimmed[..<i].trimmingCharacters(in: .whitespaces)
                return key.wholeMatch(of: /[A-Za-z][A-Za-z0-9 _-]*/) != nil
            }
            if valid {
                for l in body { if let i = l.firstIndex(of: ":") { head[l[..<i].trimmingCharacters(in: .whitespaces).lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: CharacterSet(charactersIn: " \"")) } }
                lines = lines[(end + 1)...]
            }
        }
        var now = Part(level: 1, title: ""), fence: Character?
        let raws = Array(lines)
        var skip = false
        for (idx, raw) in raws.enumerated() {
            if skip { skip = false; continue }
            let l = raw.trimmingCharacters(in: .whitespaces), n = l.prefix { $0 == "#" }.count
            // A # inside a block of code is a comment, not a heading.
            if let f = l.first, "`~".contains(f), l.prefix(while: { $0 == f }).count >= 3 { if fence == nil { fence = f } else if fence == f { fence = nil } }
            if fence == nil, (1...6).contains(n), l.dropFirst(n).first == " " {
                parts.append(now); now = Part(level: min(n, 4), title: l.dropFirst(n).trimmingCharacters(in: .whitespaces)); if n == 1, title.isEmpty { title = now.title }
            } else if fence == nil, idx + 1 < raws.count, !l.isEmpty, !l.hasPrefix("-"), !l.hasPrefix("*"), !l.hasPrefix("|"),
                      raws[idx + 1].trimmingCharacters(in: .whitespaces).wholeMatch(of: /={2,}|-{2,}/) != nil {
                let mark = raws[idx + 1].trimmingCharacters(in: .whitespaces)
                let level = mark.hasPrefix("=") ? 1 : 2
                parts.append(now); now = Part(level: level, title: l); if level == 1, title.isEmpty { title = now.title }
                skip = true
            } else { now.lines.append(l) }
        }
        parts.append(now)
    }
    func part(_ name: String) -> Part? { parts.first { $0.level > 1 && $0.title.lowercased().hasPrefix(name.lowercased()) } }
    /// The parts one level below the named one.
    func under(_ name: String) -> [Part] {
        guard let i = parts.firstIndex(where: { $0.level > 1 && $0.title.lowercased().hasPrefix(name.lowercased()) }) else { return [] }
        return Array(parts[(i + 1)...].prefix { $0.level > parts[i].level })
    }
    /// A heading without its case, signs, pictures and closing colon, so "✅ **Completed:**" is "completed".
    static func plain(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "’", with: "'").components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'")).inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }
    /// Which parts have one of these headings. The list of names is fixed; a heading that is not on it is never guessed at.
    func places(_ names: [String]) -> [Int] {
        parts.indices.filter { i in let t = Self.plain(parts[i].title); return parts[i].level > 1 && names.contains { t == $0 || t.hasPrefix($0 + " ") } }
    }
    func within(_ i: Int) -> ArraySlice<Part> { parts[(i + 1)...].prefix { $0.level > parts[i].level } }
    /// Headings with something under them that no list on the page shows.
    func unread(_ used: Set<Int>) -> [String]? {
        let all = used.union(used.flatMap { within($0).indices }), t = parts.indices.filter { parts[$0].level > 1 && !parts[$0].isBlank && !all.contains($0) }.map { parts[$0].title }
        return t.isEmpty ? nil : t
    }
    func place(_ name: String) -> Int? { parts.firstIndex { $0.level > 1 && $0.title.lowercased().hasPrefix(name.lowercased()) } }
}
extension Array where Element == String { func at(_ i: Int) -> String { indices.contains(i) ? self[i] : "" } }
