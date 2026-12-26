// The pages of an export that people read: one Markdown file for each conversation, INDEX.md and index.html.
import Foundation

struct LibraryPages {
    let now: Date
    private let day = LibraryPages.format("EEEE, MMMM d, yyyy"), time = LibraryPages.format("h:mm a"), exact = LibraryPages.format("yyyy-MM-dd HH:mm:ss ZZZZZ")
    init(now: Date) { self.now = now }
    private static func format(_ f: String) -> DateFormatter { let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.dateFormat = f; return d }
    private func at(_ f: DateFormatter, _ t: Double) -> String { f.string(from: Date(timeIntervalSince1970: t)) }
    static func link(_ p: String) -> String { p.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/")) ?? p }
    static func size(_ n: Int) -> String { n < 1024 ? "\(n) B" : n < 1 << 20 ? "\((n + 512) / 1024) KB" : String(format: "%.1f MB", Double(n) / 1_048_576) }
    private static func plain(_ s: String) -> String { s.replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]") }
    /// Code that was never closed would swallow the messages after it.
    static func closed(_ body: String) -> String {
        var open: String?
        for l in body.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let t = l.drop { $0 == " " }; guard let c = t.first, c == "`" || c == "~" else { continue }
            let run = String(t.prefix { $0 == c }); guard run.count >= 3 else { continue }
            if let o = open { if o.first == c, run.count >= o.count, t.dropFirst(run.count).allSatisfy(\.isWhitespace) { open = nil } } else { open = run }
        }
        return open.map { body + "\n" + $0 } ?? body
    }

    /// files says where each attachment is in the export. One that is not there is named without a link.
    func thread(_ c: Conversation, _ messages: [Message], files: [String: String]) -> String {
        var out = "# \(c.title)\n\n\(messages.count) message\(messages.count == 1 ? "" : "s"), exported \(exact.string(from: now)).\n", last = ""
        for m in messages {
            let d = at(day, m.sent); if d != last { out += "\n## \(d)\n"; last = d }
            out += "\n### \(m.name), \(at(time, m.sent))\n\n"
            if let q = m.quote { out += "> Replying to \(q.name): \(q.text)\n\n" }
            if !m.body.isEmpty { out += Self.closed(m.body) + "\n\n" }
            for f in m.files {
                let label = Self.plain(f.name)
                out += files[f.id].map { p in let u = "../" + Self.link(p); return "\(f.isPicture ? "!" : "")[\(label)](\(u))\(f.isPicture ? "" : " (\(Self.size(f.size)))")\n\n" } ?? "Attachment \(label) (\(Self.size(f.size))), not in this export\n\n"
            }
            if m.decision { let r = DecisionReceipt(m); out += "**Decision receipt:** \(r.status.title.lowercased()), \(r.verb) \(at(exact, r.at))\(r.refs.isEmpty ? "" : ", " + r.refs.joined(separator: ", "))\n\n" }
            var facts = ["sent \(at(exact, m.sent))"]
            for (n, t) in [("stored", m.stored), ("read", m.read), ("replied", m.replied)] { if let t { facts.append("\(n) \(at(exact, t))") } }
            if m.pinned { facts.append("pinned") }
            if !m.cites.isEmpty { facts.append("cites " + m.cites.joined(separator: ", ")) }
            if let r = m.reactions { facts.append("reactions " + r.map { "\($0.emoji) \($0.name)" }.joined(separator: ", ")) }
            out += "<sub>\(facts.joined(separator: " · ")) · id \(m.id.prefix(8))</sub>\n"
        }
        return out
    }
    struct Entry { var title: String, path: String, note: String }
    /// The pages an index points to, by heading. Attachments are reached from their messages.
    static func entries(_ files: [LibraryFile], threads: [LibraryManifest.Thread]) -> [(String, [Entry])] {
        var out: [(String, [Entry])] = []
        func add(_ h: String, _ e: [Entry]) { if !e.isEmpty { out.append((h, e)) } }
        let have = Dictionary(files.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        add("Conversations", threads.compactMap { t in have["messages/\(t.id).md"].map { Entry(title: t.title, path: $0.path, note: "\(t.messages) messages") } })
        for (h, top) in [("Plans", ["plans/"]), ("Roadmap", ["roadmap/"]), ("Projects", ["projects/"]), ("History", ["history/"]), ("Rules", ["rules/"]), ("Skills", ["skills/"]), ("Scripts", ["scripts/"]), ("Data", ["messages/messages.json", "messages/messages.sqlite"])] {
            add(h, files.filter { f in top.contains { f.path.hasPrefix($0) } }.map { f in
                let skill = f.path.hasPrefix("skills/") && f.path.hasSuffix("/SKILL.md")
                return Entry(title: skill ? String(f.path.split(separator: "/").dropFirst().dropLast().joined(separator: "/")) : String(f.path[(f.path.index(after: f.path.firstIndex(of: "/")!))...]), path: f.path, note: size(f.size))
            })
        }
        let a = files.filter { $0.path.hasPrefix("attachments/") }
        if !a.isEmpty { add("Attachments", a.map { Entry(title: String($0.path.dropFirst("attachments/".count)), path: $0.path, note: size($0.size)) }) }
        return out
    }
    static let verify = "To check every file, open Terminal in this folder and run: shasum -a 256 -c \(LibrarySums.name)"
    func index(_ e: [(String, [Entry])], count: Int, bytes: Int, leftOut: [String]) -> String {
        var out = "# Hubvessa Library\n\nExported \(exact.string(from: now)) by Hubvessa \(HelperVersion.current). \(count) files, \(Self.size(bytes)). Everything here can be read without Hubvessa and without a connection.\n\n\(Self.verify)\n"
        for (h, l) in e { out += "\n## \(h)\n\n" + l.map { "- [\(Self.plain($0.title))](\(Self.link($0.path))), \($0.note)\n" }.joined() }
        if !leftOut.isEmpty { out += "\n## Left out\n\n" + leftOut.map { "- \($0)\n" }.joined() }
        return out
    }
    static func html(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;") }
    /// The same index for a browser. It has no scripts and loads nothing.
    func page(_ e: [(String, [Entry])], count: Int, bytes: Int, leftOut: [String]) -> String {
        let h = Self.html
        var out = """
            <!doctype html>
            <html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Hubvessa Library</title>
            <style>:root{color-scheme:light dark}body{font:15px/1.5 -apple-system,sans-serif;max-width:46rem;margin:2.5rem auto;padding:0 1rem}h2{font-size:1.05rem;margin-top:1.8rem}li{margin:.2rem 0}small{opacity:.7}</style></head><body>
            <h1>Hubvessa Library</h1>
            <p>Exported \(h(exact.string(from: now))) by Hubvessa \(HelperVersion.current). \(count) files, \(Self.size(bytes)).</p><p><small>\(h(Self.verify))</small></p>

            """
        for (t, l) in e { out += "<h2>\(h(t))</h2><ul>\n" + l.map { "<li><a href=\"\(Self.link($0.path))\">\(h($0.title))</a> <small>\(h($0.note))</small></li>\n" }.joined() + "</ul>\n" }
        if !leftOut.isEmpty { out += "<h2>Left out</h2><ul>\n" + leftOut.map { "<li>\(h($0))</li>\n" }.joined() + "</ul>\n" }
        return out + "</body></html>\n"
    }
}
