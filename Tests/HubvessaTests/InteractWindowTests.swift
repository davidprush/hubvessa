// 0.7.0 in the window: reactions, the action bar, quoted replies, receipts and the activity line, drawn and used.
// Set HUBVESSA_RETINA to a folder to keep the two-times pictures drawn here.
import XCTest
import SwiftUI
@testable import HubvessaCore
@testable import HubvessaUI

extension WindowTests {
    func interactive(working: Bool = true) async throws -> (AppModel, [String: String]) {
        let m = try model(), id = try InteractDemo.fill(hub, working: working); link = Switch(hub, service: Service(hub, wake: { .on })); m.hub = link; m.clock = { Demo.day }; m.tab = .messages; await m.refresh(); return (m, id)
    }
    func until(_ why: String, _ v: NSView? = nil, line: UInt = #line, _ done: @escaping () -> Bool) async throws { for _ in 0..<80 { if done() { return }; try await Task.sleep(for: .milliseconds(50)); v?.layoutSubtreeIfNeeded() }; XCTFail(why, line: line) }
    /// SwiftUI names its parts only while something like VoiceOver is listening.
    func listen(_ on: Bool) { NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: on as NSNumber, with: "AXEnhancedUserInterface") }
    /// Everything VoiceOver would find: its label, or the text it holds.
    func spoken(_ o: NSObject, _ depth: Int = 0) -> [(String, NSObject)] {
        guard depth < 60 else { return [] }
        let t = o.value(forKey: "accessibilityLabel") as? String ?? o.value(forKey: "accessibilityValue") as? String
        return (t.map { [($0, o)] } ?? []) + ((o.value(forKey: "accessibilityChildren") as? [Any]) ?? []).compactMap { $0 as? NSObject }.flatMap { spoken($0, depth + 1) }
    }
    func press(_ label: String, in v: NSView, last: Bool = false, line: UInt = #line) throws {
        let all = spoken(v).filter { $0.0 == label }; let o = try XCTUnwrap(last ? all.last : all.first, "no \(label)", line: line).1
        XCTAssertEqual(o.value(forKey: "accessibilityPerformPress") as? Bool, true, label, line: line)
    }

    // MARK: Drawn

    func testReactionsRepliesReceiptsAndActivityInEveryTheme() async throws {
        let (m, id) = try await interactive(); m.acting = id["yes"]; m.reply(to: m.snap.messages.first { $0.id == id["plan"] }!); m.acting = id["yes"]; m.typed = "Roses first, please."
        for (look, theme) in Self.looks { for (n, s) in [("", CGSize(width: 1400, height: 960)), ("-default", Self.sizes[0].1), ("-smallest", Self.sizes[2].1)] {
            m.setLook(look); let (win, v) = try await opened(m, s); defer { win.orderOut(nil); win.contentView = nil }
            try await settle(v); let r = bitmap(v); check(bitmap(v, 1.5), "interact-\(theme)\(n)", m.palette); try keep(r, "interact-\(theme)\(n)")
            XCTAssertEqual(squares(r, m.palette), [], theme); XCTAssertEqual(v.fittingSize, s); XCTAssertEqual(Fits.spills, [], "\(theme)\(n)"); XCTAssertLessThan(try below(v), 3, "\(theme)\(n) stays at the newest message")
        } }
    }
    /// The bar on one's own message, the other receipts, and no reply being written.
    func testTheActionBarOnOnesOwnMessage() async throws {
        let (m, id) = try await interactive(); m.acting = id["read"]; m.typed = ""
        for (look, theme) in Self.looks { m.setLook(look); let (win, v) = try await opened(m, Self.sizes[2].1); defer { win.orderOut(nil); win.contentView = nil }; try await settle(v); let r = bitmap(v); try keep(r, "own-actions-\(theme)"); XCTAssertEqual(squares(r, m.palette), []); XCTAssertEqual(Fits.spills, []) }
    }
    /// Long names, long quotes and a long activity still fit the smallest window.
    func testLongWordsStayInsideTheConversation() async throws {
        let m = try model(); m.prefs.name = "Alexandria Featherstonehaugh"; let a = try hub.add(Message(thread: HubNames.key, from: .bot, name: HubNames.bot, body: String(repeating: "A long first line about the garden ", count: 20)))
        var b = Message(thread: HubNames.key, from: .owner, name: m.me, body: "Short", replyTo: a.id, decision: true); b.sent = a.sent; let own = try hub.add(b); for e in Reaction.all { try hub.react(own.id, e, by: .owner, name: m.me); try hub.react(own.id, e, by: .bot, name: HubNames.bot) }
        try hub.markRead(by: .bot); try hub.setActivity(HubNames.key, String(repeating: "looking through every bed ", count: 12)); await m.refresh(); m.acting = own.id; m.reply(to: m.shown[0]); m.acting = own.id
        for (look, theme) in Self.looks { m.setLook(look); let (win, v) = try await opened(m, Self.sizes[2].1); defer { win.orderOut(nil); win.contentView = nil }; try await settle(v); XCTAssertEqual(v.fittingSize, Self.sizes[2].1); XCTAssertEqual(Fits.spills, []); let r = bitmap(v); try keep(r, "long-\(theme)")
            let d = try XCTUnwrap(scroller(v)); XCTAssertLessThanOrEqual(d.documentView!.frame.width, d.contentView.bounds.width + 0.5, "nothing is wider than the conversation") }
    }

