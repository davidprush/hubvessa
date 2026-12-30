// The queue, searching, jumping, ⌘K and exporting, as the window's model does them.
import XCTest
import SwiftUI
@testable import HubvessaCore
@testable import HubvessaUI

@MainActor final class QueueTests: ModelCase {
    func bodies() throws -> [String] { try hub.snapshot(for: .owner, thread: HubNames.key).messages.map(\.body) }
    func write(_ m: AppModel, _ t: String) async { m.typed = t; await m.deliver() }

    func testMessagesWaitOnDiskAndGoOutInOrder() async throws {
        let m = try model(); await m.refresh(); link.on = false; for t in ["one", "two", "three"] { await write(m, t) }
        XCTAssertEqual(m.typed, ""); XCTAssertNil(m.problem); XCTAssertEqual(m.shown.map(\.body), ["one", "two", "three"]); XCTAssertEqual(try bodies(), []); XCTAssertTrue(m.waitingLine.contains("3 messages queued"))
        let later = try model(); XCTAssertEqual(later.outbox, m.outbox, "still there after quitting"); await later.refresh(); XCTAssertEqual(later.outbox.items.count, 3)
        link.on = true; await later.refresh(); XCTAssertEqual(later.outbox.items, []); XCTAssertEqual(try bodies(), ["one", "two", "three"]); XCTAssertEqual(later.shown.map(\.delivery), [.stored, .stored, .stored]); XCTAssertEqual(try model().outbox, Outbox()); await later.refresh(); XCTAssertEqual(try bodies().count, 3)
    }
    func testANewMessageGoesBehindTheOnesThatWait() async throws { let m = try model(); link.on = false; await m.refresh(); await write(m, "first"); link.on = true; await write(m, "second"); XCTAssertEqual(try bodies(), ["first", "second"]); XCTAssertEqual(m.outbox.items, []) }
    func testLostAnswersAndTwoFlushesStoreOnce() async throws {
        let m = try model(); await m.refresh(); link.loseAnswer = true; await write(m, "Only once"); XCTAssertEqual(m.outbox.items.count, 1); XCTAssertEqual(try bodies(), ["Only once"]); XCTAssertEqual(m.shown.filter { $0.body == "Only once" }.count, 1)
        await m.refresh(); XCTAssertEqual(m.outbox.items.count, 1); XCTAssertEqual(m.shown.filter { $0.body == "Only once" }.count, 1, "stored and queued, shown once"); link.loseAnswer = false
        async let a: Void = m.refresh(); async let b: Void = m.flush(); async let c: Void = m.refresh(); _ = await (a, b, c); await m.refresh(); XCTAssertEqual(m.outbox.items, []); XCTAssertEqual(try bodies(), ["Only once"])
    }
    func testARefusedMessageDoesNotHoldUpTheOthers() async throws {
        struct Picky: Hub { let inner: any Hub; func call(_ q: Request) async throws -> Reply { if q.op == .send, q.message?.body == "bad" { throw HubError("Not this one.") }; return try await inner.call(q) } }
        let m = try model(); await m.refresh(); link.on = false; await write(m, "bad"); await write(m, "good"); link.on = true; m.hub = Picky(inner: link); await m.refresh()
        XCTAssertEqual(try bodies(), ["good"]); XCTAssertEqual(m.outbox.items.map(\.refused), ["Not this one."]); XCTAssertTrue(m.waitingLine.contains("1 turned down")); await m.refresh(); XCTAssertEqual(m.outbox.items.count, 1)
        m.hub = link; m.retry(m.outbox.items[0].id); for _ in 0..<60 where !m.outbox.items.isEmpty { try await Task.sleep(for: .milliseconds(50)) }; XCTAssertEqual(try bodies(), ["good", "bad"])
    }
    func testCancelGivesTheWordsBack() async throws {
        let m = try model(); await m.refresh(); link.on = false; await write(m, "take me back"); let id = m.outbox.items[0].id; m.cancel(id); XCTAssertEqual(m.typed, "take me back"); XCTAssertEqual(m.outbox.items, [])
        await m.deliver(); m.typed = "something else"; m.cancel(m.outbox.items[0].id); XCTAssertNotNil(m.dialog); XCTAssertEqual(m.outbox.items.count, 1); m.dialog?.action?(); XCTAssertEqual(m.outbox.items, []); XCTAssertEqual(m.typed, "something else"); link.on = true; await m.refresh(); XCTAssertEqual(try bodies(), [])
    }
    func testQueuedFilesAreKeptUntilTheyAreSent() async throws {
        let m = try model(); await m.refresh(); let f = folder.appending(path: "note.md"); try Data("as it was".utf8).write(to: f); link.on = false; m.typed = "With a file"; m.attach([f]); await m.deliver(); try Data("changed later".utf8).write(to: f); try FileManager.default.removeItem(at: f)
        XCTAssertEqual(m.shown.last?.files.map(\.size), [9]); let later = try model(); link.on = true; await later.refresh(); let a = try XCTUnwrap(try hub.snapshot(for: .owner, thread: HubNames.key).messages.last?.files.first); XCTAssertEqual(try Data(contentsOf: hub.path(a)), Data("as it was".utf8)); XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: later.outboxFiles.folder.path), [])
    }
    func testAMissingFileIsNotQueued() async throws { let m = try model(); link.on = false; await m.refresh(); m.typed = "With file"; m.attach([folder.appending(path: "gone.txt")]); await m.deliver(); XCTAssertEqual(m.outbox.items, []); XCTAssertEqual(m.typed, "With file"); XCTAssertTrue(m.problem!.contains("no longer where it was")) }
    func testAQueueThatCannotBeReadIsPutAside() throws { let a = folder.appending(path: "app"); try FileManager.default.createDirectory(at: a, withIntermediateDirectories: true); try Data("{broken".utf8).write(to: a.appending(path: "outbox.json")); XCTAssertEqual(try model().outbox, Outbox()); XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: a.path).filter { $0.hasPrefix("outbox-unreadable") }.count, 1) }

    // MARK: Searching and jumping

    func testKindsInTheWindow() async throws {
        let m = try model(); try hub.add(message("Which beds?", .bot)); let p = try hub.add(message("Pin me")); try hub.flag(p.id, pinned: true); try hub.add(message("Plain")); await m.refresh()
        func found(_ n: [String]) async throws { for _ in 0..<40 where m.found?.map(\.body) != n { try await Task.sleep(for: .milliseconds(50)) }; XCTAssertEqual(m.found?.map(\.body), n) }
        m.toggle(.questions); try await found(["Which beds?"]); m.toggle(.pinned); try await found([]); m.toggle(.questions); try await found(["Pin me"]); XCTAssertNil(m.searchNote)
        m.hub = Before100(inner: link); m.query = "pin"; m.search(); try await found(["Pin me"]); XCTAssertNil(m.searchNote); m.query = ""; await m.find("", [.pinned]); XCTAssertEqual(m.found?.map(\.body), ["Pin me"]); XCTAssertTrue(m.searchNote!.contains("Update hubvessactl"))
        m.clearSearch(); XCTAssertNil(m.found); XCTAssertEqual(m.kinds, [])
    }
    func testAPinnedMessageIsFoundAnywhere() async throws {
        let m = try model(), old = try hub.add(message("Old and pinned")); try hub.flag(old.id, pinned: true); for i in 0..<330 { try hub.add(message("Note \(i)")) }; let other = try hub.add(Message(thread: "decisions", from: .bot, name: HubNames.bot, body: "There")); try hub.flag(other.id, pinned: true); await m.refresh(); XCTAssertFalse(m.snap.messages.contains { $0.id == old.id })
        func at(_ id: String) async throws { for _ in 0..<100 where m.focus != id { try await Task.sleep(for: .milliseconds(30)) }; XCTAssertEqual(m.focus, id) }
        m.kinds = [.code]; m.nextPinned(); try await at(other.id); XCTAssertEqual(m.thread, "decisions"); XCTAssertEqual(m.kinds, []); m.nextPinned(); try await at(old.id); XCTAssertEqual(m.thread, HubNames.key); XCTAssertTrue(m.snap.messages.contains { $0.id == old.id })
        for _ in 0..<100 where m.focus != nil { try await Task.sleep(for: .milliseconds(50)) }; XCTAssertNil(m.focus, "the outline fades")
    }

    // MARK: Keys

    func testTheSwitcherFiltersAndActs() async throws {
        let m = try model(demo: true); await m.refresh(); m.toggleSwitcher(); XCTAssertNotNil(m.switcher); func ids(_ q: String) -> [String] { Switcher.match(Switcher.items(m), q).map(\.id) }
        XCTAssertEqual(ids("road").first, "sub.roadmap"); XCTAssertEqual(ids("export").first, "export"); XCTAssertTrue(ids("").contains("thread.decisions")); XCTAssertEqual(ids("zzz qq"), ["find"], "words that name nothing can still be searched for"); XCTAssertEqual(Set(ids("")).count, ids("").count); for t in HubvessaUI.Tab.allCases { XCTAssertTrue(ids("").contains("tab.\(t.rawValue)")) }
        m.switcher = SwitcherState(query: "decisions"); let n = m.switchItems.count; XCTAssertTrue(m.switcherKey(126)); XCTAssertEqual(m.switcher?.at, n - 1); XCTAssertTrue(m.switcherKey(125)); XCTAssertEqual(m.switcher?.at, 0); XCTAssertFalse(m.switcherKey(0), "letters go to the field"); XCTAssertTrue(m.switcherKey(36)); XCTAssertNil(m.switcher); XCTAssertEqual(m.thread, "decisions")
        m.switcher = SwitcherState(query: "road"); _ = m.switcherKey(36); XCTAssertEqual(m.tab, .plan); XCTAssertEqual(m.planSegment, .roadmap); m.toggleSwitcher(); XCTAssertTrue(m.switcherKey(53)); XCTAssertNil(m.switcher); XCTAssertFalse(m.switcherKey(53))
        m.askToSearch(); XCTAssertEqual(m.tab, .messages); XCTAssertTrue(m.searchWanted)
    }
    func testUpAnswersOnlyFromAnEmptyComposer() async throws {
        let m = try model(); let a = try hub.add(message("From \(HubNames.bot)", .bot)); try hub.add(message("Mine")); await m.refresh(); m.typed = "two\nlines"; XCTAssertFalse(m.composeUp(typing: true, inText: true), "the cursor moves as always"); XCTAssertNil(m.draft.replyTo)
        m.typed = ""; XCTAssertFalse(m.composeUp(typing: false, inText: true), "another field keeps its keys"); XCTAssertTrue(m.composeUp(typing: true, inText: true)); XCTAssertEqual(m.draft.replyTo, a.id); XCTAssertFalse(m.composeUp(typing: true, inText: true)); let n = m.replyAsked; m.typed = "x"; XCTAssertTrue(m.composeUp(typing: false, inText: false)); XCTAssertEqual(m.replyAsked, n + 1); XCTAssertEqual(m.typed, "x"); m.toggleSwitcher(); XCTAssertFalse(m.composeUp(typing: false, inText: false))
    }

    // MARK: Exporting

    func testExportingAndCheckingFromSettings() async throws {
        let m = try model(demo: true); await m.refresh(); m.setLibrary(folder.appending(path: "out")); XCTAssertEqual(m.prefs.libraryFolder.lastPathComponent, LibraryOrder.name); XCTAssertEqual(m.libraryPlace, "out / Hubvessa Library"); XCTAssertFalse(m.libraryIsThere)
        m.toggleZip(); m.togglePart(.roadmap); await m.exportLibrary(); XCTAssertNil(m.libraryProblem); XCTAssertEqual(m.libraryCheck?.ok, true); XCTAssertEqual(m.libraryWork, .idle); XCTAssertNotNil(m.libraryLast?.zip); XCTAssertFalse(FileManager.default.fileExists(atPath: m.prefs.libraryFolder.appending(path: "roadmap").path))
        let later = try model(demo: true); XCTAssertEqual(later.libraryLast, m.libraryLast); XCTAssertTrue(later.prefs.libraryZip); XCTAssertEqual(later.libraryParts, Set(LibraryPart.allCases).subtracting([.roadmap])); try Data("x".utf8).write(to: later.prefs.libraryFolder.appending(path: "INDEX.md")); link.on = false; await later.verifyLibrary(); XCTAssertEqual(later.libraryCheck?.changed, ["INDEX.md"], "checking works without \(HubNames.machine)")
        await later.exportLibrary(); XCTAssertNotNil(later.libraryProblem); XCTAssertEqual(later.libraryWork, .idle)
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8)).libraryParts, LibraryPart.allCases); XCTAssertEqual(Preferences().libraryFolder, LibraryOrder.usual)
    }
}
