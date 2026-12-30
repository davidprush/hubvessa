// Hubvessa 2.2.0 polish tests: forgiving Markdown parser, Reminders storage & scheduling, Knowledge -> Scripts, hubProblem routing, and 2x Retina window-server captures.
import XCTest
import SwiftUI
import AppKit
@preconcurrency import UserNotifications
@testable import HubvessaCore
@testable import HubvessaUI

final class MockReminderCenter: ReminderCenter, @unchecked Sendable {
    private let lock = NSLock()
    private var _authorized = true
    private var _added: [UNNotificationRequest] = []
    private var _removed: [[String]] = []
    var authorized: Bool { get { lock.withLock { _authorized } } set { lock.withLock { _authorized = newValue } } }
    var added: [UNNotificationRequest] { lock.withLock { _added } }
    var removed: [[String]] { lock.withLock { _removed } }
    func requestAuthorization() async -> Bool { authorized }
    func add(_ request: UNNotificationRequest) async throws { lock.withLock { _added.append(request) } }
    func removePending(identifiers: [String]) { lock.withLock { _removed.append(identifiers) } }
}

@MainActor final class Polish220Tests: XCTestCase {
    nonisolated(unsafe) var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "hubvessa-220-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    var hubRoot: URL { folder.appending(path: "hub") }

    private func makeModel(center: MockReminderCenter = MockReminderCenter(), hubWrap: (@Sendable (any Hub) -> any Hub)? = nil) async throws -> (AppModel, Service, MockReminderCenter) {
        let store = try MessageStore(folder.appending(path: "store"))
        try PolishDemo.fill(store)
        try Demo.fillHub(folder)
        let svc = Service(store, gauge: Demo.telemetry, wake: { .on })
        let baseHub: any Hub = LocalHub(svc)
        let wired: any Hub = hubWrap?(baseHub) ?? baseHub
        let m = AppModel(files: LocalFiles(folder.appending(path: "app")), mac: Demo.mac, connect: { _ in wired })
        m.clock = { Demo.day }
        m.reminderScheduler = ReminderScheduler(center: center)
        await m.refresh()
        return (m, svc, center)
    }

    // MARK: 1. Forgiving Markdown parser

    func testRoadmapAcceptsAlternateHeadingsStandaloneAndAlongsideCanonical() throws {
        try Demo.fillHub(folder)
        let h = HubFolder(folder)
        // Existing canonical demo files still parse identically
        let canonical = Roadmap.read(h)
        XCTAssertEqual(canonical.map(\.version), ["2.1.0", "2.0.3", "2.0.0", "1.4.0"])
        XCTAssertEqual(canonical[0].stages.map(\.title), ["Sketches", "Reading corner", "Bed model", "Planting"])
        XCTAssertNil(canonical[0].unread)

        // Alternate headings only (Completed, In Progress, Active Workstreams, Done, Next)
        let alt = """
        # Garden Roadmap 3.0.0

        ## In Progress
        - Irrigation sensors: wiring the soil probes

        ## Active Workstreams
        - Cold frame: cedar lid hinges

        ## Next
        - Seed labels: laser-cut markers

        ## Completed
        - Compost bin: assembled and filled

        ## Done
        - Rain barrel: plumbed to downspout
        """
        try alt.write(to: hubRoot.appending(path: "roadmap/Garden-Roadmap-3.0.0.md"), atomically: true, encoding: .utf8)

        // Mixed: canonical Stages alongside alternate headings
        let mixed = """
        # Garden Roadmap 3.1.0

        ## Stages
        ### Stage 1 · Foundation
        Status: done
        Summary: Base frame complete

        ## Active Workstreams
        - Trellis build: cedar slats

        ## Next
        - Drip line: zone timers

        ## Completed
        - Shed roof: sealed
        """
        try mixed.write(to: hubRoot.appending(path: "roadmap/Garden-Roadmap-3.1.0.md"), atomically: true, encoding: .utf8)

        let parsed = Roadmap.read(h)
        let r30 = try XCTUnwrap(parsed.first { $0.version == "3.0.0" })
        XCTAssertNil(r30.unread, "all alternate roadmap headings must parse with zero unread headings")
        XCTAssertEqual(r30.stages.map(\.title), ["Irrigation sensors", "Cold frame", "Seed labels", "Compost bin", "Rain barrel"])
        XCTAssertEqual(r30.stages.map(\.status), ["in progress", "in progress", "next", "done", "done"])

        let r31 = try XCTUnwrap(parsed.first { $0.version == "3.1.0" })
        XCTAssertEqual(r31.stages.map(\.title), ["Foundation"], "canonical Stages heading wins when present")
        XCTAssertEqual(r31.stages.map(\.status), ["done"])
    }

