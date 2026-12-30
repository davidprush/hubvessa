// Hubvessa 2.1.1: files added, renamed or removed show up without Refresh, and archive projects are discovered.
import XCTest
@testable import HubvessaCore
@testable import HubvessaUI

@MainActor final class FileSync211Tests: XCTestCase {
    nonisolated(unsafe) var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "hubvessa-211-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    func makeModel() async throws -> AppModel {
        let store = try MessageStore(folder.appending(path: "store"))
        try PolishDemo.fill(store)
        try Demo.fillHub(folder)
        let svc = Service(store, gauge: Demo.telemetry, wake: { .on })
        let m = AppModel(files: LocalFiles(folder.appending(path: "app")), mac: Demo.mac, connect: { _ in LocalHub(svc) })
        m.clock = { Demo.day }
        await m.refresh()
        m.openRecords(.files)
        await m.lookAtHub(now: true)
        return m
    }

    var hub: URL { folder.appending(path: "hub") }

    func testAddedFileAppearsWithoutRefresh() async throws {
        let m = try await makeModel()
        XCTAssertFalse(m.listings[""]?.files.contains { $0.name == "added-211.txt" } ?? true)
        try "new file".write(to: hub.appending(path: "added-211.txt"), atomically: true, encoding: .utf8)
        await m.lookAtHub()
        XCTAssertTrue(m.listings[""]?.files.contains { $0.name == "added-211.txt" } ?? false)
    }

    func testDeletedFileDropsGhostAndPreview() async throws {
        let m = try await makeModel()
        let f = hub.appending(path: "gone-211.txt")
        try "bye".write(to: f, atomically: true, encoding: .utf8)
        await m.lookAtHub()
        await m.pickFile("gone-211.txt")
        XCTAssertEqual(m.looked?.file.name, "gone-211.txt")
        try FileManager.default.removeItem(at: f)
        await m.lookAtHub()
        XCTAssertFalse(m.listings[""]?.files.contains { $0.name == "gone-211.txt" } ?? true)
        XCTAssertNil(m.file)
        XCTAssertNil(m.looked)
    }

    func testRenamedFileReplacesOldName() async throws {
        let m = try await makeModel()
        let a = hub.appending(path: "before-211.txt")
        try "name".write(to: a, atomically: true, encoding: .utf8)
        await m.lookAtHub()
        await m.pickFile("before-211.txt")
        try FileManager.default.moveItem(at: a, to: hub.appending(path: "after-211.txt"))
        await m.lookAtHub()
        let names = m.listings[""]?.files.map(\.name) ?? []
        XCTAssertFalse(names.contains("before-211.txt"))
        XCTAssertTrue(names.contains("after-211.txt"))
        XCTAssertNil(m.looked)
    }

    func testDeletedOpenFolderLeavesNoGhost() async throws {
        let m = try await makeModel()
        let dir = hub.appending(path: "open-211")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "inside".write(to: dir.appending(path: "note.txt"), atomically: true, encoding: .utf8)
        m.folder = "open-211"
        await m.openFolder("open-211")
        await m.pickFile("open-211/note.txt")
        XCTAssertNotNil(m.listings["open-211"])
        try FileManager.default.removeItem(at: dir)
        await m.lookAtHub()
        XCTAssertNil(m.listings["open-211"])
        XCTAssertEqual(m.folder, "")
        XCTAssertFalse(m.tree.contains { $0.0.path == "open-211" })
        XCTAssertNil(m.looked)
        XCTAssertNil(m.hubProblem)
    }

    func testDeletedFolderDropsCachedListing() async throws {
        let m = try await makeModel()
        let dir = hub.appending(path: "cached-211")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        await m.openFolder("cached-211")
        XCTAssertNotNil(m.listings["cached-211"])
        m.folder = ""
        try FileManager.default.removeItem(at: dir)
        await m.lookAtHub()
        XCTAssertNil(m.listings["cached-211"])
        XCTAssertFalse(m.listings[""]?.folders.contains { $0.name == "cached-211" } ?? true)
    }

    func testFleetCacheRefreshes() async throws {
        let m = try await makeModel()
        m.openFleet(.view3D)
        await m.lookAtHub(now: true)
        XCTAssertNotNil(m.listings[""])
        try "fleet".write(to: hub.appending(path: "fleet-211.txt"), atomically: true, encoding: .utf8)
        await m.lookAtHub()
        XCTAssertTrue(m.listings[""]?.files.contains { $0.name == "fleet-211.txt" } ?? false)
    }

    func testArchiveProjectsAreDiscovered() throws {
        let archive = folder.appending(path: "archive-root")
        try FileManager.default.createDirectory(at: archive.appending(path: "fresh-project"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folder.appending(path: "hub"), withIntermediateDirectories: true)
        let sources = ["folders": [["name": "archive", "path": archive.path]]]
        let data = try JSONSerialization.data(withJSONObject: sources)
        try data.write(to: folder.appending(path: "sources.json"))
        let h = HubFolder(folder)
        let root = try h.list("")
        XCTAssertTrue(root.folders.contains { $0.name == "fresh-project" })
        XCTAssertTrue(root.folders.contains { $0.name == "archive" })
        try "hello".write(to: archive.appending(path: "fresh-project/readme.md"), atomically: true, encoding: .utf8)
        let inside = try h.list("fresh-project")
        XCTAssertEqual(inside.files.map(\.name), ["readme.md"])
    }

    func testHubProblemFromHubCheckSurvivesFileSync() async throws {
        final class Control: @unchecked Sendable {
            private let lock = NSLock()
            private var failing: Set<Request.Op> = []
            func fail(_ ops: Set<Request.Op>) { lock.lock(); failing = ops; lock.unlock() }
            func fails(_ op: Request.Op) -> Bool { lock.lock(); defer { lock.unlock() }; return failing.contains(op) }
        }
        struct Switchable: Hub {
            let inner: any Hub
            let control: Control
            func call(_ q: Request) async throws -> Reply {
                if control.fails(q.op) { throw HubError("Test problem: \(q.op.rawValue)") }
                return try await inner.call(q)
            }
        }
        let store = try MessageStore(folder.appending(path: "store"))
        try PolishDemo.fill(store)
        try Demo.fillHub(folder)
        let svc = Service(store, gauge: Demo.telemetry, wake: { .on })
        let control = Control()
        let m = AppModel(files: LocalFiles(folder.appending(path: "app")), mac: Demo.mac, connect: { _ in Switchable(inner: LocalHub(svc), control: control) })
        m.clock = { Demo.day }
        await m.refresh()
        m.openRecords(.files)
        await m.lookAtHub(now: true)
        XCTAssertNil(m.hubProblem)

        control.fail([.records])
        await m.lookAtHub(now: true)
        XCTAssertEqual(m.hubProblem, "Test problem: records")

        try "banner".write(to: hub.appending(path: "banner-22.txt"), atomically: true, encoding: .utf8)
        await m.syncFiles()
        XCTAssertTrue(m.listings[""]?.files.contains { $0.name == "banner-22.txt" } ?? false)
        XCTAssertEqual(m.hubProblem, "Test problem: records")

        await m.refreshFleetListings()
        XCTAssertEqual(m.hubProblem, "Test problem: records")

        m.fileQuery = "banner"
        m.hits = FileHits()
        await m.syncFiles()
        XCTAssertTrue(m.hits?.hits.contains { $0.file.name == "banner-22.txt" } ?? false)
        XCTAssertEqual(m.hubProblem, "Test problem: records")
        control.fail([.records, .find])
        await m.syncFiles()
        XCTAssertEqual(m.hubProblem, "Test problem: records")
        m.fileQuery = ""
        m.hits = nil

        control.fail([])
        await m.lookAtHub(now: true)
        XCTAssertNil(m.hubProblem)

        control.fail([.find])
        m.fileQuery = "banner"
        m.hits = FileHits()
        await m.syncFiles()
        XCTAssertNil(m.hubProblem)
    }
}
