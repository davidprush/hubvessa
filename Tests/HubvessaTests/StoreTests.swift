// The message store: storing, delivery states, attachments and search.
import XCTest
@testable import HubvessaCore

class Scratch: XCTestCase {
    var folder: URL!
    override func setUpWithError() throws { folder = FileManager.default.temporaryDirectory.appending(path: "hubvessa-test-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }
    func store() throws -> MessageStore { try MessageStore(folder.appending(path: "store")) }
    func message(_ t: String, _ s: Side = .owner, to: String? = nil, files: [Attachment] = []) -> Message { Message(thread: "strategist", from: s, name: "Sam", body: t, replyTo: to, files: files) }
    func fails(_ text: String, _ f: () throws -> Void, line: UInt = #line) { XCTAssertThrowsError(try f(), line: line) { XCTAssertTrue($0.localizedDescription.contains(text), "\($0.localizedDescription) lacks \(text)", line: line) } }
}
final class StoreTests: Scratch {
    func testStoresAMessageAndKeepsItAfterReopening() throws {
        let m = message("Hello — “quotes”, $HOME, 'and' 日本語\nsecond line")
        XCTAssertEqual(m.delivery, .sent)
        let kept = try store().add(m)
        XCTAssertEqual(kept.delivery, .stored)
        let again = try store().snapshot(for: .owner, thread: "strategist")
        XCTAssertEqual(again.messages.map(\.body), [m.body]); XCTAssertEqual(again.threads.map(\.id), ["strategist", "decisions", "daily-plan"]); XCTAssertEqual(again.messages[0].sent, m.sent, accuracy: 0.001)
    }
    func testDeliveryGoesFromSentToStoredToReadToReplied() throws {
        let s = try store(), m = message("Question")
        XCTAssertEqual(m.delivery, .sent)
        XCTAssertEqual(try s.add(m).delivery, .stored)
        XCTAssertEqual(try s.unread(for: .strategist).map(\.id), [m.id]); XCTAssertEqual(try s.find(m.id)?.delivery, .stored, "looking must not mark as read")
        XCTAssertEqual(try s.markRead(by: .owner, ids: [m.id]), 0, "nobody reads their own message")
        try s.markRead(by: .strategist, ids: [m.id]); XCTAssertEqual(try s.find(m.id)?.delivery, .read)
        try s.add(message("Answer", .strategist, to: m.id)); XCTAssertEqual(try s.find(m.id)?.delivery, .replied)
        XCTAssertEqual(try s.snapshot(for: .owner, thread: "strategist").threads[0].unread, 1)
        try s.markRead(by: .owner, thread: "strategist"); XCTAssertEqual(try s.snapshot(for: .owner, thread: "strategist").threads[0].unread, 0)
    }
    func testAReplyDoesNotClaimUnreadMessages() throws {
        let s = try store(), a = try s.add(message("one")), b = try s.add(message("two")), c = try s.add(message("three")), d = try s.add(message("four"))
        try s.markRead(by: .strategist, ids: [a.id])
        try s.add(message("answer", .strategist, to: c.id))
        XCTAssertEqual(try [a, b, c, d].map { try s.find($0.id)!.delivery }, [.replied, .stored, .replied, .stored])
    }
    func testMarkReadStopsAtWhatWasShown() throws {
        let s = try store(), a = try s.add(message("seen", .strategist)), b = try s.add(message("arrived later", .strategist))
        try s.markRead(by: .owner, thread: "strategist", through: a.seq)
        XCTAssertNotNil(try s.find(a.id)?.read); XCTAssertNil(try s.find(b.id)?.read)
    }
    func testTheSameMessageIsStoredOnce() throws {
        let s = try store(), m = message("once"); try s.add(m); try s.add(m)
        XCTAssertEqual(try s.snapshot(for: .owner, thread: "strategist").messages.count, 1)
        var other = m; other.body = "changed"; fails("different message") { try s.add(other) }
    }
    func testRefusesWhatItCannotKeep() throws {
        let s = try store(); fails("empty") { try s.add(self.message("  \n")) }
        var m = message("x"); m.thread = "nowhere"; fails("no conversation") { try s.add(m) }
        m = message("x", to: UUID().uuidString); fails("being answered") { try s.add(m) }
        m = message("x", files: [Attachment(id: UUID().uuidString, name: "a", size: 1, sha256: "")]); fails("not on HubMachine") { try s.add(m) }
        XCTAssertEqual(try s.snapshot(for: .owner, thread: "strategist").messages, [], "a refused message leaves nothing behind")
    }
    func testAttachmentChecksum() throws {
        XCTAssertEqual(Checksum.of(Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let s = try store(), d = Data((0..<2_500_000).map { UInt8(truncatingIfNeeded: $0 &* 31) }), id = UUID().uuidString, sum = Checksum.of(d)
        XCTAssertNil(try s.receive(id, name: "../../.up/plan.bin", offset: 0, data: d.prefix(1_000_000), sha256: nil))
        fails("went missing") { try s.receive(id, name: "plan.bin", offset: 5, data: d, sha256: nil) }
        let a = try XCTUnwrap(try s.receive(id, name: "../../.up/plan.bin", offset: 1_000_000, data: d.suffix(from: 1_000_000), sha256: sum))
        XCTAssertFalse(a.name.contains("/")); XCTAssertEqual(a.size, d.count); XCTAssertEqual(try Checksum.of(file: s.path(a)), sum); XCTAssertTrue(s.path(a).standardized.path.hasPrefix(s.folder.standardized.path))
        fails("does not match") { try s.receive(UUID().uuidString, name: "bad", offset: 0, data: Data("damaged".utf8), sha256: sum) }
        fails("not valid") { try s.receive("../x", name: "bad", offset: 0, data: Data(), sha256: sum) }
        XCTAssertEqual(try s.add(message("", files: [a])).files, [a])
    }
    func testSearchIsPlainFullText() throws {
        let s = try store(); try s.add(message("The garden planner is ready")); try s.add(message("Seeds arrive Friday", .strategist))
        let f = folder.appending(path: "cedar-beds.txt"); try Data("x".utf8).write(to: f); try s.add(message("See file", files: [s.receive(file: f)]))
        XCTAssertEqual(try s.search("plan gard").map(\.body), ["The garden planner is ready"]); XCTAssertEqual(try s.search("cedar").count, 1); XCTAssertEqual(try s.search("tulip"), [])
        for odd in ["\"", "a OR", "body:", "(*", "NEAR(", "   ", "'; DROP TABLE messages;--"] { XCTAssertNoThrow(try s.search(odd), odd) }
        XCTAssertEqual(try s.snapshot(for: .owner, thread: "strategist").messages.count, 3)
    }
    func testPinsDecisionsAndPrivateFiles() throws {
        let s = try store(), m = try s.add(message("Keep it small")); try s.flag(m.id, pinned: true, decision: true)
        let n = try s.snapshot(for: .owner, thread: "decisions"); XCTAssertEqual(n.pinned.map(\.id), [m.id]); XCTAssertTrue(n.pinned[0].decision)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: s.folder.path)[.posixPermissions] as? Int, 0o700)
    }
    func testTwoWritersAtOnce() throws {
        let a = try store(), b = try store(), list = (0..<60).map { message("m\($0)", $0 % 3 == 0 ? .owner : .strategist) }
        DispatchQueue.concurrentPerform(iterations: 60) { i in try! (i % 2 == 0 ? a : b).add(list[i]) }
        XCTAssertEqual(try a.snapshot(for: .owner, thread: "strategist").messages.count, 60); XCTAssertEqual(try a.rev, 61)
    }
    func testStrategistReadsAndRepliesFromTheShell() throws {
        let s = try store(), m = try s.add(message("Which beds?"))
        func ctl(_ a: String..., input: String = "") throws -> String { try ShellCommands.run(a, store: { s }, input: { Data(input.utf8) }) }
        XCTAssertTrue(try ctl("inbox").contains("Which beds?")); XCTAssertNotNil(try ctl("inbox").range(of: #"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d"#, options: .regularExpression)); XCTAssertEqual(try s.find(m.id)?.delivery, .stored)
        let f = folder.appending(path: "beds.md"); try Data("cedar".utf8).write(to: f)
        XCTAssertTrue(try ctl("reply", String(m.id.prefix(8)), "-", "--attach", f.path, "--cite", "Plan § Beds", input: "Cedar.\nTwo of them.\n").hasPrefix("stored"))
        let r = try XCTUnwrap(try s.snapshot(for: .owner, thread: "strategist").messages.last)
        XCTAssertEqual(r.body, "Cedar.\nTwo of them."); XCTAssertEqual(r.cites, ["Plan § Beds"]); XCTAssertEqual(r.from, .strategist); XCTAssertEqual(try s.find(m.id)?.delivery, .replied)
        XCTAssertEqual(try ctl("inbox"), "Nothing new.")
        let out = folder.appending(path: "out"); try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        XCTAssertTrue(try ctl("get", r.files[0].id, "--to", out.path).contains("checked")); fails("already exists") { _ = try ctl("get", r.files[0].id, "--to", out.path) }
        fails("No message") { _ = try ctl("reply", "ffffffff", "x") }; fails("no text") { _ = try ctl("send", "decisions") }; fails("Unknown option") { _ = try ctl("send", "decisions", "--wake") }
        XCTAssertTrue(try ctl("send", "decisions", "Go", "--decision").contains("decisions")); XCTAssertTrue(try ctl("status").contains("models  none")); XCTAssertTrue(try ctl("help").contains("reply ID TEXT"))
        XCTAssertNoThrow(try JSONDecoder().decode([Message].self, from: Data(ctl("show", "--json").utf8)))
    }
}
