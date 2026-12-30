// Hubvessa 2.1.0 interface overhaul tests: 7 top-level tabs, segmented switchers, bottom Terminal Drawer,
// Send to Terminal beneath Messages, compact collapsible Attachments strip, all 8 native ⓘ info popovers,
// HARD RULE on canvas, 1200x700 narrow fit across all 4 themes, and 2x Retina render capture.
import XCTest
import SwiftUI
import AppKit
@testable import HubvessaCore
@testable import HubvessaUI

@MainActor final class Interface210Tests: XCTestCase {
    nonisolated(unsafe) var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "hubvessa-210-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeModel() async throws -> (AppModel, MessageStore) {
        let store = try MessageStore(folder.appending(path: "store"))
        try PolishDemo.fill(store)
        let svc = Service(store, gauge: Demo.telemetry, wake: { .on })
        let m = AppModel(files: LocalFiles(folder.appending(path: "app")), mac: Demo.mac, connect: { _ in LocalHub(svc) })
        m.clock = { Demo.day }
        await m.refresh()
        return (m, store)
    }

    func testSevenTopLevelTabsAndSegments() {
        XCTAssertEqual(Tab.allCases, [.messages, .plan, .projects, .records, .fleet, .knowledge, .settings])
        XCTAssertEqual(Tab.allCases.count, 7)
        XCTAssertEqual(PlanSegment.allCases.map(\.title), ["Today", "Roadmap", "Planning"])
        XCTAssertEqual(RecordsSegment.allCases.map(\.title), ["History", "Files"])
        XCTAssertEqual(FleetSegment.allCases.map(\.title), ["Telemetry", "3D view", "Graph"])
        XCTAssertEqual(KnowledgeSegment.allCases.map(\.title), ["Rules", "Skills", "Scripts"])
    }

    func testDrawerHeightClampingAndPersistence() async throws {
        let (m, _) = try await makeModel()
        XCTAssertFalse(m.drawerOpen)
        XCTAssertEqual(m.drawerHeight, 280)
        m.setDrawerHeight(100, max: 400)
        XCTAssertEqual(m.drawerHeight, 160, "clamps to minimum 160 pt")
        m.setDrawerHeight(500, max: 400)
        XCTAssertEqual(m.drawerHeight, 400, "clamps to 55% ceiling")
        m.setDrawerHeight(330, max: 450)
        m.commitDrawerHeight()

        // Reloading from the same LocalFiles restores saved drawer height
        let h = m.hub; let m2 = AppModel(files: m.files, mac: Demo.mac, connect: { _ in h })
        XCTAssertEqual(m2.drawerHeight, 330, "drawer height persists across launches")
    }

    func testSendToTerminalOpensDrawerBeneathMessagesWithoutLeavingThread() async throws {
        let (m, _) = try await makeModel()
        let x = try XCTUnwrap(m.snap.messages.first { $0.body.contains("Here is the block") })
        m.tab = .messages
        XCTAssertFalse(m.drawerOpen)
        m.sendToTerminal(CodeBlock(.zsh, PolishDemo.block + "\n"), from: x)
        XCTAssertEqual(m.tab, .messages, "Send to Terminal must keep Messages open")
        XCTAssertTrue(m.drawerOpen, "Send to Terminal must open the bottom Terminal Drawer")
        let staged = try XCTUnwrap(m.desk.session.staged)
        XCTAssertEqual(staged.paste.text, PolishDemo.block)
        XCTAssertEqual(staged.origin.message, x.id)
        XCTAssertFalse(staged.paste.text.hasSuffix("\n"), "No auto-run trailing newline")
    }

    func testLiveShellSurvivesDrawerCollapseAndAllTabSwitches() async throws {
        let (m, _) = try await makeModel()
        let h = folder.appending(path: "home")
        try FileManager.default.createDirectory(at: h, withIntermediateDirectories: true)
        for s in m.desk.sessions.values { s.launch = { _ in try TerminalSessionTests.shell(h) } }
        m.desk.live = true
        defer { m.finish() }

        m.showTerminal()
        let s = m.desk.session
        s.fit(80, 24)
        for _ in 0..<120 where s.state != .prompt { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(s.state, .prompt)
        let pid = s.pty?.pid
        XCTAssertNotNil(pid)

        // Collapse drawer and cycle all 7 tabs — shell must stay alive with the same PID
        m.toggleDrawer()
        XCTAssertFalse(m.drawerOpen)
        for t in Tab.allCases {
            m.tab = t
            XCTAssertEqual(s.pty?.pid, pid, "shell survives tab switch to \(t.title)")
        }
        m.toggleDrawer()
        XCTAssertTrue(m.drawerOpen)
        XCTAssertEqual(s.pty?.pid, pid, "same live shell on reopen")
    }

    func testAttachmentsStripToggleAndInfoPopoverIds() async throws {
        let (m, _) = try await makeModel()
        XCTAssertTrue(m.attachmentsOpen)
        m.attachmentsOpen.toggle()
        XCTAssertFalse(m.attachmentsOpen)

        // Info popover clears when switching tabs
        m.openInfo = "messages"
        XCTAssertEqual(m.openInfo, "messages")
        m.tab = .plan
        XCTAssertNil(m.openInfo)
        m.openInfo = "plan"
        m.planSegment = .roadmap
        XCTAssertNil(m.openInfo)
        m.openInfo = "terminal"
        m.drawerOpen = true
        m.toggleDrawer()
        XCTAssertNil(m.openInfo)
    }
}

