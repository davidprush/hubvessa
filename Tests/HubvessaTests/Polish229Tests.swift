import XCTest
@testable import HubvessaCore

final class Polish229Tests: XCTestCase {
    let fence = String(repeating: "\u{60}", count: 3)
    func map(_ t: String) -> Roadmap { var r = Roadmap(version: "9.9.9", title: "R 9.9.9", path: "roadmap/roadmap-9.9.9.md", changed: 0); r.fill(Sheet(t)); return r }
    func code(_ text: String, _ lang: String = "") -> String { "\(fence)\(lang)\n\(text)\n\(fence)\n" }

    func checkRoadmapWithoutDrops() -> Roadmap {
        map("# R 9.9.9\n## Stages\n- Plain stage\n## Projects\n- Plain project\n## Notes\n- Plain note\n")
    }

    func testRoadmapFlagsFencedCodeInsideAStage() throws {
        let r = map("# R 9.9.9\n## Stages\n### Stage 1 · First\n- RF_POINT\n" + code("RF_CODE_IN_STAGE"))
        XCTAssertEqual(r.unread, ["Code block"])
        XCTAssertEqual(r.stages.map(\.title), ["First"])
        XCTAssertEqual(r.stages.first?.points, ["RF_POINT"])
    }

    func testRoadmapFlagsFencedCodeDirectlyUnderStages() throws {
        let r = map("# R 9.9.9\n## Stages\n- RF_DIRECT\n" + code("RF_CODE_DIRECT", "sh") + "### Stage 1 · First\n- RF_SUB\n")
        XCTAssertEqual(r.unread, ["Code block"])
        XCTAssertEqual(r.stages.map(\.title), ["RF_DIRECT", "First"])
        XCTAssertEqual(r.stages.last?.points, ["RF_SUB"])
    }

    func testRoadmapFlagsFencedCodeInProjects() throws {
        let r = map("# R 9.9.9\n## Projects\n- RP_ONE\n" + code("RP_CODE"))
        XCTAssertEqual(r.unread, ["Code block"])
        XCTAssertEqual(r.projects.map(\.name), ["RP_ONE"])
    }

    func testRoadmapFlagsFencedCodeInNotes() throws {
        let r = map("# R 9.9.9\n## Notes\n- RN_ONE\n" + code("RN_CODE"))
        XCTAssertEqual(r.unread, ["Code block"])
        XCTAssertEqual(r.notes, ["RN_ONE"])
    }

    func testRoadmapFlagsFencedCodeUnderNext() throws {
        let r = map("# R 9.9.9\n## Next\n- RA_ONE\n" + code("RA_CODE"))
        XCTAssertEqual(r.unread, ["Code block"])
        XCTAssertEqual(r.stages.map(\.title), ["RA_ONE"])
    }

    func testRoadmapFlagsFrontMatter() throws {
        let text = "---\nversion: 9.9.9\ntitle: RMF_TITLE\nowner: RMF_OWNER\n---\n# R 9.9.9\n## Stages\n- RMF_STAGE\n"
        let r = map(text)
        XCTAssertEqual(r.unread, ["Front matter"])
        XCTAssertEqual(r.stages.map(\.title), ["RMF_STAGE"])

        let root = FileManager.default.temporaryDirectory.appending(path: "hub229-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appending(path: "hub/roadmap"), withIntermediateDirectories: true)
        try text.write(to: root.appending(path: "hub/roadmap/roadmap-9.9.9.md"), atomically: true, encoding: .utf8)
        let read = Roadmap.read(HubFolder(root))
        XCTAssertEqual(read.count, 1)
        XCTAssertEqual(read.first?.unread, ["Front matter"])
        XCTAssertEqual(read.first?.version, "9.9.9")
    }

    func testRoadmapFlagsFrontMatterAndSeveralCodeBlocksOnceAndLeavesPlainRoadmapUnflagged() throws {
        let both = map("---\nowner: RMF_OWNER\n---\n# R 9.9.9\n## Stages\n### Stage 1 · First\n~~~\nTILDE_CODE\n~~~\n## Projects\n### Details\n- Detail\n\(fence)\nUNCLOSED_CODE\n")
        XCTAssertEqual(both.unread, ["Front matter", "Code block"])
        XCTAssertNil(checkRoadmapWithoutDrops().unread)
    }
}
