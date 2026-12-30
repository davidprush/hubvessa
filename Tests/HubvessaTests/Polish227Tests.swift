import XCTest
@testable import HubvessaCore
@testable import HubvessaUI

final class Polish227Tests: XCTestCase {
    func day(_ t: String) -> Day { var d = Day(date: "2026-01-31", path: "x"); d.fill(Sheet(t)); return d }
    func map(_ t: String) -> Roadmap { var r = Roadmap(version: "1.0", title: "x", path: "x", changed: 0); r.fill(Sheet(t)); return r }
    func tempHub() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "hub227-\(UUID().uuidString)")
        for d in ["hub/plans/daily", "hub/roadmap", "hub/history"] { try FileManager.default.createDirectory(at: root.appending(path: d), withIntermediateDirectories: true) }
        return root
    }

    func testWaitingAndOtherListsKeepEveryBulletStyle() {
        let d = day("# D\n## Plan\n- A\n## Waiting on Reviewer\n- B\n+ C\n")
        XCTAssertEqual(d.waiting, ["B", "C"])
        let e = day("# D\n## Plan\n- A\n## Decisions waiting\n- One\n1. Two\n2) Three\n• Four\nProse five\n### Sixth group\n+ Six\n## Log\n- 09:00 start\n+ 10:00 middle\n1. 11:00 end\n## Note\n- First note line\n+ Second note line\n")
        XCTAssertEqual(e.decisions, ["One", "Two", "Three", "Four", "Prose five", "Sixth group", "Six"])
        XCTAssertEqual(e.log, ["09:00 start", "10:00 middle", "11:00 end"])
        XCTAssertEqual(e.note, "First note line Second note line")
    }

    func testPlanSubheadingsKeepTheirItems() {
        let d = day("# D\n## Plan\n- [ ] A\n### Morning\n- [x] B\n+ C\n### Afternoon\nD without a bullet\n")
        XCTAssertEqual(d.items.map(\.text), ["A", "Morning", "B", "C", "Afternoon", "D without a bullet"])
        XCTAssertEqual(d.items.map(\.done), [false, false, true, false, false, false])
        XCTAssertNil(d.unread)
    }

    func testRoadmapKeepsEveryNextPrioritiesRowAndMixedBullets() {
        let rows = (1...12).map { "| \($0 <= 6 ? "Next" : "Later") | Focus \($0) | Scope \($0) | Goal \($0) |" }.joined(separator: "\n")
        let r = map("# Master Roadmap 1.0\n## Next Priorities\n| Order | Focus | Scope | Goal |\n| --- | --- | --- | --- |\n\(rows)\n")
        XCTAssertEqual(r.stages.count, 12)
        XCTAssertEqual(r.stages.map(\.summary), (1...12).map { "Focus \($0) · Scope \($0) · Goal \($0)" })
        XCTAssertEqual(Set(r.stages.map(\.id)).count, 12, "every row has its own id")
        let list = map("## Stages\n- A\n+ B\n1. C\n")
        XCTAssertEqual(list.stages.map(\.title), ["A", "B", "C"])
        let points = map("## Stages\n### Stage 1 · Beds\nStatus: done\n- one\n+ two\n2. three\n")
        XCTAssertEqual(points.stages[0].points, ["one", "two", "three"])
        let notes = map("## Stages\n### Stage 1 · Beds\n- one\n## Notes\n- n1\n+ n2\n")
        XCTAssertEqual(notes.notes, ["n1", "n2"])
    }

    func testIntroTextAndInvalidUTF8AreFlagged() throws {
        let d = day("# Plan for the day\nIntro line under the title.\n## Plan\n- [ ] A\n")
        XCTAssertEqual(d.unread, ["Text under the title"])
        XCTAssertNil(day("# Plan for the day\n\n## Plan\n- [ ] A\n").unread)
        let r = map("# Roadmap 1.0\nIntro under the title.\n## Stages\n### Stage 1 · Beds\n- one\n")
        XCTAssertEqual(r.unread, ["Text under the title"])

        let root = try tempHub(); defer { try? FileManager.default.removeItem(at: root) }
        var bad = Data("# D\n## Plan\n- [ ] Caf".utf8); bad.append(0xFF); bad.append(Data("\n".utf8))
        try bad.write(to: root.appending(path: "hub/plans/daily/2026-01-30.md"))
        try Data("# D\n## Plan\n- [ ] Fine\n".utf8).write(to: root.appending(path: "hub/plans/daily/2026-01-31.md"))
        var badMap = Data("## Stages\n### Stage 1 · ".utf8); badMap.append(0xFE); badMap.append(Data("\n- one\n".utf8))
        try badMap.write(to: root.appending(path: "hub/roadmap/Master-Roadmap-1.0.0.md"))
        let days = Day.read(HubFolder(root))
        XCTAssertEqual(days.first { $0.date == "2026-01-30" }?.unread, ["This file is not valid UTF-8"])
        XCTAssertEqual(days.first { $0.date == "2026-01-30" }?.items.map(\.text), ["Caf\u{FFFD}"], "the readable text is still shown")
        XCTAssertNil(days.first { $0.date == "2026-01-31" }?.unread)
        XCTAssertEqual(Roadmap.read(HubFolder(root)).first?.unread, ["This file is not valid UTF-8"])
    }

    func testALinkThatLeadsOutsideTheHubIsNamed() throws {
        let root = try tempHub(); defer { try? FileManager.default.removeItem(at: root) }
        let outside = FileManager.default.temporaryDirectory.appending(path: "outside227-\(UUID().uuidString).md")
        defer { try? FileManager.default.removeItem(at: outside) }
        try "# D\n## Plan\n- [ ] Hidden\n".write(to: outside, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: root.appending(path: "hub/plans/daily/2026-01-29.md"), withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(at: root.appending(path: "hub/roadmap/Master-Roadmap-1.0.1.md"), withDestinationURL: outside)
        try "# D\n## Plan\n- [ ] Shown\n".write(to: root.appending(path: "hub/plans/daily/2026-01-31.md"), atomically: true, encoding: .utf8)
        let days = Day.read(HubFolder(root))
        XCTAssertEqual(days.first { $0.date == "2026-01-29" }?.unread, ["This file could not be read"])
        XCTAssertEqual(days.first { $0.date == "2026-01-31" }?.items.map(\.text), ["Shown"])
        XCTAssertEqual(Roadmap.read(HubFolder(root)).first { $0.version == "1.0.1" }?.unread, ["This file could not be read"])
    }

    /// Read-only copies of the real hub, when HUBVESSA_REAL_HUB names them. Writes the counts to HUBVESSA_PARSE_OUT.
    func testRealHubCopiesLoseNothing() throws {
        guard let real = ProcessInfo.processInfo.environment["HUBVESSA_REAL_HUB"] else { throw XCTSkip("Set HUBVESSA_REAL_HUB to read-only copies of the hub.") }
        let h = HubFolder(URL(fileURLWithPath: real))
        var out: [String] = []
        for d in Day.read(h) {
            out.append("day \(d.date): items \(d.items.count), decisions \(d.decisions.count), waiting \(d.waiting.count), log \(d.log.count), note \(d.note.isEmpty ? 0 : 1), unread \(d.unread ?? [])")
        }
        for r in Roadmap.read(h) {
            out.append("roadmap \(r.version) \((r.path as NSString).lastPathComponent): stages \(r.stages.count), projects \(r.projects.count), notes \(r.notes.count), unread \(r.unread ?? [])")
        }
        let storeDir = FileManager.default.temporaryDirectory.appending(path: "store227-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: storeDir) }
        let store = try MessageStore(storeDir)
        let entries = try Entry.read(h, store).filter { $0.source == "history.jsonl" }
        out.append("history: \(entries.count) entries, \(entries.filter { $0.kind == "unreadable" }.count) unreadable")
        let text = out.joined(separator: "\n") + "\n"
        print(text)
        if let o = ProcessInfo.processInfo.environment["HUBVESSA_PARSE_OUT"] { try text.write(toFile: o, atomically: true, encoding: .utf8) }
    }
}
