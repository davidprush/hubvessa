// The daily checklist: hub/plans/daily/2026-01-31.md on HubMachine. Read only; nothing here can check an item off.
import Foundation

public struct PlanItem: Codable, Equatable, Sendable { public var text, note: String, done: Bool; public init(text: String, note: String, done: Bool) { self.text = text; self.note = note; self.done = done } }
public struct Day: Codable, Equatable, Identifiable, Sendable {
    public var date, path: String, items: [PlanItem] = [], decisions: [String] = [], waiting: [String] = [], note = "", log: [String] = []
    public var id: String { date }
    public var done: Int { items.filter(\.done).count }

    static func read(_ h: HubFolder) -> [Day] {
        ((try? h.list("plans/daily"))?.files ?? []).filter { $0.name.wholeMatch(of: /\d{4}-\d{2}-\d{2}\.md/) != nil }.suffix(35).compactMap { f in
            guard let t = h.text(f.path) else { return nil }
            let s = Sheet(t); var d = Day(date: String(f.name.dropLast(3)), path: f.path)
            d.items = (s.part("Plan") ?? s.part("Checklist"))?.bullets.compactMap { b in
                guard let m = b.wholeMatch(of: /\[([ xX])\]\s*(.*)/) else { return nil }
                let n = m.2.components(separatedBy: " · ")
                return PlanItem(text: n.count > 1 ? n.dropLast().joined(separator: " · ") : n[0], note: n.count > 1 ? n.last! : "", done: m.1 != " ")
            } ?? []
            d.decisions = s.part("Decisions waiting")?.bullets ?? []; d.waiting = s.part("Waiting on Strategist")?.bullets ?? []; d.note = s.part("Note")?.text ?? ""; d.log = s.part("Log")?.bullets ?? []
            return d
        }
    }
}
