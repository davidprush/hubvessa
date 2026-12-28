// 2.0.0 in the window: the bots beside the messages, question cards, and the list for @ and /.
import XCTest
import SwiftUI
@testable import HubvessaCore
@testable import HubvessaUI

extension WindowTests {
    func testBotsAndQuestionsBesideTheMessages() async throws {
        let m = try await staffed(); m.tab = .messages; let q = try XCTUnwrap(m.snap.messages.last { $0.questions != nil })
        for (l, n) in Self.looks { m.setLook(l); m.typed = ""; for (s, z) in Self.sizes { try await drawn(m, "messages-question-\(n)-\(s)", z) }
            m.typed = "@"; XCTAssertGreaterThan(m.hints.count, 3); try await drawn(m, "messages-at-\(n)", Self.sizes[2].1); m.typed = "/"; m.readyHints(); for _ in 0..<40 where m.hints.isEmpty { try await Task.sleep(for: .milliseconds(25)) }; XCTAssertFalse(m.hints.isEmpty); try await drawn(m, "messages-slash-\(n)", Self.sizes[2].1) }
        m.typed = "@fo"; XCTAssertEqual(m.hints.map(\.name), ["Forge"]); XCTAssertTrue(m.takeHint()); XCTAssertEqual(m.typed, "@Forge "); XCTAssertTrue(m.hints.isEmpty); m.typed = ""
        m.pick(q, 0, "This month"); XCTAssertFalse(m.isAnswered(q)); m.pick(q, 0, "The whole year"); XCTAssertEqual(m.pickList(q)[0].labels, ["The whole year"], "one choice only"); m.pick(q, 1, "Kitchen"); m.pick(q, 1, "Shed"); XCTAssertTrue(m.isAnswered(q)); m.setLook(.dark); try await drawn(m, "messages-picked-dark", Self.sizes[0].1)
        m.sendAnswer(q); for _ in 0..<60 where m.answer(to: q) == nil { try await Task.sleep(for: .milliseconds(25)) }; let a = try XCTUnwrap(m.answer(to: q)); XCTAssertTrue(a.body.contains("The whole year") && a.body.contains("Kitchen, Shed"), a.body); XCTAssertEqual(a.replyTo, q.id); try await drawn(m, "messages-answered-dark", Self.sizes[0].1)
    }
}