    func testDayAcceptsAlternateHeadingsStandaloneAndAlongsideCanonical() throws {
        try Demo.fillHub(folder)
        let h = HubFolder(folder)
        // Existing canonical demo files still parse identically
        let canonical = Day.read(h)
        let d24 = try XCTUnwrap(canonical.first { $0.date == "2026-12-24" })
        XCTAssertEqual(d24.items.count, 8)
        XCTAssertEqual(d24.done, 3)
        XCTAssertNil(d24.unread)

        // Alternate headings only
        let alt = """
        # 2026-12-27

        ## In Progress
        - Check greenhouse vents

        ## Active Workstreams
        - Sort heirloom seeds

        ## Next
        - Order potting mix

        ## Completed
        - Sweep patio

        ## Done
        - Rinse watering cans
        """
        try alt.write(to: hubRoot.appending(path: "plans/daily/2026-12-27.md"), atomically: true, encoding: .utf8)

        // Mixed canonical Plan alongside alternate headings
        let mixed = """
        # 2026-12-28

        ## Plan
        - [x] Morning check
        - [ ] Measure north bed

        ## Next
        - Pack hand tools

        ## Completed
        - Oil pruning shears
        """
        try mixed.write(to: hubRoot.appending(path: "plans/daily/2026-12-28.md"), atomically: true, encoding: .utf8)

        let days = Day.read(h)
        let dayAlt = try XCTUnwrap(days.first { $0.date == "2026-12-27" })
        XCTAssertNil(dayAlt.unread, "all alternate day headings must parse with zero unread headings")
        XCTAssertEqual(dayAlt.items.count, 5)
        XCTAssertEqual(dayAlt.done, 2)
        XCTAssertEqual(dayAlt.items.map(\.text), ["Check greenhouse vents", "Sort heirloom seeds", "Order potting mix", "Sweep patio", "Rinse watering cans"])

        let dayMixed = try XCTUnwrap(days.first { $0.date == "2026-12-28" })
        XCTAssertEqual(dayMixed.items.map(\.text), ["Morning check", "Measure north bed"], "canonical Plan heading wins when present")
        XCTAssertEqual(dayMixed.done, 1)
    }

    // MARK: 2. Reminders storage & UserNotifications scheduling

