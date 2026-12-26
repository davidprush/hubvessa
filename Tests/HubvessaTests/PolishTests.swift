// Search kinds, paste blocks, decision receipts and the queue's own rules, without a window.
import XCTest
@testable import HubvessaCore

final class PolishTests: Scratch {
    func seeded() throws -> (MessageStore, [String: String]) {
        let s = try store(); var id: [String: String] = [:]
        func say(_ k: String, _ t: String, _ from: Side = .strategist, files: [Attachment] = [], decision: Bool = false) throws { id[k] = try s.add(Message(thread: "strategist", from: from, name: "Sam", body: t, decision: decision, files: files)).id }
        try say("code", "Garden block\n\n```zsh\nls beds?\n```"); try say("ask", "Which garden beds go first?", .owner); try say("yes", "Approved: garden plan 1.2.0", .owner, decision: true); try say("askDecision", "Shall we keep the garden cedar?", decision: true); try say("url", "See https://example.com/?q=garden for more")
        try say("pic", "The garden", files: [try RichDemo.file(0, "bed.png", in: s)]); let d = Data("x".utf8); try say("file", "A garden list", files: [try s.receive(UUID().uuidString, name: "list.csv", offset: 0, data: d, sha256: Checksum.of(d))!]); try s.flag(id["ask"]!, pinned: true); return (s, id)
    }
    func testKindsAloneTogetherAndWithWords() throws {
        let (s, id) = try seeded(); func f(_ k: [SearchKind], _ t: String = "") throws -> Set<String> { let hit = Set(try s.search(t, kinds: k).map(\.id)); return Set(id.filter { hit.contains($0.value) }.keys) }
        XCTAssertEqual(try f([.code]), ["code"]); XCTAssertEqual(try f([.images]), ["pic"], "a list is not a picture"); XCTAssertEqual(try f([.decisions]), ["yes", "askDecision"]); XCTAssertEqual(try f([.questions]), ["ask", "askDecision"], "a question mark in code or an address is no question"); XCTAssertEqual(try f([.pinned]), ["ask"])
        XCTAssertEqual(try f([.decisions, .questions]), ["askDecision"]); XCTAssertEqual(try f([.questions], "cedar"), ["askDecision"]); XCTAssertEqual(try f([.pinned], "gard"), ["ask"], "the last word may be unfinished"); XCTAssertEqual(try f([.code], "cedar"), []); XCTAssertEqual(try f([]), []); XCTAssertEqual(try f([], "garden").count, 7)
    }
    func testKindsLookPastWhatSQLiteCanTell() throws { let s = try store(); try s.add(message("Really?")); for i in 0..<120 { try s.add(message("`a?b` \(i)")) }; XCTAssertEqual(try s.search("", kinds: [.questions], limit: 5).map(\.body), ["Really?"]) }
    func testKindsOverTheWireAndFromTheShell() throws {
        let (s, _) = try seeded(); var q = Request(.search); q.kinds = [.pinned]; let r = Service(s).answer(q); XCTAssertEqual(r.found?.count, 1); XCTAssertEqual(r.narrowed, true); q.kinds = nil; q.text = "garden"; XCTAssertNil(Service(s).answer(q).narrowed)
        let run = { (a: [String]) in try ShellCommands.run(a, store: { s }, input: { Data() }) }; XCTAssertTrue(try run(["search", "--type", "pinned"]).contains("go first?")); XCTAssertFalse(try run(["search", "garden", "--type", "decisions", "--type", "questions"]).contains("Approved")); fails("--type takes") { _ = try run(["search", "--type", "videos"]) }
    }
    func testPasteBlocksAndTheirHash() throws {
        let p = try XCTUnwrap(PasteBlock(CodeBlock(.zsh, RichDemo.zsh))); XCTAssertEqual(p.sha256, Checksum.of(Data(RichDemo.zsh.utf8))); XCTAssertEqual(p.badge, "sha256:" + p.sha256.prefix(8)); XCTAssertTrue(p.isExactly(RichDemo.zsh)); XCTAssertFalse(p.isExactly(RichDemo.zsh + "\n")); XCTAssertFalse(p.isExactly(nil))
        XCTAssertEqual(PasteBlock(CodeBlock(.zsh, "abc"))?.sha256, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "the published value for abc")
        XCTAssertNil(PasteBlock(CodeBlock(.swift, "let a = 1"))); XCTAssertNil(PasteBlock(CodeBlock(.other, "just words"))); XCTAssertNotNil(PasteBlock(CodeBlock(.other, "# first\nbrew install x"))); XCTAssertNil(PasteBlock(CodeBlock(.other, "git = 1 = 2")))
    }
    func testDecisionReceipts() {
        func r(_ t: String, replied: Double? = nil) -> DecisionReceipt { var m = message(t); m.decision = true; m.stored = 100; m.replied = replied; return DecisionReceipt(m) }
        for (t, s) in [("Approved: ship it", .approved), ("Approve?", .open), ("Not approved yet", .declined), ("Rejected", .declined), ("Approval comes later", .recorded), ("Keep cedar", .recorded), ("Which one?", .open), ("Plan\n**Status:** declined", .declined), ("Go ahead with 1.2.0", .approved)] as [(String, DecisionReceipt.Status)] { XCTAssertEqual(r(t).status, s, t) }
        let a = r("Which one?", replied: 250); XCTAssertEqual(a.status, .answered); XCTAssertEqual(a.at, 250); XCTAssertEqual(r("Keep").at, 100); XCTAssertEqual(a.by, "Sam"); XCTAssertEqual(r("Go with v1.2.0 at 0a1b2c3d4e5f, not 1.2").refs, ["v1.2.0", "0a1b2c3d"])
    }
    func testTheQueueKeepsItsOrderAndSkipsWhatWasRefused() throws {
        var o = Outbox(); for t in ["a", "b", "c"] { var d = Draft(); d.text = t; o.add(Queued(thread: "strategist", name: "Sam", draft: d, queued: 1)) }; XCTAssertEqual(o.next?.draft.text, "a"); o.refuse(o.items[0].id, "no"); XCTAssertEqual(o.next?.draft.text, "b"); o.refuse(o.items[0].id, nil); XCTAssertEqual(o.next?.draft.text, "a")
        o.add(o.items[1]); XCTAssertEqual(o.items.count, 3, "the same message waits once"); XCTAssertEqual(try JSONDecoder().decode(Outbox.self, from: JSONEncoder().encode(o)), o); o.remove(o.items[0].id); XCTAssertEqual(o.items.map(\.draft.text), ["b", "c"])
    }
}
