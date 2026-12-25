// A made-up conversation with reactions, quoted replies, every receipt and a running activity. No real person, Mac or file appears here.
import Foundation
@testable import HubvessaCore

enum InteractDemo {
    static let detail = "checking the spring planting list against the notes"
    /// Returns the ids of the messages by what they show.
    @discardableResult static func fill(_ s: MessageStore, day: Date = Demo.day, working: Bool = true) throws -> [String: String] {
        func at(_ h: Int, _ m: Int) -> Double { Calendar.current.date(bySettingHour: h, minute: m, second: 5, of: day)!.timeIntervalSince1970 }
        let clock = s.now; defer { s.now = clock }
        func say(_ from: Side, _ m: Int, _ t: String, to: String? = nil, decision: Bool = false) throws -> Message {
            s.now = { at(10, m) }
            return try s.add(Message(thread: "strategist", from: from, name: from == .owner ? Demo.person : "Strategist", body: t, sent: at(10, m), replyTo: to, decision: decision))
        }
        let plan = try say(.strategist, 2, "## Spring plan\n\nThree beds are ready for the **spring planting**:\n\n- Herbs by the kitchen door\n- Roses along the south wall\n- Beans on the new trellis")
        let ask = try say(.owner, 6, "Can the beans move to the sunny corner?", to: plan.id)
        s.now = { at(10, 7) }; try s.markRead(by: .strategist)
        let yes = try say(.strategist, 9, "Yes. The sunny corner gets six hours of light, which is plenty for beans.", to: ask.id)
        try s.react(plan.id, "👍", by: .owner, name: Demo.person); try s.react(plan.id, "❤️", by: .owner, name: Demo.person); try s.react(plan.id, "❤️", by: .strategist, name: "Strategist")
        try s.react(yes.id, "👍", by: .owner, name: Demo.person); try s.react(ask.id, "👍", by: .strategist, name: "Strategist")
        let own = try say(.owner, 12, "The corner by the gate, not the one by the shed.", to: ask.id)
        s.now = { at(10, 13) }; try s.markRead(by: .strategist, ids: [own.id])
        let last = try say(.owner, 15, "Please check the planting list as well.")
        s.now = clock; if working { try s.setActivity("strategist", detail) }
        return ["plan": plan.id, "replied": ask.id, "yes": yes.id, "read": own.id, "sent": last.id]
    }
}