    func testReminderStorageRoundTripAndReadOnlyEmptyHub() throws {
        let store = ReminderStore(hubRoot)
        XCTAssertEqual(store.list(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.folder.path), "reading empty reminders must not create folders")

        let later = Demo.day.timeIntervalSince1970 + 7200
        let sooner = Demo.day.timeIntervalSince1970 + 1800
        _ = try store.add(Reminder(id: "r-later", title: "Evening soak check", at: later, link: "https://example.com/soak"))
        let list = try store.add(Reminder(id: "r-sooner", title: "Run swap check", at: sooner, script: "scripts/check-swap.zsh"))
        XCTAssertEqual(list.map(\.id), ["r-sooner", "r-later"], "reminders sort chronologically")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.file.path))

        let toggled = try store.toggle("r-sooner")
        XCTAssertTrue(toggled.first { $0.id == "r-sooner" }?.done == true)

        let afterRemove = try store.remove("r-later")
        XCTAssertEqual(afterRemove.map(\.id), ["r-sooner"])
    }

    func testReminderSchedulingAndAppModelFlow() async throws {
        let (m, _, center) = try await makeModel()
        m.openPlan(.today)
        m.todayPick.list = 5
        m.reminderForm.title = "Verify build swap"
        m.reminderForm.when = "+30m"
        m.reminderForm.script = "scripts/check-swap.zsh"
        m.reminderForm.link = "https://example.com/checklist"
        await m.addReminder()

        XCTAssertNil(m.reminderProblem)
        XCTAssertEqual(m.reminders.count, 1)
        let saved = try XCTUnwrap(m.reminders.first)
        XCTAssertEqual(saved.title, "Verify build swap")
        XCTAssertEqual(saved.script, "scripts/check-swap.zsh")
        XCTAssertEqual(saved.link, "https://example.com/checklist")
        XCTAssertEqual(saved.at, Demo.day.timeIntervalSince1970 + 1800, accuracy: 1)

        XCTAssertEqual(center.added.count, 1)
        let req = try XCTUnwrap(center.added.first)
        XCTAssertEqual(req.identifier, ReminderScheduler.identifier(for: saved.id))
        XCTAssertEqual(req.content.title, "Verify build swap")
        XCTAssertTrue(req.content.body.contains("scripts/check-swap.zsh"))
        XCTAssertTrue(req.content.body.contains("https://example.com/checklist"))
        XCTAssertTrue(req.trigger is UNCalendarNotificationTrigger)

        // Past or done reminders are not scheduled
        let past = Reminder(id: "past", title: "Past", at: Demo.day.timeIntervalSince1970 - 60)
        XCTAssertNil(ReminderScheduler.makeRequest(for: past, now: Demo.day))
        await m.toggleReminder(saved)
        XCTAssertTrue(m.reminders[0].done)
        XCTAssertTrue(center.removed.flatMap { $0 }.contains(ReminderScheduler.identifier(for: saved.id)))

        await m.removeReminder(m.reminders[0])
        XCTAssertTrue(m.reminders.isEmpty)
    }

    // MARK: 3. Knowledge -> Scripts

    func testScriptsSectionListsShellFilesAndStagesIntoTerminalWithoutAutoRun() async throws {
        let (m, _, _) = try await makeModel()
        let dir = hubRoot.appending(path: "scripts")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let zshBody = "#!/bin/zsh\nsysctl vm.swapusage\necho ok\n"
        let shBody = "#!/bin/sh\ndate\n"
        try zshBody.write(to: dir.appending(path: "check-swap.zsh"), atomically: true, encoding: .utf8)
        try shBody.write(to: dir.appending(path: "daily-status.sh"), atomically: true, encoding: .utf8)
        try "not a shell script".write(to: dir.appending(path: "notes.txt"), atomically: true, encoding: .utf8)

        m.openKnowledge(.scripts)
        await m.lookAtHub(now: true)
        XCTAssertEqual(m.scripts.map(\.name), ["check-swap.zsh", "daily-status.sh"])
        XCTAssertEqual(m.scripts.map(\.language), [.zsh, .shell])

        let chosen = try XCTUnwrap(m.script)
        XCTAssertEqual(chosen.name, "check-swap.zsh")
        XCTAssertFalse(HighlightCache.tokens(CodeBlock(chosen.language, chosen.body)).isEmpty)

        // Copy via Clip
        let pb = NSPasteboard(name: .init("hubvessa-220-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        XCTAssertTrue(Clip.copy(chosen.body, to: pb))
        XCTAssertEqual(pb.string(forType: .string), zshBody)

        // Send to Terminal stages without trailing newline and opens drawer
        XCTAssertFalse(m.drawerOpen)
        m.sendToTerminal(CodeBlock(chosen.language, chosen.body), from: chosen)
        XCTAssertTrue(m.drawerOpen)
        let staged = try XCTUnwrap(m.desk.session.staged)
        XCTAssertEqual(staged.paste.text, "#!/bin/zsh\nsysctl vm.swapusage\necho ok")
        XCTAssertFalse(staged.paste.text.hasSuffix("\n"), "staged script must never auto-run")
        XCTAssertEqual(staged.origin.title, "scripts/check-swap.zsh")
    }

    // MARK: 4. hubProblem routing

    func testOpenFolderAndReadTelemetryNeverSetOrClearHubProblem() async throws {
        final class Control: @unchecked Sendable {
            private let lock = NSLock()
            private var failing: Set<Request.Op> = []
            func fail(_ ops: Set<Request.Op>) { lock.withLock { failing = ops } }
            func fails(_ op: Request.Op) -> Bool { lock.withLock { failing.contains(op) } }
        }
        struct Switchable: Hub {
            let inner: any Hub
            let control: Control
            func call(_ q: Request) async throws -> Reply {
                if control.fails(q.op) { throw HubError("Injected: \(q.op.rawValue)") }
                return try await inner.call(q)
            }
        }
        let control = Control()
        let (m, _, _) = try await makeModel { Switchable(inner: $0, control: control) }
        m.openRecords(.files)
        await m.lookAtHub(now: true)
        XCTAssertNil(m.hubProblem)

        // 1. Failing openFolder or readTelemetry must NOT set hubProblem
        control.fail([.list, .telemetry])
        await m.openFolder("roadmap")
        XCTAssertNil(m.hubProblem, "openFolder must not set hubProblem")
        await m.readTelemetry()
        XCTAssertNil(m.hubProblem, "readTelemetry must not set hubProblem")

        // 2. Hub check (.records) sets hubProblem
        control.fail([.records])
        await m.lookAtHub(now: true)
        XCTAssertEqual(m.hubProblem, "Injected: records")

        // 3. Succeeding openFolder and readTelemetry must NOT clear hubProblem
        await m.openFolder("roadmap")
        XCTAssertEqual(m.hubProblem, "Injected: records", "openFolder must not clear hubProblem")
        await m.readTelemetry()
        XCTAssertEqual(m.hubProblem, "Injected: records", "readTelemetry must not clear hubProblem")

        // 4. Hub check (.records) succeeding clears hubProblem
        control.fail([])
        await m.lookAtHub(now: true)
        XCTAssertNil(m.hubProblem)
    }

    // MARK: 5. Retina Light & Dark window-server captures (screencapture -l, never cacheDisplay)

    func testCapture220RendersWhenRequested() async throws {
        guard let outPath = ProcessInfo.processInfo.environment["HUBVESSA_RENDERS_220"], !outPath.isEmpty else { return }
        let outDir = URL(fileURLWithPath: outPath)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let (m, _, _) = try await makeModel()
        let dir = hubRoot.appending(path: "scripts")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "#!/bin/zsh\n# Check swap and memory headroom\nsysctl vm.swapusage\nvm_stat | head -n 5\n".write(to: dir.appending(path: "check-swap.zsh"), atomically: true, encoding: .utf8)
        try "#!/bin/sh\n# Daily hub status summary\ndate\necho \"Hub checks ready\"\n".write(to: dir.appending(path: "daily-status.sh"), atomically: true, encoding: .utf8)

        let remStore = ReminderStore(hubRoot)
        _ = try remStore.add(Reminder(id: "rem-1", title: "Review weekly garden plan", at: Demo.day.timeIntervalSince1970 + 3600, link: "https://example.com/plan"))
        _ = try remStore.add(Reminder(id: "rem-2", title: "Run morning swap check", at: Demo.day.timeIntervalSince1970 + 7200, script: "scripts/check-swap.zsh"))
        _ = try remStore.add(Reminder(id: "rem-3", title: "Archive completed sketches", at: Demo.day.timeIntervalSince1970 + 10800, done: true))

        m.openKnowledge(.scripts)
        await m.lookAtHub(now: true)

        let size = CGSize(width: 1400, height: 820)
        let win = NSWindow(contentRect: NSRect(origin: NSPoint(x: 80, y: 80), size: size), styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        let host = NSHostingView(rootView: RootView(m))
        host.frame = NSRect(origin: .zero, size: size)
        win.contentView = host
        win.makeKeyAndOrderFront(nil)
        defer { win.orderOut(nil); win.contentView = nil }

        func captureWindow(_ name: String) async throws {
            for _ in 0..<10 { try await Task.sleep(for: .milliseconds(60)); host.layoutSubtreeIfNeeded() }
            let shot = outDir.appending(path: "\(name).png")
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            proc.arguments = ["-x", "-o", "-l", String(win.windowNumber), shot.path]
            try proc.run()
            proc.waitUntilExit()
            XCTAssertEqual(proc.terminationStatus, 0, "screencapture failed for \(name)")
            XCTAssertTrue(FileManager.default.fileExists(atPath: shot.path))
        }

        for (look, label, appName) in [(Preferences.Look.light, "light", NSAppearance.Name.aqua), (.dark, "dark", .darkAqua)] {
            win.appearance = NSAppearance(named: appName)
            m.setLook(look)
            m.openKnowledge(.scripts)
            try await captureWindow("v220-scripts-\(label)")
            m.openPlan(.today)
            m.todayPick.list = 5
            try await captureWindow("v220-reminders-\(label)-v2")
        }
    }
}
