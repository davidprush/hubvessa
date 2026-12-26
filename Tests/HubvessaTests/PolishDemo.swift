// A made-up conversation for 1.0.0: a paste block, decisions that stand in different ways, a question, pins and pictures. No real person, Mac or file appears here.
import Foundation
@testable import HubvessaCore

enum PolishDemo {
    static let block = "set -euo pipefail\ncd \"$HOME/Garden\"\nshasum -a 256 -c SHA256SUMS\nopen Planner.dmg"
    static func fill(_ s: MessageStore, day: Date = Demo.day) throws {
        func at(_ h: Int, _ m: Int) -> Double { Calendar.current.date(bySettingHour: h, minute: m, second: 5, of: day)!.timeIntervalSince1970 }
        let clock = s.now; defer { s.now = clock }
        func say(_ from: Side, _ m: Int, _ t: String, to: String? = nil, decision: Bool = false, files: [Attachment] = [], in c: String = "strategist") throws -> Message {
            s.now = { at(10, m) }; return try s.add(Message(thread: c, from: from, name: from == .owner ? Demo.person : "Strategist", body: t, sent: at(10, m), replyTo: to, decision: decision, files: files))
        }
        let plan = try say(.strategist, 2, "The spring sheet is ready to look at.", files: [try RichDemo.file(0, "overview.png", in: s), try RichDemo.file(1, "herb-bed.jpg", in: s)])
        let ask = try say(.strategist, 5, "Shall the raised beds stay cedar?", decision: true)
        _ = try say(.owner, 7, "Yes, cedar.", to: ask.id)
        let go = try say(.owner, 9, "Approved: garden planner 2.1.0 for both demo Macs", decision: true)
        let paste = try say(.strategist, 12, "Here is the block:\n\n```zsh\n\(block)\n```", to: go.id)
        s.now = { at(10, 13) }; try s.markRead(by: .strategist); try s.markRead(by: .owner); try s.flag(plan.id, pinned: true); try s.flag(paste.id, pinned: true)
        for (m, f, t) in [(20, .strategist, "Which path should be paved first?"), (22, .owner, "Keep the trellis by the south wall"), (25, .owner, "Approved: planting list 3f9c2ab71d04"), (28, .owner, "Not approved: moving the pond this year"), (31, .strategist, "Shall the shed be painted green?")] as [(Int, Side, String)] { let d = try say(f, m, t, decision: true, in: "decisions"); if m == 20 { _ = try say(.owner, 21, "The one to the greenhouse.", to: d.id, in: "decisions") } }
    }
}
