// Made-up messages for pictures and checks. No real person, Mac or file appears here.
import Foundation

public enum Demo {
    public static let mac = "DEMO-STUDIO", host = "hub.example", person = "Sam", reader = "reuse-map.md"
    /// Fills an empty store with one morning of conversation.
    public static func fill(_ s: MessageStore, day: Date = Date()) throws {
        func at(_ h: Int, _ m: Int) -> Double { Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: day)!.timeIntervalSince1970 }
        let clock = s.now; defer { s.now = clock }
        func say(_ from: Side, _ h: Int, _ m: Int, _ t: String, in thread: String = "strategist", to: String? = nil, cites: [String] = [], files: [Attachment] = [], decision: Bool = false) throws -> Message {
            s.now = { at(h, m) }
            return try s.add(Message(thread: thread, from: from, name: from == .owner ? person : "Strategist", body: t, sent: at(h, m), replyTo: to, decision: decision, cites: cites, files: files))
        }
        let a = try say(.owner, 8, 50, "Morning. Can we look at the garden planner sketches today?"); try s.markRead(by: .strategist)
        _ = try say(.strategist, 8, 52, "Yes. The sketches are drawn in both themes. Nothing is built yet.", to: a.id)
        let b = try say(.owner, 8, 55, "Good. Keep the planting list read-only for now.", decision: true); try s.markRead(by: .strategist)
        _ = try say(.strategist, 8, 56, "Understood. The planting list stays read-only until you say so.", to: b.id, cites: ["Planner § Stages", "Plan note · Demo"])
        let note = Data(("# Reuse map (made-up sample)\n\n" + (1...120).map { "- Part \($0): kept from the sample planner\n" }.joined()).utf8)
        let f = try s.receive(UUID().uuidString, name: reader, offset: 0, data: note, sha256: Checksum.of(note))!
        try s.markRead(by: .owner)
        _ = try say(.strategist, 8, 57, "Here is the reuse map for the tabs.", files: [f])
        _ = try say(.strategist, 8, 58, "The second sheet is ready when you are.")
        let c = try say(.owner, 9, 1, "Thanks. I will read it after lunch."); try s.markRead(by: .strategist, ids: [c.id])
        _ = try say(.owner, 9, 4, "One more thing: please keep the notes short.")
        let d = try say(.owner, 8, 30, "Cedar for the beds.", in: "decisions", decision: true)
        let e = try say(.owner, 8, 10, "Sketches, then seeds.", in: "daily-plan"); try s.markRead(by: .strategist, ids: [d.id, e.id])
        try s.flag(d.id, pinned: true); try s.flag(e.id, pinned: true)
    }
}
