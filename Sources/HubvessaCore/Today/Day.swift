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
        ((try? h.list("plans/daily"))?.files ?? []).filter { $0.name.wholeMatch(of: /\d{4}-\d{2}-\d{2}\.md/) != nil }.suffix(35).compactMap { f in
            guard let t = h.text(f.path) else { return nil }
            let s = Sheet(t); var d = Day(date: String(f.name.dropLast(3)), path: f.path)
            d.fill(s)
            return d
        }
    }
    /// The standard headings are looked for first and read as always. Only without one is a common other name for it tried.
    mutating func fill(_ s: Sheet) {
        var used = Set<Int>()
        func list(_ standard: String, _ others: [String]) -> [String] {
            if let i = s.place(standard) { used.insert(i); return s.parts[i].items }
            let p = s.places(others).filter { !used.contains($0) }; used.formUnion(p); return p.flatMap { i in ([s.parts[i]] + s.within(i)).flatMap(\.items) }
        }
        if let i = s.place("Plan") ?? s.place("Checklist") {
            used.insert(i); let b = s.parts[i].items, checks = b.compactMap { Self.item($0) }; items = checks.isEmpty ? b.map { Self.item($0, done: false)! } : checks
        } else {
            for (names, done) in Self.lists { for i in s.places(names) where !used.contains(i) { used.insert(i); items += ([s.parts[i]] + s.within(i)).flatMap(\.items).compactMap { Self.item($0, done: done) } } }
        }
        decisions = list("Decisions waiting", ["needs you", "open decisions"]); waiting = list("Waiting on \(HubNames.bot)", ["waiting on the coordinator", "waiting on coordinator"])
        if let i = s.place("Note") ?? s.places(["daily note", "summary"]).first { used.insert(i); note = s.parts[i].text }
        log = list("Log", ["timeline", "activity"]); unread = s.unread(used)
    }
    private static let lists: [([String], Bool)] = [(["today's plan", "todays plan", "tasks", "to do", "todo"], false), (["in progress", "active workstreams"], false), (["next", "up next", "next up"], false), (["completed", "done", "shipped"], true)]
    /// "[x] Text · note". A line without a box is an item only where its heading says whether it is done.
    static func item(_ b: String, done: Bool? = nil) -> PlanItem? {
        let m = b.wholeMatch(of: /\[([ xX])\]\s*(.*)/); guard m != nil || done != nil else { return nil }
        let n = (m.map { String($0.2) } ?? b).components(separatedBy: " · ")
        return PlanItem(text: n.count > 1 ? n.dropLast().joined(separator: " · ") : n[0], note: n.count > 1 ? n.last! : "", done: m.map { $0.1 != " " } ?? done!)
    }
}