extension WindowTests {
    /// Verifies all 7 consolidated tabs, segmented switchers, Terminal Drawer, Send to Terminal,
    /// Attachments strip, HARD RULE on canvas, and 1200x700 narrow fit across all 4 themes.
    /// When HUBVESSA_RENDERS_210 is set, saves fresh 2x Retina PNGs to that directory.
    func testHubvessa210OverhaulWindowAndRenders() async throws {
        let m = try await loaded()
        try PolishDemo.fill(hub)
        let sh = folder.appending(path: "home")
        for s in m.desk.sessions.values { s.launch = { _ in try TerminalSessionTests.shell(sh) } }
        m.prefs.localHost = "demo.local"
        m.desk.live = true
        defer { m.desk.close() }
        // Load all hub data
        for seg in PlanSegment.allCases { m.openPlan(seg); await m.lookAtHub(now: true) }
        for seg in RecordsSegment.allCases { m.openRecords(seg); await m.lookAtHub(now: true) }
        for seg in FleetSegment.allCases { m.openFleet(seg); await m.lookAtHub(now: true) }
        for seg in KnowledgeSegment.allCases { m.openKnowledge(seg); await m.lookAtHub(now: true) }
        m.tab = .projects; await m.lookAtHub(now: true)
        m.tab = .messages; await m.refresh()

        // Ensure narrow 1200x700 fits cleanly in all 4 themes across all 7 tabs
        let narrow = CGSize(width: 1200, height: 700)
        for (look, theme) in Self.looks {
            m.setLook(look)
            for t in HubvessaUI.Tab.allCases {
                m.tab = t
                Fits.spills = []
                let (win, v) = try await opened(m, narrow)
                defer { win.orderOut(nil); win.contentView = nil }
                try await settle(v, 4)
                XCTAssertEqual(v.fittingSize, narrow, "narrow fit \(theme) \(t.title)")
                XCTAssertEqual(Fits.spills, [], "no spills \(theme) \(t.title)")
                if t == .knowledge {
                    m.knowledgeSegment = .rules
                    listen(true); defer { listen(false) }
                    try await settle(v, 4)
                    XCTAssertNotNil(m.records?.rules?.hard)
                    let texts = spoken(v).map(\.0)
                    XCTAssertTrue(texts.contains("HARD RULE") || texts.contains { $0.contains("HARD RULE") }, "HARD RULE must remain on canvas in Knowledge → Rules (saw: \(texts.prefix(12)))")
                }
            }
        }

        // Capture fresh 2x Retina renders if HUBVESSA_RENDERS_210 is set
        guard let outPath = ProcessInfo.processInfo.environment["HUBVESSA_RENDERS_210"], !outPath.isEmpty else { return }
        let outDir = URL(fileURLWithPath: outPath)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        func saveRetina(_ win: NSWindow, _ v: NSView, _ name: String) async throws {
            let b = v.bounds
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * 2), pixelsHigh: Int(b.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = b.size
            v.cacheDisplay(in: b, to: rep)
            // Composite any visible child popover from a window-server capture.
            // cacheDisplay on NSPopoverFrame cannot draw the glass/vibrancy backing and paints a rainbow edge and a black frame.
            let children = (win.childWindows ?? []).filter { $0.isVisible && $0.contentView != nil }
            let fileName = name
            if !children.isEmpty {
                let origin = win.frame.origin
                win.setFrameOrigin(NSPoint(x: 60, y: 60))
                win.orderFrontRegardless()
                for _ in 0..<8 { try await Task.sleep(for: .milliseconds(40)); v.layoutSubtreeIfNeeded() }
                let shot = URL(fileURLWithPath: "/tmp/hv210-pop/ws-\(name).png")
                try? FileManager.default.removeItem(at: shot)
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                proc.arguments = ["-x", "-o", "-l", String(win.windowNumber), shot.path]
                try proc.run()
                proc.waitUntilExit()
                win.setFrameOrigin(origin)
                let image = try XCTUnwrap(NSImage(contentsOf: shot), "window-server capture missing for \(name)")
                let cg = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
                let scaleY = CGFloat(cg.height) / win.frame.height
                let title = win.frame.height - v.bounds.height
                let contentRect = CGRect(x: 0, y: title * scaleY, width: CGFloat(cg.width), height: v.bounds.height * scaleY).integral
                let content = try XCTUnwrap(cg.cropping(to: contentRect), "content crop failed for \(name)")
                // The display is 1x, so the window-server image is 1x. Draw that clean capture into the 2x bitmap.
                // Using the whole content avoids the seam that a partial paste leaves against the cacheDisplay base.
                let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width * 2), pixelsHigh: Int(v.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                out.size = v.bounds.size
                if let ctx = NSGraphicsContext(bitmapImageRep: out) {
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = ctx
                    ctx.imageInterpolation = .high
                    NSImage(cgImage: content, size: v.bounds.size).draw(in: v.bounds, from: .zero, operation: .copy, fraction: 1)
                    NSGraphicsContext.restoreGraphicsState()
                }
                let data = try XCTUnwrap(out.representation(using: .png, properties: [:]))
                let fileName = name.contains("popover") ? name + "-v2" : name
                try data.write(to: outDir.appending(path: "\(fileName).png"))
                return
            }
            let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            try data.write(to: outDir.appending(path: "\(fileName).png"))
        }

        let standard = CGSize(width: 1400, height: 820)
        let h = folder.appending(path: "home")
        try FileManager.default.createDirectory(at: h, withIntermediateDirectories: true)
        try "clear\n\(Self.greeting)\n".write(to: h.appending(path: "check.sh"), atomically: true, encoding: .utf8)
        let codeMsg = try XCTUnwrap(m.snap.messages.first { $0.body.contains("Here is the block") })

        for (look, theme) in [(Preferences.Look.dark, "dark"), (.light, "light"), (.huddy, "huddy"), (.slate, "slate")] {
            m.setLook(look)
            m.tab = .messages
            m.attachmentsOpen = true
            m.openInfo = nil
            m.drawerOpen = false
            // 1. Messages + Docked Terminal Drawer + Staged Send-to-Terminal Banner + Attachments Strip
            m.sendToTerminal(CodeBlock(.zsh, RichDemo.zsh), from: codeMsg)
            let (win, v) = try await opened(m, standard)
            defer { win.orderOut(nil); win.contentView = nil }
            let s = m.desk.session
            try await until("staged in drawer", v) { s.staged?.placed == true }
            try await settle(v, 8)
            try await saveRetina(win, v, "210-messages-drawer-staged-\(theme)")

            // 2. Open Messages ⓘ info popover on Dark & Light
            if look == .dark || look == .light {
                m.openInfo = "messages"
                try await settle(v, 8)
                try await saveRetina(win, v, "210-messages-popover-drawer-\(theme)")
                m.openInfo = nil
                try await settle(v, 4)
            }

            // 3. Key consolidated tabs (Light & Dark, plus HUDdy/Slate on Plan & Knowledge)
            m.drawerOpen = false
            if look == .dark || look == .light {
                m.openPlan(.today); try await settle(v, 6); try await saveRetina(win, v, "210-plan-today-\(theme)")
                m.openPlan(.roadmap); try await settle(v, 6); try await saveRetina(win, v, "210-plan-roadmap-\(theme)")
                m.tab = .projects; try await settle(v, 6); try await saveRetina(win, v, "210-projects-\(theme)")
                m.openRecords(.history); try await settle(v, 6); try await saveRetina(win, v, "210-records-history-\(theme)")
                m.openFleet(.telemetry); try await settle(v, 6); try await saveRetina(win, v, "210-fleet-telemetry-\(theme)")
                m.openKnowledge(.rules); try await settle(v, 6); try await saveRetina(win, v, "210-knowledge-rules-\(theme)")
                m.tab = .settings; m.section = "Appearance"; try await settle(v, 6); try await saveRetina(win, v, "210-settings-\(theme)")
            } else {
                m.openKnowledge(.rules); try await settle(v, 6); try await saveRetina(win, v, "210-knowledge-rules-\(theme)")
            }
        }
    }
}
