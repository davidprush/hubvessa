import XCTest
@testable import HubvessaCore
@testable import HubvessaUI

final class Polish228Tests: XCTestCase {
    func day(_ t: String) -> Day { var d = Day(date: "2026-01-31", path: "x"); d.fill(Sheet(t)); return d }
    func map(_ t: String) -> Roadmap { var r = Roadmap(version: "1.0", title: "x", path: "x", changed: 0); r.fill(Sheet(t)); return r }
    func tempHub() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "hub228-\(UUID().uuidString)")
        for d in ["hub/plans/daily", "hub/roadmap", "hub/history"] { try FileManager.default.createDirectory(at: root.appending(path: d), withIntermediateDirectories: true) }
        return root
    }

    func testOlderHelperRecordsPayloadWithoutStageOrderOrNewFieldsDecodes() throws {
        let v220Json = """
        {
          "roadmaps": [
            {
              "version": "2.2.0",
              "title": "Garden Roadmap 2.2.0",
              "path": "roadmap/Garden-Roadmap-2.2.0.md",
              "changed": 1798120800,
              "stages": [
                {"label": "", "title": "Next", "status": "next", "summary": "First next row", "depends": "", "changes": "", "models": "", "done": "", "points": ["a"]},
                {"label": "", "title": "Next", "status": "next", "summary": "Second next row", "depends": "", "changes": "", "models": "", "done": "", "points": ["b"]},
                {"label": "", "title": "Later", "status": "later", "summary": "First later row", "depends": "", "changes": "", "models": "", "done": "", "points": []}
              ],
              "projects": [{"name": "Planner", "state": "active", "changed": "Dec 24", "next": "Check"}],
              "notes": ["Note one"]
            }
          ],
          "days": [
            {"date": "2026-12-24", "path": "plans/daily/2026-12-24.md", "items": [{"text": "Water herbs", "note": "", "done": false}], "decisions": [], "waiting": [], "note": "Clear", "log": []}
          ],
          "history": [
            {"id": "h1", "when": 1798120800, "project": "Planner", "kind": "note", "event": "Started", "by": "Strategist", "text": "Ok", "links": [], "source": "history.jsonl"}
          ],
          "entries": 1,
          "logs": ["history/history.jsonl"],
          "skills": [],
          "proposals": [],
          "scripts": [],
          "reminders": [
            {"id": "r1", "title": "Check rain gauge", "at": 1798124400, "done": false}
          ]
        }
        """
        let r = try JSONDecoder().decode(Records.self, from: Data(v220Json.utf8))
        XCTAssertEqual(r.roadmaps.count, 1)
        XCTAssertEqual(r.roadmaps[0].stages.count, 3)
        XCTAssertEqual(Set(r.roadmaps[0].stages.map(\.id)).count, 3, "colliding older-helper stages keep unique ids")
        XCTAssertEqual(r.days.count, 1)
        XCTAssertEqual(r.history.count, 1)
        XCTAssertEqual(r.reminders.count, 1)

        let v210Json = """
        {
          "roadmaps": [],
          "days": [],
          "history": [],
          "entries": 0,
          "logs": [],
          "skills": [],
          "proposals": []
        }
        """
        let r2 = try JSONDecoder().decode(Records.self, from: Data(v210Json.utf8))
        XCTAssertTrue(r2.scripts.isEmpty)
        XCTAssertTrue(r2.reminders.isEmpty)
    }

    func testHistoryFlagsOutsideSymlinkAndInvalidUTF8() throws {
        let root = try tempHub()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try MessageStore(root.appending(path: "store"))
        let outside = FileManager.default.temporaryDirectory.appending(path: "outside-history-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: outside) }
        try "{\"when\":\"2026-12-24T10:00:00Z\",\"event\":\"secret\"}\n".write(to: outside, atomically: true, encoding: .utf8)
        let link = root.appending(path: "hub/history/escape.jsonl")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)

        let badFile = root.appending(path: "hub/history/bad.jsonl")
        var raw = Data("{\"when\":\"2026-12-24T11:00:00Z\",\"event\":\"Good line\"}\n".utf8)
        raw.append(contentsOf: [0x7B, 0x22, 0x77, 0x68, 0x65, 0x6E, 0x22, 0x3A, 0x22, 0x32, 0x30, 0x32, 0x36, 0x2D, 0x31, 0x32, 0x2D, 0x32, 0x34, 0x54, 0x31, 0x32, 0x3A, 0x30, 0x30, 0x3A, 0x30, 0x30, 0x5A, 0x22, 0x2C, 0x22, 0x65, 0x76, 0x65, 0x6E, 0x74, 0x22, 0x3A, 0x22, 0xFF, 0xFE, 0x22, 0x7D, 0x0A])
        try raw.write(to: badFile)

        let entries = try Entry.read(HubFolder(root), store)
        XCTAssertFalse(entries.contains { $0.event == "secret" }, "outside symlink target is never read")
        XCTAssertTrue(entries.contains { $0.kind == "unreadable" && $0.source == "escape.jsonl" && $0.event.contains("could not be read") })
        XCTAssertTrue(entries.contains { $0.kind == "unreadable" && $0.source == "bad.jsonl" && $0.event.contains("not valid UTF-8") })
        XCTAssertTrue(entries.contains { $0.event == "Good line" })
    }

    func testRoadmapKeepsDirectStageBulletsStageProseAndBulletProjects() {
        let md = """
        # Garden Roadmap 2.3.0

        ## Stages
        - Direct bullet under stages
        ### Stage 1 · Beds
        Status: in progress
        Summary: Main summary
        Plain prose inside stage one.
        - First bullet point
        + Second bullet point

        ## Projects
        - Planner: active work
        + Seed Shelf — desk soak
        1. Rain Log
        """
        let r = map(md)
        XCTAssertEqual(r.stages.count, 2)
        XCTAssertEqual(r.stages[0].title, "Direct bullet under stages")
        XCTAssertEqual(r.stages[1].title, "Beds")
        XCTAssertEqual(r.stages[1].summary, "Main summary")
        XCTAssertEqual(r.stages[1].points, ["Plain prose inside stage one.", "First bullet point", "Second bullet point"])
        XCTAssertEqual(r.projects.map(\.name), ["Planner", "Seed Shelf", "Rain Log"])
        XCTAssertEqual(r.projects.map(\.next), ["active work", "desk soak", ""])
    }

    func testTodayFlagsCodeBlocksAndFrontMatterAndKeepsFakeFrontMatter() {
        let fence = String(repeating: "\u{60}", count: 3)
        let withCode = day("# Plan\n## Plan\n- [ ] Before\n\(fence)zsh\necho hi\n\(fence)\n- [ ] After\n")
        XCTAssertEqual(withCode.items.map(\.text), ["Before", "After"])
        XCTAssertEqual(withCode.unread, ["Code block"])

        let unclosedCode = day("# Plan\n## Plan\n- [ ] Before\n\(fence)zsh\necho hi\n")
        XCTAssertEqual(unclosedCode.items.map(\.text), ["Before"])
        XCTAssertEqual(unclosedCode.unread, ["Code block"])

        let realFM = day("---\ntitle: Daily\n---\n# Plan\n## Plan\n- [ ] A\n")
        XCTAssertEqual(realFM.items.map(\.text), ["A"])
        XCTAssertEqual(realFM.unread, ["Front matter"])

        let fakeFM = day("---\nNot real front matter\n- Keep me\n---\n## Plan\n- [ ] A\n")
        XCTAssertEqual(fakeFM.items.map(\.text), ["A"])
        XCTAssertTrue(fakeFM.unread?.contains("Text under the title") == true)

        let unclosedFM = day("---\ntitle: Unclosed\n## Plan\n- [ ] A\n")
        XCTAssertEqual(unclosedFM.items.map(\.text), ["A"])
        XCTAssertTrue(unclosedFM.unread?.contains("Text under the title") == true)
    }
}
