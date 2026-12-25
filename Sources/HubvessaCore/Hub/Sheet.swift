// Reads the plain Markdown the hub's records are kept in: headings, bullets, "Name: value" lines and tables.
import Foundation

struct Sheet {
    struct Part {
        var level: Int, title: String, lines: [String] = []
        var bullets: [String] { lines.compactMap { l in ["- ", "* "].contains(where: l.hasPrefix) ? String(l.dropFirst(2)).trimmingCharacters(in: .whitespaces) : nil } }
        /// The rows of a table, without its heading row.
        var rows: [[String]] {
            let t = lines.filter { $0.hasPrefix("|") }.map { l in l.trimmingCharacters(in: CharacterSet(charactersIn: "| ")).replacingOccurrences(of: "\\|", with: "\u{1}").split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\u{1}", with: "|") } }
            return Array(t.filter { !$0.allSatisfy { !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } } }.dropFirst())
        }
        func value(_ name: String) -> String? { lines.first { $0.lowercased().hasPrefix(name.lowercased() + ":") }.map { String($0.dropFirst(name.count + 1)).trimmingCharacters(in: .whitespaces) } }
        var text: String { lines.filter { !$0.isEmpty && !$0.hasPrefix("|") && !$0.hasPrefix("- ") && !$0.hasPrefix("* ") }.joined(separator: " ") }
    }
    var title = "", parts: [Part] = [], head: [String: String] = [:]
    init(_ t: String) {
        var lines = t.components(separatedBy: .newlines)[...]
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") {
            for l in lines[1..<end] { if let i = l.firstIndex(of: ":") { head[l[..<i].trimmingCharacters(in: .whitespaces).lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: CharacterSet(charactersIn: " \"")) } }
            lines = lines[(end + 1)...]
        }
        var now = Part(level: 1, title: "")
        for raw in lines {
            let l = raw.trimmingCharacters(in: .whitespaces), n = l.prefix { $0 == "#" }.count
            if (1...4).contains(n), l.dropFirst(n).first == " " {
                parts.append(now); now = Part(level: n, title: l.dropFirst(n).trimmingCharacters(in: .whitespaces)); if n == 1, title.isEmpty { title = now.title }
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
}
extension Array where Element == String { func at(_ i: Int) -> String { indices.contains(i) ? self[i] : "" } }
