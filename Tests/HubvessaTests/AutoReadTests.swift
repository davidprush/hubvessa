// 1.0.1: the open conversation is marked read while it is being looked at, and the Mark read button still works.
import XCTest
import SwiftUI
@testable import HubvessaCore
@testable import HubvessaUI

/// Counts the mark-read requests that reach HubMachine, and can turn them down.
final class ReadCounter: Hub, @unchecked Sendable {
    let inner: Switch; private let l = NSLock(); private var _reads = 0, _refuse = false
    init(_ s: Switch) { inner = s }
    var reads: Int { l.withLock { _reads } }
    var refuse: Bool { get { l.withLock { _refuse } } set { l.withLock { _refuse = newValue } } }
    func call(_ q: Request) async throws -> Reply {
        if q.op == .read { l.withLock { _reads += 1 }; if refuse { throw HubError("Marking read was turned down.") } }
        return try await inner.call(q)
    }
}

@MainActor final class AutoReadTests: ModelCase {
    var counter: ReadCounter!
    /// Two unread replies in Strategist and one in Daily plan.
    func unreadModel() async throws -> AppModel {
        let m = try model(); counter = ReadCounter(link); m.hub = counter
        try hub.add(Message(thread: "strategist", from: .strategist, name: "Strategist", body: "The sketches are ready."))
        try hub.add(Message(thread: "strategist", from: .strategist, name: "Strategist", body: "And the second sheet."))
        try hub.add(Message(thread: "daily-plan", from: .strategist, name: "Strategist", body: "Seeds on Saturday."))
        await m.refresh(); return m
    }
    func unread(_ t: String) throws -> Int { try hub.snapshot(for: .owner, thread: nil).threads.first { $0.id == t }!.unread }
    func badge(_ m: AppModel, _ t: String) -> Int { m.snap.threads.first { $0.id == t }?.unread ?? -1 }
    /// Lets the mark-read request and the refresh after it finish.
    func settleReads(_ m: AppModel) async throws { for _ in 0..<100 where !m.marking.isEmpty { try await Task.sleep(for: .milliseconds(20)) }; try await Task.sleep(for: .milliseconds(60)) }

    func testNothingIsMarkedWhileTheWindowIsNotBeingLookedAt() async throws {
        let m = try await unreadModel(); XCTAssertEqual(m.unread, 3); XCTAssertEqual(badge(m, "strategist"), 2)
        m.open("strategist"); await m.refresh(); m.tab = .settings; m.tab = .messages; await m.refresh()
        XCTAssertEqual(m.unread, 3, "refreshing, choosing and switching tabs without looking marks nothing"); XCTAssertEqual(counter.reads, 0)
    }

    func testLookingAtTheOpenConversationMarksItReadAtOnce() async throws {
        let m = try await unreadModel()
        m.watchMessages(true)
        XCTAssertEqual(badge(m, "strategist"), 0, "the sidebar badge clears at once"); XCTAssertEqual(m.unread, 1, "the status bar keeps the other conversation's unread")
        XCTAssertEqual(badge(m, "daily-plan"), 1)
        try await settleReads(m)
        XCTAssertEqual(try unread("strategist"), 0, "HubMachine stores it"); XCTAssertEqual(try unread("daily-plan"), 1, "a conversation that is not open keeps its unread")
        XCTAssertTrue(try hub.snapshot(for: .owner, thread: "strategist").messages.filter { $0.from == .strategist }.allSatisfy { $0.read != nil }, "read timestamps are stored")
        XCTAssertEqual(badge(m, "strategist"), 0); XCTAssertEqual(m.unread, 1); XCTAssertEqual(counter.reads, 1)
        for _ in 0..<3 { await m.refresh() }
        XCTAssertEqual(counter.reads, 1, "no more requests once it is read")
    }

    func testOpeningAConversationMarksItRead() async throws {
        let m = try await unreadModel(); m.watchMessages(true); try await settleReads(m); XCTAssertEqual(counter.reads, 1)
        m.open("daily-plan"); XCTAssertEqual(m.thread, "daily-plan")
        for _ in 0..<100 where badge(m, "daily-plan") != 0 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(badge(m, "daily-plan"), 0); XCTAssertEqual(m.unread, 0)
        try await settleReads(m); XCTAssertEqual(try unread("daily-plan"), 0); XCTAssertEqual(counter.reads, 2)
    }

    func testNewMessagesWhileLookingAreMarkedReadAndOthersAreNot() async throws {
        let m = try await unreadModel(); m.watchMessages(true); try await settleReads(m)
        try hub.add(Message(thread: "daily-plan", from: .strategist, name: "Strategist", body: "And Sunday."))
        try hub.add(Message(thread: "strategist", from: .strategist, name: "Strategist", body: "One more thing."))
        await m.refresh(); try await settleReads(m)
        XCTAssertEqual(try unread("strategist"), 0, "a reply that arrives while looking is read"); XCTAssertEqual(badge(m, "strategist"), 0)
        XCTAssertEqual(try unread("daily-plan"), 2, "replies in another conversation stay unread"); XCTAssertEqual(badge(m, "daily-plan"), 2); XCTAssertEqual(m.unread, 2)
        let before = counter.reads
        for _ in 0..<3 { await m.refresh() }
        XCTAssertEqual(counter.reads, before, "settled")
    }

