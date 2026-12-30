// The hub on HubMachine's side: what is read, and that nothing is written.
import XCTest
@testable import HubvessaCore

/// Every file and folder below a place, with its size, date, rights and contents.
func fingerprint(_ u: URL) throws -> [String: String] {
    var out: [String: String] = [:]
    for case let f as URL in FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil)! {
        let a = try FileManager.default.attributesOfItem(atPath: f.path), folder = a[.type] as? FileAttributeType == .typeDirectory
        out[f.path] = "\((a[.modificationDate] as! Date).timeIntervalSince1970) \(a[.posixPermissions]!) \(folder ? "folder" : try Checksum.of(file: f))"
    }
    return out
}
final class HubTests: Scratch {
    func hub() throws -> (HubFolder, Service, MessageStore) { let s = try store(); try Demo.fill(s, day: Demo.day); try Demo.fillHub(folder); let v = Service(s); return (v.hub, v, s) }
    func records(_ v: Service) throws -> Records { try XCTUnwrap(v.answer(Request(.records)).records) }

    func testRoadmapVersionsStagesAndProjects() throws {
        let r = try records(hub().1).roadmaps
        XCTAssertEqual(r.map(\.version), ["2.1.0", "2.0.3", "2.0.0", "1.4.0"]); XCTAssertEqual(r[0].stages.map(\.title), ["Sketches", "Reading corner", "Bed model", "Planting"]); XCTAssertEqual(r[0].stages.map(\.label), ["Stage 1", "Stage 2", "Stage 3", "Stage 4"])
        XCTAssertEqual(r[0].stages[1].status, "in progress"); XCTAssertEqual(r[0].stages[1].depends, "Stage 1 sketches"); XCTAssertEqual(r[0].stages[1].points.count, 4); XCTAssertEqual(r[0].stages[1].done, ""); XCTAssertEqual(r[0].stages[0].done, "every bed is drawn and measured.")
        XCTAssertEqual(r[0].projects.map(\.name), ["Planner", "Seed Shelf", "Rain Log", "Bed Model", "Tool Shed"]); XCTAssertEqual(r[0].projects[4].next, "your release decision"); XCTAssertEqual(r[0].notes.count, 3)
    }
    func testVersionTenIsNewerThanNine() throws {
        let (h, _, _) = try hub(); try "# Later\n## Notes\n- x".write(to: h.root.appending(path: "roadmap/Garden-Roadmap-2.10.0.md"), atomically: true, encoding: .utf8)
        XCTAssertEqual(Roadmap.read(h).first?.version, "2.10.0")
    }
    func testTheDailyChecklist() throws {
        let d = try records(hub().1).days; XCTAssertEqual(d.map(\.date), ["2026-12-21", "2026-12-22", "2026-12-23", "2026-12-24", "2026-12-25"])
        let x = d[3]; XCTAssertEqual(x.items.count, 8); XCTAssertEqual(x.done, 3); XCTAssertEqual(x.items[0], PlanItem(text: "Morning rain check", note: "done 8:05 AM", done: true)); XCTAssertEqual(x.items[3], PlanItem(text: "Review the reading corner", note: "high", done: false))
        XCTAssertEqual(x.decisions.count, 2); XCTAssertEqual(x.waiting.count, 2); XCTAssertEqual(x.log.count, 3); XCTAssertTrue(x.note.hasPrefix("The sketches are ready"))
    }
    func testHistoryJoinsEventsAndDecisionsNewestFirst() throws {
        let (h, v, s) = try hub(), r = try records(v)
        XCTAssertEqual(r.entries, 12); XCTAssertEqual(r.history.map(\.when), r.history.map(\.when).sorted(by: >)); XCTAssertEqual(r.history.filter { $0.source == "Messages" }.map(\.event).sorted(), ["Cedar for the beds.", "Good. Keep the planting list read-only for now."])
        var q = Request(.history); q.text = "GREENHOUSE sprays"; XCTAssertEqual(v.answer(q).entries?.map(\.event), ["No sprays in the greenhouse"]); q.text = "nothing-like-this"; XCTAssertEqual(v.answer(q).entries, [])
        // A damaged line is shown as unreadable; the rest still shows.
        let f = h.root.appending(path: "history/history.jsonl"); try (String(contentsOf: f, encoding: .utf8) + "{broken\n").write(to: f, atomically: true, encoding: .utf8); XCTAssertEqual(try Entry.read(h, s).count, 13); XCTAssertEqual(try Entry.read(h, s).filter { $0.kind == "unreadable" }.count, 1)
    }
    func testRulesAndSkills() throws {
        let r = try records(hub().1), u = try XCTUnwrap(r.rules)
        XCTAssertEqual([u.standing.count, u.gates.count, u.deny.count, u.approve.count], [5, 4, 3, 3]); XCTAssertEqual(u.hard, "No sprays shall ever be used in the greenhouse."); XCTAssertEqual(u.gates[0], Rule(name: "Change the plan", meaning: "Sam", note: "stays waiting"))
        XCTAssertEqual(r.skills.count, 5); let s = try XCTUnwrap(r.skills.first { $0.name == "Label a plant" }); XCTAssertEqual(s.usedBy, [HubNames.bot, "Builders"]); XCTAssertEqual(s.version, "3"); XCTAssertEqual(s.changes.count, 3); XCTAssertEqual(r.proposals.map(\.state), ["waiting"])
    }
    func testAnEmptyHubIsNotAnError() throws {
        let v = Service(try store()), r = try records(v); XCTAssertEqual(r, Records()); XCTAssertEqual(v.answer(Request(.list)).listing, Listing(path: "")); XCTAssertEqual(v.hub.find("x"), FileHits()); XCTAssertFalse(FileManager.default.fileExists(atPath: v.hub.root.path), "looking does not create the folder")
    }
    func testUnchangedRecordsAreNotSentAgain() throws {
        let (h, v, s) = try hub(); var q = Request(.records); let a = v.answer(q); q.mark = a.mark; let b = v.answer(q); XCTAssertNil(b.records); XCTAssertEqual(a.mark, b.mark)
        try "# T\n## Plan\n- [ ] New".write(to: h.root.appending(path: "plans/daily/2026-12-26.md"), atomically: true, encoding: .utf8); XCTAssertNotNil(v.answer(q).records)
        q.mark = v.answer(q).mark; try s.add(Message(thread: "decisions", from: .owner, name: "Sam", body: "New decision", decision: true)); XCTAssertNotNil(v.answer(q).records)
    }

