// 1.0.0 in the window: every new part drawn in every theme, and used with real keys. Set HUBVESSA_RETINA to a folder to keep the two-times pictures.
import XCTest
import SwiftUI
@testable import HubvessaCore
@testable import HubvessaUI

extension WindowTests {
    func polished() async throws -> AppModel {
        let m = try model(); if try hub.snapshot(for: .owner, thread: nil).threads[0].total == 0 { try PolishDemo.fill(hub); try Demo.fillHub(folder) }
        link = Switch(hub, service: Service(hub, wake: { .on })); m.hub = link; m.clock = { Demo.day }; m.tab = .messages; await m.refresh(); return m
    }
    func drawn(_ m: AppModel, _ name: String, _ sizes: [(String, CGSize)] = [("", WindowTests.sizes[0].1), ("-smallest", WindowTests.sizes[2].1)], then: ((NSView) async throws -> Void)? = nil) async throws {
        for (look, theme) in Self.looks { for (n, s) in sizes {
            m.setLook(look); let (win, v) = try await opened(m, s); defer { win.orderOut(nil); win.contentView = nil }
            try await settle(v, 14); try await then?(v); let r = bitmap(v); try keep(r, "\(name)-\(theme)\(n)"); XCTAssertEqual(squares(r, m.palette), [], "\(name) \(theme)"); XCTAssertEqual(v.fittingSize, s, "\(name) \(theme)"); XCTAssertEqual(Fits.spills, [], "\(name) \(theme)\(n)")
        } }
    }
    func key(_ win: NSWindow, _ code: UInt16, _ c: String = "") -> NSEvent { NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code)! }

    func testConversationWithPasteBlockAndReceiptInEveryTheme() async throws { try await drawn(try await polished(), "conversation") }
    func testDecisionReceiptsInEveryTheme() async throws { let m = try await polished(); m.open("decisions"); await m.refresh(); XCTAssertEqual(m.receipts.map(\.status), [.open, .declined, .approved, .recorded, .answered]); try await drawn(m, "decision-receipts") }
    func testSearchKindsInEveryTheme() async throws { let m = try await polished(); m.kinds = [.decisions, .questions]; await m.find("", [.decisions, .questions]); XCTAssertEqual(m.found?.count, 3); try await drawn(m, "search-filters"); m.query = "shed"; await m.find("shed", [.decisions, .questions]); XCTAssertEqual(m.found?.count, 1); try await drawn(m, "search-filters-with-text", [("", Self.sizes[0].1)]) }
    func testTheSwitcherInEveryTheme() async throws { let m = try await polished(); m.switcher = SwitcherState(); try await drawn(m, "quickswitcher"); m.switcher = SwitcherState(query: "exp"); try await drawn(m, "quickswitcher-typed", [("", Self.sizes[0].1)]) }
    func testTheQueueInEveryTheme() async throws {
        let m = try await polished(); link.on = false; for t in ["Please start with the herb bed.", "And bring the new trellis along."] { m.typed = t; await m.deliver() }; XCTAssertEqual(m.outbox.items.count, 2); try await drawn(m, "offline-queue")
        m.outbox.refuse(m.outbox.items[0].id, "\(HubNames.machine) turned this message down."); try await drawn(m, "offline-queue-refused", [("", Self.sizes[2].1)])
    }
    func testThePinnedJumpInEveryTheme() async throws { let m = try await polished(); await m.refresh(); let p = m.snap.pinned.last!; try await drawn(m, "pinned-jump") { v in m.reveal(p); try await self.until("outlined", v) { m.focus == p.id }; try await self.settle(v, 14) } }
    func testExportInEveryTheme() async throws {
        let m = try await polished(); m.setLibrary(folder.appending(path: "Documents")); m.prefs.libraryZip = true; m.tab = .settings; m.section = AppModel.librarySection; try await drawn(m, "export-before", [("", Self.sizes[0].1)])
        await m.exportLibrary(); XCTAssertNil(m.libraryProblem); m.libraryLast?.at = Demo.day.timeIntervalSince1970; try await drawn(m, "export")
        m.libraryWork = .running(LibraryProgress(14, 23, "messages.sqlite")); m.libraryCheck = nil; try await drawn(m, "export-running", [("", Self.sizes[0].1)]); m.libraryWork = .idle
        try Data("x".utf8).write(to: m.prefs.libraryFolder.appending(path: "INDEX.md")); await m.verifyLibrary(); XCTAssertEqual(m.libraryCheck?.ok, false); try await drawn(m, "export-changed", [("", Self.sizes[0].1)])
    }

    /// Wider than its bubble, a receipt would push the bubble out of the conversation on the left.
    func testAReceiptStaysInsideItsBubble() {
        var x = message("Approved: 1.2.3 and 2.3.4 at 0a1b2c3d4e"); x.name = "Alexandria Featherstonehaugh"; x.decision = true; x.stored = 1_800_000_000
        for (look, theme) in Self.looks { let p = look == .dark ? Palette.dark : look == .light ? .light : look == .huddy ? .huddy : .slate; for w in [300.0, 360, 420, 520] {
            let s = NSHostingController(rootView: DecisionCard(receipt: DecisionReceipt(x)).environment(\.pal, p)).sizeThatFits(in: CGSize(width: w, height: 200)); XCTAssertLessThanOrEqual(s.width, w, "\(theme) \(w)"); XCTAssertLessThan(s.height, 60, "\(theme) \(w)")
        } }
    }

    // MARK: Used

    func testUpAndTheSwitcherWithRealKeys() async throws {
        let m = try await polished(), (win, v) = try await opened(m, Self.sizes[0].1); defer { win.orderOut(nil); win.contentView = nil }; try await settle(v)
        m.replyAsked += 1; try await until("cursor in the composer", v) { win.firstResponder is NSText }; m.typed = "first\nsecond"; try await settle(v)
        let e = try XCTUnwrap(win.firstResponder as? NSTextView); e.selectedRange = NSRange(location: 12, length: 0); NSApp.sendEvent(key(win, 126, "\u{F700}")); try await settle(v); XCTAssertNil(m.draft.replyTo); XCTAssertEqual(m.typed, "first\nsecond"); XCTAssertLessThan(e.selectedRange.location, 7, "↑ went to the first line")
        m.typed = ""; try await settle(v); NSApp.sendEvent(key(win, 126, "\u{F700}")); try await until("quotes the newest", v) { m.draft.replyTo != nil }; XCTAssertEqual(m.draft.replyTo, m.latest?.id); m.cancelReply()
        m.toggleSwitcher(); try await settle(v, 12); XCTAssertTrue(win.firstResponder is NSText, "the switcher has the keyboard"); m.switcher?.query = "road"; NSApp.sendEvent(key(win, 125)); try await until("down", v) { m.switcher?.at == 1 }; NSApp.sendEvent(key(win, 126)); NSApp.sendEvent(key(win, 36, "\r")); try await until("went there", v) { m.tab == .plan && m.planSegment == .roadmap && m.switcher == nil }
        m.askToSearch(); try await until("search has the keyboard", v) { m.searchWanted == false && win.firstResponder is NSText }; (win.firstResponder as? NSTextView)?.insertText("trellis", replacementRange: NSRange(location: NSNotFound, length: 0)); try await until("typed into search", v) { m.query == "trellis" }; try await until("found", v) { m.found?.count == 1 }
    }
    func testTheNewPartsHaveNames() async throws {
        let m = try await polished(), (win, v) = try await opened(m, Self.sizes[0].1); defer { win.orderOut(nil); win.contentView = nil }; listen(true); defer { listen(false) }; try await settle(v, 12); let said = spoken(v).map(\.0), sum = Checksum.of(Data(PolishDemo.block.utf8))
        XCTAssertTrue(said.contains("Copy paste block")); XCTAssertTrue(said.contains("SHA-256 \(sum)")); XCTAssertTrue(said.contains { $0.hasPrefix("Decision receipt, Approved") }); XCTAssertTrue(said.contains("Only pinned")); try press("Only pinned", in: v); try await until("narrowed", v) { m.found?.count == 2 }
    }
}
