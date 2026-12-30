// The daily checklist: hub/plans/daily/2026-01-31.md on HubMachine. Read only; nothing here can check an item off.
import Foundation

public struct PlanItem: Codable, Equatable, Sendable { public var text, note: String, done: Bool; public init(text: String, note: String, done: Bool) { self.text = text; self.note = note; self.done = done } }
public struct Day: Codable, Equatable, Identifiable, Sendable {
    public var date, path: String, items: [PlanItem] = [], decisions: [String] = [], waiting: [String] = [], note = "", log: [String] = []
    /// Headings of the file that are on none of the lists, so nothing is dropped without a word. Left out when there are none.
    public var unread: [String]?
    public var id: String { date }
    public var done: Int { items.filter(\.done).count }

    static func read(_ h: HubFolder) -> [Day] {
        let listed = ((try? h.list("plans/daily"))?.files ?? []).filter { $0.name.wholeMatch(of: /\d{4}-\d{2}-\d{2}\.md/) != nil }
        // A daily file the list leaves out, such as a link that leads outside the hub, is still named.
        let hidden = h.leftOut("plans/daily").filter { $0.wholeMatch(of: /\d{4}-\d{2}-\d{2}\.md/) != nil }.map { n -> (String, String, Bool) in (n, "plans/daily/" + n, true) }
        return (listed.map { ($0.name, $0.path, false) } + hidden).sorted { $0.0 < $1.0 }.suffix(35).map { name, path, gone in
            var d = Day(date: String(name.dropLast(3)), path: path)
            guard !gone, let t = h.text(path) else { d.unread = ["This file could not be read"]; return d }
            d.fill(Sheet(t))
            if h.badText(path) { d.unread = (d.unread ?? []) + ["This file is not valid UTF-8"] }
            return d
        }
    }
    /// The standard headings are looked for first and read as always. Only without one is a common other name for it tried.
    mutating func fill(_ s: Sheet) {
        var used = Set<Int>()
        /// Every line of the section and of the sections under it, in any bullet style, with a subsection's heading kept as a line.
        func kept(_ i: Int) -> [String] {
            var out = s.parts[i].keptLines
            for q in s.within(i) { if !q.title.isEmpty { out.append(q.title) }; out += q.keptLines }
            return out
        }
        func list(_ standard: String, _ others: [String]) -> [String] {
            if let i = s.place(standard) { used.insert(i); return kept(i) }
            let p = s.places(others).filter { !used.contains($0) }; used.formUnion(p); return p.flatMap { kept($0) }
        }
        if let i = s.place("Plan") ?? s.place("Checklist") {
            used.insert(i); items = Self.kept(s.parts[i], done: nil)
            for q in s.within(i) { if !q.title.isEmpty { items.append(PlanItem(text: q.title, note: "", done: false)) }; items += Self.kept(q, done: nil) }
        } else {
            for (names, done) in Self.lists { for i in s.places(names) where !used.contains(i) { used.insert(i); items += ([s.parts[i]] + Array(s.within(i))).flatMap { Self.kept($0, done: done) } } }
        }
        decisions = list("Decisions waiting", ["needs you", "open decisions"])
        waiting = list("Waiting on \(HubNames.bot)", ["waiting on the coordinator", "waiting on coordinator", "waiting on"])
        if let i = s.place("Note") ?? s.places(["daily note", "summary"]).first { used.insert(i); note = kept(i).joined(separator: " ") }
        log = list("Log", ["timeline", "activity"]); unread = s.unread(used)
        // Text between the title and the first heading is on no list, so it is named.
        if s.parts.contains(where: { $0.level <= 1 && !$0.content.isEmpty }) { unread = (unread ?? []) + ["Text under the title"] }
        if !s.head.isEmpty { unread = (unread ?? []) + ["Front matter"] }
        let usedAll = used.union(used.flatMap { s.within($0).indices })
        if usedAll.contains(where: { s.parts[$0].hasCodeBlock }) { unread = (unread ?? []) + ["Code block"] }
    }
    private static let lists: [([String], Bool)] = [(["today's plan", "todays plan", "tasks", "to do", "todo"], false), (["in progress", "active workstreams"], false), (["next", "up next", "next up"], false), (["completed", "done", "shipped"], true)]
    /// Every line under a plan heading is kept. A checkbox sets done. Any other line is shown as an open item.
    static func kept(_ p: Sheet.Part, done: Bool?) -> [PlanItem] {
        var fence = false
        return p.content.compactMap { line in
            if let f = line.first, f == "\u{60}" || f == "~", line.prefix(while: { $0 == f }).count >= 3 { fence.toggle(); return nil }
            if fence { return nil }
            let b = bullet(line) ?? line
            if let item = item(b) { return item }
            if let item = item(b, done: done ?? false) { return item }
            return nil
        }
    }
    static func bullet(_ line: String) -> String? {
        if let m = line.firstMatch(of: /^(?:[-*+•‣◦–]|\d{1,3}[.)])\s+(.+)$/) { return String(m.1).trimmingCharacters(in: .whitespaces) }
        return nil
    }
    /// "[x] Text · note". A line without a box is an item only where its heading says whether it is done.
    static func item(_ b: String, done: Bool? = nil) -> PlanItem? {
        let m = b.wholeMatch(of: /\[([ xX])\]\s*(.*)/); guard m != nil || done != nil else { return nil }
        let n = (m.map { String($0.2) } ?? b).components(separatedBy: " · ")
        return PlanItem(text: n.count > 1 ? n.dropLast().joined(separator: " · ") : n[0], note: n.count > 1 ? n.last! : "", done: m.map { $0.1 != " " } ?? done!)
    }
}
