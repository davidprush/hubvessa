// 2.0.0, stage A: names that follow the hub, a hub on this Mac, the store's third form, a checked helper update, and records with other headings.
import XCTest
@testable import HubvessaCore
@testable import HubvessaUI

final class HubNameTests: Scratch {
    override func tearDown() { HubNames.current = .packaged(); super.tearDown() }
    func testNamesFollowTheStoreThatIsOpen() throws {
        let was = HubNames.current; HubNames.current = HubProfile(machine: "Greenhouse", bot: "Gardener", key: "gardener"); let s = try store(); try s.add(message("Beds?")); try s.add(Message(thread: "gardener", from: .bot, name: "Gardener", body: "Cedar"))
        HubNames.current = was; XCTAssertNotEqual(HubNames.key, "gardener"); let t = try MessageStore(s.folder); XCTAssertEqual(HubNames.bot, "Gardener"); XCTAssertEqual(HubNames.key, "gardener"); XCTAssertEqual(try t.snapshot(for: .owner, thread: "gardener").messages.map(\.from), [.owner, .bot]); XCTAssertEqual(try t.unread(for: .owner).count, 1)
        var c = HubCard(machine: "Shed"); c.shell = true; try c.write(folder); _ = try MessageStore(s.folder); XCTAssertEqual(HubNames.machine, "Shed"); XCTAssertEqual(HubCard.read(folder), c)
    }
    func testOnlyUsableNames() {
        let now = HubNames.current
        for p in [HubProfile(machine: "", bot: "A", key: "a"), .init(machine: "A", bot: "a\nb", key: "a"), .init(machine: "A", bot: "B", key: "owner"), .init(machine: "A", bot: "B", key: "A b"), .init(machine: String(repeating: "x", count: 41), bot: "B", key: "b")] { HubNames.current = p; XCTAssertEqual(HubNames.current, now) }
        XCTAssertEqual(try JSONDecoder().decode(Side.self, from: Data("\"anyone\"".utf8)), .bot); XCTAssertNil(Side(rawValue: "anyone")); XCTAssertEqual(try String(decoding: JSONEncoder().encode(Side.bot), as: UTF8.self), "\"\(HubNames.key)\"")
    }
    func testAnEditionCanCarryItsNames() throws {
        let f = folder.appending(path: "profile.json"); try Data(#"{"machine":"Studio","bot":"Atlas","key":"atlas"}"#.utf8).write(to: f)
        XCTAssertEqual(HubProfile.packaged(["HUBVESSA_PROFILE": f.path]).bot, "Atlas"); try Data("{}".utf8).write(to: f); XCTAssertEqual(HubProfile.packaged(["HUBVESSA_PROFILE": f.path, "X": ""]).machine.isEmpty, false)
    }
}
final class StoreThreeTests: Scratch {
    /// Takes a store of this version back to what 1.2.0 leaves.
    func earlier() throws -> [Message] {
        let s = try store(), a = try s.receive(file: write("beds.md", "cedar")); var m = message("Look", files: [a]); m.decision = true; try s.add(m); try s.react(m.id, "👍", by: .bot, name: HubNames.bot); try s.add(message("Good", .bot, to: m.id))
        let was = try s.snapshot(for: .owner, thread: HubNames.key).messages
        for q in ["DROP TABLE extras", "DROP TABLE wakes", "UPDATE meta SET value=2 WHERE key='schema'"] { try s.sql.run(q) }
        return was
    }
    func write(_ n: String, _ t: String) throws -> URL { let u = folder.appending(path: n); try Data(t.utf8).write(to: u); return u }
    func testAStoreFrom120IsKeptBeforeItIsAddedTo() throws {
        let was = try earlier(), copy = folder.appending(path: "backups/messages-before-schema-3.sqlite"); XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
        let s = try store(); XCTAssertEqual(try s.schema, 3); XCTAssertEqual(try s.snapshot(for: .owner, thread: HubNames.key).messages, was, "messages, files, receipts and reactions are the same")
        XCTAssertEqual(try Checksum.of(file: s.path(was[0].files[0])), was[0].files[0].sha256); XCTAssertEqual(try s.sql.query("SELECT value FROM meta WHERE key='version'") { $0.int(0) }, [1], "helpers from 0.6.0 on still open it")
        let q = try SQL(copy.path, readOnly: true); XCTAssertEqual(try q.query("SELECT COUNT(*) FROM messages") { $0.int(0) }, [2]); XCTAssertEqual(try q.query("SELECT value FROM meta WHERE key='schema'") { $0.int(0) }, [2]); XCTAssertThrowsError(try q.run("DELETE FROM messages"))
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: copy.path)[.posixPermissions] as? Int, 0o600); let sum = try Checksum.of(file: copy); _ = try store(); XCTAssertEqual(try Checksum.of(file: copy), sum)
    }
    func testWithoutRoomForTheCopyNothingIsChanged() throws {
        _ = try earlier(); try Data("x".utf8).write(to: folder.appending(path: "backups")); XCTAssertThrowsError(try store()) { XCTAssertTrue($0.localizedDescription.contains("not changed")) }
        let q = try SQL(folder.appending(path: "store/messages.sqlite").path); XCTAssertEqual(try q.query("SELECT value FROM meta WHERE key='schema'") { $0.int(0) }, [2]); XCTAssertEqual(try q.query("SELECT 1 FROM sqlite_master WHERE name='extras'") { $0.int(0) }, [])
    }
    func testANewStoreNeedsNoCopy() throws { _ = try store(); XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appending(path: "backups").path)) }
}
final class HelperFileTests: Scratch {
    func helper(_ n: String, _ body: String) throws -> URL { let u = folder.appending(path: n); try Data("#!/bin/sh\n\(body)\n".utf8).write(to: u); return u }
    func testTheHelperIsCheckedPlacedAndTheEarlierOneKept() async throws {
        let s = HubShell(.onThisMac()), d = folder.appending(path: "it's here/bin/hubvessactl").path, one = try HelperFile(helper("one", "echo 1.9.0")), two = try HelperFile(helper("two", "echo \(HelperVersion.current)"))
        let a = try await one.install(s, at: d); XCTAssertEqual(a, .init(changed: true, kept: nil, version: "1.9.0")); let same = try await one.install(s, at: d); XCTAssertEqual(same, .init(changed: false, kept: nil, version: "1.9.0"))
        let b = try await two.install(s, at: d); XCTAssertEqual(b.version, HelperVersion.current); XCTAssertEqual(try Checksum.of(file: URL(fileURLWithPath: d)), two.sha256); XCTAssertEqual(try Checksum.of(file: URL(fileURLWithPath: XCTUnwrap(b.kept))), one.sha256)
        let bad = try HelperFile(helper("bad", "exit 3")); do { _ = try await bad.install(s, at: d); XCTFail() } catch { XCTAssertTrue(error.localizedDescription.contains("nothing was changed")) }
        XCTAssertEqual(try Checksum.of(file: URL(fileURLWithPath: d)), two.sha256); XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: (d as NSString).deletingLastPathComponent).filter { $0.contains(".new-") }, [])
    }
    func testAHubOnThisMacNeedsNoSSH() async throws {
        let bin = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appending(path: "hubvessactl"), a = Address.onThisMac(bin.path); XCTAssertNil(a.problem); XCTAssertEqual(a.commands(keys: [folder]), [[bin.path, "serve"]])
        let none = HubLink(.onThisMac(folder.appending(path: "none").path)); do { _ = try await none.call(Request(.hello)); XCTFail() } catch { XCTAssertTrue(error is Unreachable); XCTAssertTrue(error.localizedDescription.contains("no hub yet")) }
        let link = HubLink(commands: [["/usr/bin/env", "HUBVESSA_STORE=\(folder.path)/store", bin.path, "serve"]], place: "this Mac"); defer { link.close() }
        var q = Request(.send); q.message = message("From this Mac"); let r = try await link.call(q); XCTAssertEqual(r.message?.delivery, .stored); let h = try await link.call(Request(.hello)); XCTAssertEqual(h.helper, HelperVersion.current); XCTAssertEqual(h.names?.key, HubNames.key)
        var p = Preferences(); p.way = .mac; XCTAssertTrue(p.address.here); XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(p)).way, .mac)
    }
    func testAStepThatHangsIsStopped() async throws { do { _ = try await HubShell(.onThisMac()).run("exec sleep 30", within: 0.4); XCTFail() } catch { XCTAssertTrue(error.localizedDescription.contains("longer")) } }
}
final class ForgivingTests: Scratch {
    func day(_ t: String) -> Day { var d = Day(date: "2026-01-31", path: "x"); d.fill(Sheet(t)); return d }
    func map(_ t: String) -> Roadmap { var r = Roadmap(version: "1.0", title: "x", path: "x", changed: 0); r.fill(Sheet(t)); return r }
    func testTheStandardDayReadsExactlyAsBefore() {
        let d = day("# Day\n\n## Plan\n- [x] Beds · 9:00\n- [ ] Soil\n\n## Decisions waiting\n- Which wood?\n\n## Waiting on \(HubNames.bot)\n- A list\n\n## Note\nA dry week.\n\n## Log\n- 09:10 started\n")
        XCTAssertEqual(d.items, [PlanItem(text: "Beds", note: "9:00", done: true), PlanItem(text: "Soil", note: "", done: false)]); XCTAssertEqual(d.decisions, ["Which wood?"]); XCTAssertEqual(d.waiting, ["A list"]); XCTAssertEqual(d.note, "A dry week."); XCTAssertEqual(d.log, ["09:10 started"]); XCTAssertNil(d.unread)
    }
    func testOtherHeadingsAreRead() {
        let d = day("# Saturday\n## ✅ **Completed:**\n* Beds built · by noon\n+ not mixed\n## In Progress\n1. Soil\n2) Seeds\n### Later today\n• Water\n## To Do\n- [x] Order twine\n- Paint\n## Needs You\n- Which wood?\n## Waiting on the Coordinator\n- A list\n## Summary\nDry.\n## Timeline\n- 09:10 started\n## Weather\nSunny\n")
        XCTAssertEqual(d.items.map { "\($0.done ? "x" : "-")\($0.text)|\($0.note)" }, ["xOrder twine|", "-Paint|", "-Soil|", "-Seeds|", "-Water|", "xBeds built|by noon", "xnot mixed|"]); XCTAssertEqual(d.decisions, ["Which wood?"]); XCTAssertEqual(d.waiting, ["A list"]); XCTAssertEqual(d.note, "Dry."); XCTAssertEqual(d.log, ["09:10 started"]); XCTAssertEqual(d.unread, ["Weather"], "what no list shows is named, not lost")
    }
    func testTheStandardHeadingWinsAndNothingIsGuessed() {
        let d = day("## Completed\n- Old\n## Plan\n- [ ] New\n## Undone things\n- x\n"); XCTAssertEqual(d.items.map(\.text), ["New"]); XCTAssertEqual(d.unread, ["Completed", "Undone things"]); XCTAssertEqual(day("## Plan\n- Just text · note\n").items, [PlanItem(text: "Just text", note: "note", done: false)])
        XCTAssertEqual(day("## Plan\n```\n# not a heading\n```\n- [ ] Still in the plan\n").items.map(\.text), ["Still in the plan"])
    }
    func testRoadmapsWithOtherHeadingsAndColumns() {
        let r = map("# Garden\n## Completed\n- [x] **Beds**: four of them\n- Fence\n## Active Workstreams\n### Soil\nStatus: testing\nMix it.\n- compost\n### Seeds\n## Parked\n| Name | Why |\n|---|---|\n| Pond | too deep |\n## Projects\n| Status | Project | Next | Owner |\n|---|---|---|---|\n| now | Garden \\| plan | water | Sam |\n## Ideas\n- bees\n")
        XCTAssertEqual(r.stages.map { "\($0.title)/\($0.status)/\($0.summary)" }.map { $0.replacingOccurrences(of: "Status: testing ", with: "") }, ["Soil/testing/Mix it.", "Seeds/in progress/", "Pond/later/too deep", "Beds/done/four of them", "Fence/done/"]); XCTAssertEqual(r.stages[0].points, ["compost"])
        XCTAssertEqual(r.projects, [Project(name: "Garden | plan", state: "now", changed: "", next: "water")]); XCTAssertEqual(r.unread, ["Ideas"])
        let s = map("## Stages\n### Stage 1 · Beds\nStatus: done\n- one\n## Projects\n| A | B | C | D |\n|---|---|---|---|\n| p | s | c | n |\n## Notes\n- n\n## Completed\n- not a stage\n"); XCTAssertEqual(s.stages.map(\.title), ["Beds"]); XCTAssertEqual(s.stages[0].label, "Stage 1"); XCTAssertEqual(s.projects, [Project(name: "p", state: "s", changed: "c", next: "n")]); XCTAssertEqual(s.notes, ["n"])
    }
    func testARoadmapWithoutANumberIsReadOnlyAlone() throws {
        let h = HubFolder(folder), d = folder.appending(path: "hub/roadmap"); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        try Data("# Garden 3.1\n## Done\n- Beds\n".utf8).write(to: d.appending(path: "ROADMAP.md")); XCTAssertEqual(Roadmap.read(h).map(\.version), ["3.1"]); let before = try Data(contentsOf: d.appending(path: "ROADMAP.md"))
        try Data("# G\n## Stages\n".utf8).write(to: d.appending(path: "roadmap-2.0.0.md")); XCTAssertEqual(Roadmap.read(h).map(\.version), ["2.0.0"]); XCTAssertEqual(try Data(contentsOf: d.appending(path: "ROADMAP.md")), before, "reading never rewrites a file")
    }
}