    func testComingBackToMessagesOrToTheFrontMarksTheOpenConversation() async throws {
        let m = try await unreadModel(); m.tab = .settings; m.watchMessages(true); try await settleReads(m)
        XCTAssertEqual(try unread("strategist"), 2, "another tab is open, so nothing is marked"); XCTAssertEqual(counter.reads, 0)
        m.tab = .messages; try await settleReads(m)
        XCTAssertEqual(try unread("strategist"), 0, "switching back to Messages marks it"); XCTAssertEqual(m.unread, 1)
        m.watchMessages(false)
        try hub.add(Message(thread: "strategist", from: .strategist, name: "Strategist", body: "While you were away."))
        await m.refresh(); try await settleReads(m)
        XCTAssertEqual(try unread("strategist"), 1, "behind another app, a new reply stays unread"); XCTAssertEqual(badge(m, "strategist"), 1)
        m.watchMessages(true); XCTAssertEqual(badge(m, "strategist"), 0, "coming to the front marks it at once")
        try await settleReads(m); XCTAssertEqual(try unread("strategist"), 0)
    }

    func testTheMarkReadButtonStillMarksTheOpenConversation() async throws {
        let m = try await unreadModel(); XCTAssertFalse(m.looking)
        m.markRead()
        for _ in 0..<100 where (try? unread("strategist")) != 0 { try await Task.sleep(for: .milliseconds(20)) }
        await m.refresh()
        XCTAssertEqual(try unread("strategist"), 0); XCTAssertEqual(badge(m, "strategist"), 0); XCTAssertEqual(m.unread, 1); XCTAssertEqual(counter.reads, 1)
    }

    func testARefusedMarkReadIsNotTriedAgainAndAgain() async throws {
        let m = try await unreadModel(); counter.refuse = true
        m.watchMessages(true); try await settleReads(m)
        for _ in 0..<4 { await m.refresh(); try await settleReads(m) }
        XCTAssertEqual(counter.reads, 1, "one try, then it waits"); XCTAssertEqual(try unread("strategist"), 2)
        counter.refuse = false; m.markRead()
        for _ in 0..<100 where (try? unread("strategist")) != 0 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(try unread("strategist"), 0, "the button still works after a refusal")
    }

    /// Pictures for 1.0.1: before, the open conversation shows its unread badge; after looking, it is clear and the other conversation keeps its badge. The Mark read button stays.
    func testAutoMarkReadInTheWindow() async throws {
        _ = NSApplication.shared
        for (look, theme) in [(Preferences.Look.dark, "dark"), (.light, "light")] {
            hub = nil; try? FileManager.default.removeItem(at: folder.appending(path: "store")); let m = try model(); counter = ReadCounter(link); m.hub = counter
            for t in ["The sketches are ready.", "And the second sheet.", "The reuse map is attached."] { try hub.add(Message(thread: "strategist", from: .strategist, name: "Strategist", body: t)) }
            for t in ["Seeds on Saturday.", "Then the trellis."] { try hub.add(Message(thread: "daily-plan", from: .strategist, name: "Strategist", body: t)) }
            m.setLook(look); m.tab = .messages; await m.refresh();
            let size = CGSize(width: 1400, height: 780)
            let v = NSHostingView(rootView: RootView(m, lights: true).frame(width: size.width, height: size.height)), win = NSWindow(contentRect: CGRect(origin: CGPoint(x: -9000, y: -9000), size: size), styleMask: [.titled], backing: .buffered, defer: false)
            win.isReleasedWhenClosed = false; win.contentView = v; v.frame.size = size; win.makeKeyAndOrderFront(nil); defer { win.orderOut(nil); win.contentView = nil }
            for _ in 0..<10 { try await Task.sleep(for: .milliseconds(40)); v.layoutSubtreeIfNeeded() }
            try keepShot(v, "v101-messages-unread-\(theme)")
            m.watchMessages(true); try await settleReads(m)
            XCTAssertEqual(badge(m, "strategist"), 0); XCTAssertEqual(badge(m, "daily-plan"), 2); XCTAssertEqual(m.unread, 2)
            for _ in 0..<10 { try await Task.sleep(for: .milliseconds(40)); v.layoutSubtreeIfNeeded() }
            try keepShot(v, "v101-auto-mark-read-\(theme)")
            XCTAssertEqual(Fits.spills, [])
        }
    }
    func keepShot(_ v: NSView, _ name: String) throws {
        guard let out = ProcessInfo.processInfo.environment["HUBVESSA_RETINA"] else { return }
        let k = 2.0, r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width * k), pixelsHigh: Int(v.bounds.height * k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        r.size = v.bounds.size; v.cacheDisplay(in: v.bounds, to: r)
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try (r.converting(to: .sRGB, renderingIntent: .default) ?? r).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
    }
}