    // MARK: Used

    func testPillsAndTheBarReactAndTakeBack() async throws {
        let (m, id) = try await interactive(); let yes = id["yes"]!, (win, v) = try await opened(m, Self.sizes[0].1); defer { win.orderOut(nil); win.contentView = nil }
        listen(true); defer { listen(false) }; try await settle(v)
        func now() -> [ReactionCount] { ReactionCount.of(m.snap.messages.first { $0.id == yes }!) }
        XCTAssertEqual(now(), [ReactionCount(emoji: "👍", count: 1, mine: true, names: ["Sam"])]); XCTAssertFalse(spoken(v).contains { $0.0 == "Reply" }, "the bar waits for the pointer or a click")
        m.acting = yes; try await settle(v); try press("React with ❤️", in: v); try await until("added", v) { now().map(\.emoji) == ["👍", "❤️"] }; XCTAssertTrue(try hub.find(yes)!.reacted(.owner, "❤️"))
        try await settle(v); try press("Take back 👍", in: v); try await until("taken back", v) { now().map(\.emoji) == ["❤️"] }
        // the Coordinator's thumb on the first question becomes two with mine, and one again.
        let ask = id["replied"]!; func thumbs() -> ReactionCount? { ReactionCount.of(m.snap.messages.first { $0.id == ask }!).first }
        XCTAssertEqual(thumbs()?.mine, false); m.react(m.snap.messages.first { $0.id == ask }!, "👍"); try await until("two", v) { thumbs()?.count == 2 && thumbs()?.mine == true }; XCTAssertEqual(thumbs()?.help, "\(HubNames.bot) and Sam reacted with 👍")
        m.react(m.snap.messages.first { $0.id == ask }!, "👍"); try await until("one", v) { thumbs()?.count == 1 && thumbs()?.mine == false }
        link.on = false; m.react(m.snap.messages[0], "👎"); try await until("said why") { m.problem != nil }; XCTAssertFalse(try hub.find(id["plan"]!)!.reacted(.owner, "👎"))
    }
    func testThePointerShowsTheBar() async throws {
        let (m, _) = try await interactive(working: false); let (win, v) = try await opened(m, Self.sizes[0].1); defer { win.orderOut(nil); win.contentView = nil }
        listen(true); defer { listen(false) }; try await settle(v); let before = bitmap(v, 1).tiffRepresentation
        var inside = false
        func move(_ x: CGFloat) async throws {
            let at = CGPoint(x: x, y: 360), now = ProcessInfo.processInfo.systemUptime, e = NSEvent.mouseEvent(with: .mouseMoved, location: at, modifierFlags: [], timestamp: now, windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
            for a in v.trackingAreas { guard let o = a.owner as? NSResponder else { continue }; if !inside { o.mouseEntered(with: NSEvent.enterExitEvent(with: .mouseEntered, location: at, modifierFlags: [], timestamp: now, windowNumber: win.windowNumber, context: nil, eventNumber: 0, trackingNumber: Int(bitPattern: Unmanaged.passUnretained(a).toOpaque()), userData: nil)!) }; o.mouseMoved(with: e) }; inside = true
            try await settle(v, 5)
        }
        let h = try below(v); try await move(500); XCTAssertEqual(spoken(v).filter { $0.0 == "Reply" }.count, 1, "one message at a time"); XCTAssertNotEqual(bitmap(v, 1).tiffRepresentation, before); XCTAssertEqual(try below(v), h, "nothing moves")
        try await move(120); try await until("it goes with the pointer", v) { self.spoken(v).filter { $0.0 == "Reply" }.isEmpty }
    }
    func testReplyingFromTheBarToTheStore() async throws {
        let (m, id) = try await interactive(); let (win, v) = try await opened(m, Self.sizes[0].1); defer { win.orderOut(nil); win.contentView = nil }
        listen(true); defer { listen(false) }; m.acting = id["plan"]; try await settle(v); try press("Reply", in: v); XCTAssertEqual(m.draft.replyTo, id["plan"]); XCTAssertEqual(m.draft.quote?.text, "Spring plan"); XCTAssertFalse(m.canSend, "a quote alone is not a message"); XCTAssertNil(m.acting)
        try await settle(v); try press("Cancel reply", in: v); XCTAssertNil(m.draft.replyTo); XCTAssertNil(m.drafts.by[HubNames.key], "nothing is left behind")
        // Escape, while typing: the words stay.
        m.reply(to: m.shown[0]); m.typed = "Roses first"; try await settle(v, 12); XCTAssertTrue(win.firstResponder is NSTextView, "Reply puts the cursor in the composer")
        let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
        if !win.performKeyEquivalent(with: esc) { win.sendEvent(esc) }; try await settle(v); XCTAssertNil(m.draft.replyTo); XCTAssertEqual(m.typed, "Roses first")
        // It survives quitting, and goes out with the message.
        m.reply(to: m.shown[0]); m.saveDrafts(); let later = try model(); later.hub = link; await later.refresh(); XCTAssertEqual(later.draft.replyTo, id["plan"]); XCTAssertEqual(later.draft.quote?.name, HubNames.bot); XCTAssertEqual(later.typed, "Roses first")
        await later.deliver(); XCTAssertNil(later.problem); let kept = try XCTUnwrap(later.shown.last); XCTAssertEqual(kept.replyTo, id["plan"]); XCTAssertEqual(kept.quote?.text, "Spring plan"); XCTAssertNil(later.draft.replyTo); XCTAssertEqual(try hub.find(id["plan"]!)?.delivery, .replied)
        later.reply(to: kept); later.typed = "I mean the red ones"; await later.deliver(); XCTAssertNil(later.problem); XCTAssertEqual(later.shown.last?.quote?.from, .owner); XCTAssertEqual(try hub.find(kept.id)?.delivery, .stored)
        link.on = false; later.reply(to: kept); later.typed = "offline"; await later.deliver(); XCTAssertEqual(later.outbox.items.first?.draft.replyTo, kept.id, "a message that waits keeps its reply"); XCTAssertEqual(later.shown.last?.quote?.text, kept.body)
    }
    func testAQuoteLeadsToItsOriginalEvenWhenItIsOld() async throws {
        let m = try model(); let first = try hub.add(message("The very first note")); for i in 0..<330 { try hub.add(message("Note \(i)", i % 2 == 0 ? .owner : .bot)) }; try hub.add(message("About that", .bot, to: first.id)); await m.refresh()
        XCTAssertFalse(m.snap.messages.contains { $0.id == first.id }); XCTAssertEqual(m.quote(of: m.shown.last!)?.text, "The very first note")
        let (win, v) = try await opened(m, Self.sizes[2].1); defer { win.orderOut(nil); win.contentView = nil }; try await settle(v, 10)
        listen(true); defer { listen(false) }; try await settle(v); try press("Replying to Sam: The very first note", in: v); try await until("found", v) { m.focus == first.id }; XCTAssertEqual(m.snap.messages.count, 332); try await settle(v, 40); XCTAssertGreaterThan(try below(v), 3000); XCTAssertLessThan(try XCTUnwrap(scroller(v)).contentView.bounds.minY, 200, "the original is in view")
        try await until("the outline goes away", v) { m.focus == nil }
        m.showing = .files; await m.go(to: m.snap.messages[3].id); XCTAssertEqual(m.showing, .all)
        await m.go(to: "gone"); XCTAssertTrue(m.said!.contains("not in this conversation")); XCTAssertNil(m.focus); link.on = false; await m.refresh(); await m.go(to: "gone"); XCTAssertTrue(m.said!.contains("connected"))
    }

    // MARK: Receipts

    func testReceiptsSayHowFarAMessageHasCome() async throws {
        let (m, id) = try await interactive(); func r(_ k: String) -> Receipt { Receipt(m.snap.messages.first { $0.id == id[k] }!) }
        XCTAssertEqual(r("sent").text, "Sent"); XCTAssertEqual(r("read").text, "Read 10:13 AM"); XCTAssertEqual(r("replied").text, "Replied 10:09 AM"); XCTAssertEqual(Receipt(message("x"), away: true).text, "Sending…")
        XCTAssertEqual(r("sent").help.split(separator: "\n").count, 2); XCTAssertEqual(r("replied").help.split(separator: "\n").map { String($0.prefix { $0 != ":" }) }, ["Sent", "Stored on \(HubNames.machine)", "Read by \(HubNames.bot)", "Replied"]); XCTAssertTrue(r("replied").help.contains("10:07:05 AM"), r("replied").help)
        var late = m.snap.messages.first { $0.id == id["sent"] }!; late.read = late.sent + 86_400; XCTAssertTrue(Receipt(late).text.contains(", 10:15 AM"), "another day is named: \(Receipt(late).text)")
        _ = try ShellCommands.run(["mark-read", String(id["sent"]!.prefix(8))], store: { self.hub }); await m.refresh(); XCTAssertEqual(r("sent").label, "Read")
    }

    // MARK: Activity

    func testTheActivityLineComesAndGoes() async throws {
        let (m, _) = try await interactive(working: false); let (win, v) = try await opened(m, Self.sizes[2].1); defer { win.orderOut(nil); win.contentView = nil }
        listen(true); defer { listen(false) }; try await settle(v)
        func said() -> Bool { spoken(v).contains { $0.0.contains("\(HubNames.bot) is working…") } }
        XCTAssertNil(m.working); XCTAssertFalse(said()); let rev = m.snap.rev
        try hub.setActivity(HubNames.key, InteractDemo.detail); await m.refresh(); try await settle(v); XCTAssertEqual(m.working?.text, InteractDemo.detail); XCTAssertEqual(m.snap.rev, rev); XCTAssertTrue(said()); XCTAssertLessThan(try below(v), 3, "the newest message stays in view")
        m.open("decisions"); await m.refresh(); XCTAssertNil(m.working, "only where it is happening"); m.open(HubNames.key); await m.refresh(); XCTAssertNotNil(m.working)
        link.on = false; await m.refresh(); XCTAssertNil(m.working, "nothing is claimed while \(HubNames.machine) is away"); link.on = true; await m.refresh(); XCTAssertNotNil(m.working)
        try hub.add(message("All done", .bot)); await m.refresh(); try await settle(v, 24); XCTAssertNil(m.working); XCTAssertFalse(said()); XCTAssertLessThan(try below(v), 3)
        try hub.setActivity(HubNames.key, "again", ttl: 5); await m.refresh(); XCTAssertNotNil(m.working); let t = hub.now; hub.now = { t() + 6 }; await m.refresh(); XCTAssertNil(m.working, "it runs out by itself")
    }
    /// With a 0.6.0 helper the window works as it did, and says what to do when something new is asked of it.
    func testAnOlderHelperIsNotAProblem() async throws {
        struct Old: Hub { let inner: any Hub; func call(_ q: Request) async throws -> Reply {
            if q.op == .react { throw HubError("\(HubNames.machine) did not understand the request. Update hubvessactl there.") }
            var r = try await inner.call(q); r.activity = nil; if var s = r.snapshot { for i in s.messages.indices { s.messages[i].reactions = nil; s.messages[i].quote = nil }; r.snapshot = s }; return r } }
        let (m, id) = try await interactive(); m.hub = Old(inner: LocalHub(Service(hub, wake: { .on }))); m.loaded = ""; await m.refresh(); XCTAssertNil(m.working); XCTAssertEqual(ReactionCount.of(m.shown[0]), [])
        XCTAssertEqual(m.quote(of: m.shown.first { $0.id == id["replied"] }!)?.text, "Spring plan", "the loaded original gives the line"); m.react(m.shown[0], "👍"); try await until("says so") { m.problem?.contains("Update hubvessactl") == true }
        _ = try await picture(m, "state-older-helper", Self.sizes[2].1)
    }
}