    /// No request behind the read-only tabs leaves a trace in the hub, its other folders, or the message store.
    func testEveryHubRequestLeavesHubMachineUnchanged() throws {
        let (h, v, _) = try hub(), other = folder.appending(path: "archive"), jobs = folder.appending(path: "jobs")
        for d in [other, jobs] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        try "old note about marigolds".write(to: other.appending(path: "old.md"), atomically: true, encoding: .utf8); try "{\"command\":\"swift test\",\"started\":\"2026-12-24T14:00:00Z\",\"cwd\":\"/x/planner/repo\"}".write(to: jobs.appending(path: "j1.json"), atomically: true, encoding: .utf8)
        try JSONEncoder().encode(["folders": [["name": "archive", "path": other.path]]]).write(to: folder.appending(path: "sources.json"))
        func shut(_ on: Bool) throws { for case let f as URL in FileManager.default.enumerator(at: h.root, includingPropertiesForKeys: [.isDirectoryKey])! where try f.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true { try FileManager.default.setAttributes([.posixPermissions: on ? 0o500 : 0o700], ofItemAtPath: f.path) } }
        try shut(true); defer { try? shut(false) }
        let before = try fingerprint(folder)
        for op in [Request.Op.records, .history, .list, .look, .piece, .find, .telemetry] { for p in ["", "roadmap", "roadmap/Garden-Roadmap-2.1.0.md", "plans/daily/2026-12-24.md", "history/history.jsonl", "rules/rules.md", "skills/labels/SKILL.md", "archive/old.md", "missing.md", "../store"] {
            var q = Request(op); q.path = p; q.text = "marigolds"; q.data = Data("changed".utf8); q.name = "changed"; q.sha256 = "0"; q.offset = 0; q.id = UUID().uuidString; q.decision = true; q.pinned = true; _ = v.answer(q)
        } }
        let after = try fingerprint(folder); XCTAssertEqual(Set(before.keys), Set(after.keys)); // SQLite's shared lock page (-shm) moves whenever anyone reads; the messages and their log do not.
        for (k, x) in before where !k.hasSuffix("-shm") { XCTAssertEqual(after[k], x, k) }
    }
    func testTheHubsSourceHasNoWritingCalls() throws {
        let src = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Sources/HubvessaCore")
        for f in ["Hub/HubFolder", "Hub/Sheet", "Hub/Records", "Roadmap/Roadmap", "Today/Day", "History/Entry", "Rules/Rules", "Skills/Skill", "Telemetry/Job", "Telemetry/Reading"] {
            let t = try String(contentsOf: src.appending(path: f + ".swift"), encoding: .utf8)
            for w in [".write(", "createFile", "createDirectory", "removeItem", "moveItem", "copyItem", "replaceItem", "setAttributes", "forWriting", "forUpdating", "O_WRONLY", "O_RDWR", "O_CREAT", "unlink(", "rename(", "Process(", "sql.run", "URLSession"] { XCTAssertFalse(t.contains(w), "\(f) has \(w)") }
        }
        XCTAssertEqual(Request.Op.allCases.map(\.rawValue).sorted(), ["approve", "board", "bots", "find", "flag", "get", "hello", "history", "hub", "library", "list", "look", "piece", "plans", "proposals", "propose", "put", "react", "read", "records", "reject", "reminders", "search", "send", "sync", "telemetry"], "a new request needs its own read-only check; react has testReactingNeverTouchesTheHub, library has testAnExportHoldsEverythingAndEveryFileIsListed; hub, bots and board have HubMoveTests, RosterTests and BoardTests")
    }
    func testNothingOutsideTheHubCanBeRead() throws {
        let (h, v, _) = try hub(), fm = FileManager.default, out = folder.appending(path: "outside.md"); try "private words".write(to: out, atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(at: h.root.appending(path: "roadmap/link.md"), withDestinationURL: out); try fm.createSymbolicLink(at: h.root.appending(path: "up"), withDestinationURL: folder)
        for n in [".hidden", "id_ed25519", "work_ed25519", "server.pem", "login.key", "credentials.json", ".env", "authorized_keys"] { try "private words".write(to: h.root.appending(path: "projects/\(n)"), atomically: true, encoding: .utf8) }
        for p in ["../outside.md", "roadmap/../../outside.md", "roadmap/link.md", "up/outside.md", out.path, "projects/.hidden", "projects/id_ed25519", "projects/work_ed25519", "projects/server.pem", "projects/login.key", "projects/credentials.json", "projects/.env", "projects/authorized_keys", "../store/messages.sqlite", "roadmap"] {
            for op in [Request.Op.look, .piece] { var q = Request(op); q.path = p; let r = v.answer(q); XCTAssertNotNil(r.error, p); XCTAssertNil(r.data, p); XCTAssertNil(r.look, p) }
        }
        XCTAssertEqual(try h.list("projects").files, []); XCTAssertEqual(h.find("private words").hits, []); XCTAssertFalse(try h.list("roadmap").files.contains { $0.name == "link.md" }); XCTAssertFalse(try h.list("").folders.contains { $0.name == "up" })
    }
    func testFullTextSearch() throws {
        let (h, _, _) = try hub(); XCTAssertEqual(h.find("MARIGOLDS bench").hits.map(\.file.path), ["projects/planner/reading-corner.md"]); XCTAssertEqual(h.find("marigold").hits.map(\.file.path).sorted(), ["downloads/seed-list.csv", "projects/planner/reading-corner.md"])
        XCTAssertEqual(h.find("rosemary").hits.first?.line, "Tomatoes every second day. Rosemary once a week."); XCTAssertEqual(h.find("watering-chart").hits.first?.line, "name matches"); XCTAssertEqual(h.find("rosemary cactus").hits, []); XCTAssertEqual(h.find("  ").hits, []); XCTAssertEqual(h.find("marigold", in: "projects").hits.count, 1); XCTAssertEqual(h.find("marigold", in: "../").hits, []); XCTAssertTrue(h.find("marigold").complete)
        XCTAssertFalse(h.find("marigold", seconds: -1).complete, "a search that ran out of time says so")
        let other = folder.appending(path: "archive/deep"); try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true); try "crème brûlée".write(to: other.appending(path: "a.txt"), atomically: true, encoding: .utf8)
        try JSONEncoder().encode(["folders": [["name": "archive", "path": folder.appending(path: "archive").path]]]).write(to: folder.appending(path: "sources.json")); XCTAssertEqual(h.find("creme BRULEE").hits.map(\.file.path), ["archive/deep/a.txt"])
    }
    func testDownloadsAreCheckedBySHA256() async throws {
        let (h, v, _) = try hub(), big = Data((0..<1_300_000).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 7) }), f = h.root.appending(path: "downloads/big.dmg"); try big.write(to: f)
        let link = LocalHub(v), look = try XCTUnwrap(h.look("downloads/big.dmg")).file; XCTAssertEqual(look.sha256, Checksum.of(big)); XCTAssertNil(try h.look("downloads/big.dmg").text)
        let a = Attachment(id: look.path, name: look.name, size: look.size, sha256: look.sha256!), out = folder.appending(path: "down"), before = try fingerprint(h.root)
        let got = try await Transfer.fetch(a, into: out, from: .piece, over: link); XCTAssertEqual(try Checksum.of(file: got), Checksum.of(big)); XCTAssertEqual(try fingerprint(h.root), before)
        // The file changes on HubMachine after it was chosen: the copy is refused and nothing is left behind.
        var other = big; other[700_000] ^= 1; try other.write(to: f); try FileManager.default.removeItem(at: got)
        do { try await Transfer.fetch(a, into: out, from: .piece, over: link); XCTFail("must not be saved") } catch { XCTAssertTrue(error.localizedDescription.contains("did not match its SHA-256")) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path), [])
        try Data().write(to: h.root.appending(path: "downloads/empty.txt")); let e = try h.look("downloads/empty.txt").file; let u = try await Transfer.fetch(Attachment(id: e.path, name: e.name, size: 0, sha256: e.sha256!), into: out, from: .piece, over: link); XCTAssertEqual(try Data(contentsOf: u), Data())
    }

    func testTelemetryReadsThisMacsSwapAndLoad() throws {
        let t = try XCTUnwrap(Service(store()).answer(Request(.telemetry)).telemetry), s = try XCTUnwrap(Reading.swapNow())
        XCTAssertEqual(Double(t.now.swap), Double(s.used), accuracy: 256 * 1_048_576); XCTAssertEqual(t.swap.last?.used, t.now.swap); XCTAssertLessThan(abs(t.now.at - Date().timeIntervalSince1970), 5)
        XCTAssertGreaterThan(t.now.memory, 0.02); XCTAssertLessThanOrEqual(t.now.memory, 1); XCTAssertTrue((0...1).contains(t.now.cpu)); XCTAssertEqual(t.now.memoryTotal, Int(ProcessInfo.processInfo.physicalMemory)); XCTAssertFalse(t.hasJobs)
        // The same number that sysctl prints.
        let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/sysctl"); p.arguments = ["vm.swapusage"]; p.standardOutput = o; try p.run(); let said = String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit()
        XCTAssertEqual(Double(try XCTUnwrap(Job.swap(in: said))), Double(s.used), accuracy: 256 * 1_048_576)
    }
    func testBuildAndSoakRecordsAreRead() throws {
        let (h, _, s) = try hub(), jobs = folder.appending(path: "jobs"), work = folder.appending(path: "work/rain-log"); for d in [jobs, work] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        func put(_ n: String, _ t: String) throws { try t.write(to: jobs.appending(path: n), atomically: true, encoding: .utf8) }
        let now = ISO8601DateFormatter().string(from: Date())
        try put("j1.json", "{\"command\":\"TOKEN=abc swift test -j 2\",\"cwd\":\"/x/planner/repo\",\"started\":\"\(now)\",\"pid\":1}"); try put("j1.exit", "0\n"); try put("j1.log", "total = 1024.00M  used = 512.00M  free = 512.00M\n")
        try put("j2.json", "{\"command\":\"cd /x/shed && scripts/build_dmg.sh\",\"cwd\":\"/tmp\",\"started\":\"\(now)\",\"pid\":\(getpid())}"); try put("j3.json", "{\"command\":\"swift build\",\"cwd\":\"/x/shed\",\"started\":\"\(now)\",\"stopped\":false}"); try put("j3.exit", "1"); try put("j4.json", "{\"command\":\"ls -la\",\"cwd\":\"/x\",\"started\":\"\(now)\"}"); try put("j5.json", "not json")
        try "a\nday 5: no gap\n".write(to: work.appending(path: "rain-soak.log"), atomically: true, encoding: .utf8)
        try JSONSerialization.data(withJSONObject: ["jobs": jobs.path, "soaks": [folder.appending(path: "work").path]]).write(to: folder.appending(path: "sources.json"))
        XCTAssertTrue(Job.failed("x\nExecuted 54 tests, with 1 failure (0 unexpected)")); XCTAssertTrue(Job.failed("EXIT 1\nswap")); XCTAssertFalse(Job.failed("EXIT 0\nExecuted 54 tests, with 0 failures")); XCTAssertEqual(Job.name("P=/tmp/x; cd $P && swift test", "/tmp"), "unnamed"); XCTAssertEqual(Job.name("swift test", "/x/shed/logs"), "shed")
        let j = Job.read(h); XCTAssertEqual(j.map(\.name), ["shed", "shed", "planner"]); XCTAssertEqual(j.map(\.state), ["exit 1", "running", "done"]); XCTAssertEqual(j.map(\.kind), ["build", "DMG", "tests"]); XCTAssertEqual(j[2].swap, 512 << 20)
        let t = Telemetry.read(h); XCTAssertEqual(t.soaks.map(\.last), ["day 5: no gap"]); XCTAssertEqual(t.soaks.map(\.state), ["recording"]); XCTAssertEqual(t.soaks.map(\.project), ["rain-log"]); XCTAssertTrue(t.swap.contains { $0.used == 512 << 20 })
        let sent = String(decoding: try JSONEncoder().encode(t), as: UTF8.self); XCTAssertFalse(sent.contains("TOKEN")); XCTAssertFalse(sent.contains(folder.lastPathComponent), "no command and no path leaves \(HubNames.machine)")
        XCTAssertEqual(try Entry.read(h, s).filter { $0.source == "build records" }.count, 3)
    }
    func testSwapIsNotedOnceAMinute() throws {
        let l = SwapLog(folder), t = Date().timeIntervalSince1970; l.note(5, at: t); l.note(6, at: t + 2); l.note(7, at: t + 90); XCTAssertEqual(l.since(t - 60).map(\.used), [5, 7])
        let v = Service(try store(), hub: HubFolder(folder.appending(path: "other"))); _ = v.answer(Request(.sync)); XCTAssertEqual(SwapLog(folder.appending(path: "other")).since(t - 60).count, 1)
    }
}
