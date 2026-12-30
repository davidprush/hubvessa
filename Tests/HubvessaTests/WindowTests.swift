// Draws the window in every theme and three sizes from made-up messages. Set HUBVESSA_RENDERS to keep the pictures.
// With HUBVESSA_SCREEN set too, the standard-size pictures are taken from the screen, over a coloured test backdrop, so macOS's real blur is in them.
import XCTest
import SwiftUI
@testable import HubvessaCore
@testable import HubvessaUI

@MainActor final class WindowTests: ModelCase {
    static let sizes: [(String, CGSize)] = [("standard", CGSize(width: 1400, height: 780)), ("large", CGSize(width: 1920, height: 1080)), ("smallest", CGSize(width: 1200, height: 700))]
    func picture(_ m: AppModel, _ name: String, _ size: CGSize, then act: ((NSView) -> Void)? = nil) async throws -> NSBitmapImageRep {
        _ = NSApplication.shared; Fits.spills = []
        let v = NSHostingView(rootView: RootView(m, lights: true).frame(width: size.width, height: size.height))
        let win = NSWindow(contentRect: CGRect(origin: CGPoint(x: -9000, y: -9000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false; win.contentView = v; v.frame.size = size; v.layoutSubtreeIfNeeded()
        for _ in 0..<8 { try await Task.sleep(for: .milliseconds(40)); v.layoutSubtreeIfNeeded() }
        if let act { act(v); for _ in 0..<8 { try await Task.sleep(for: .milliseconds(40)); v.layoutSubtreeIfNeeded() } }
        let k = 1.5, r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * k), pixelsHigh: Int(size.height * k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        r.size = size; v.cacheDisplay(in: v.bounds, to: r); XCTAssertEqual(v.fittingSize, size, "\(name) does not fit the window"); XCTAssertEqual(Fits.spills, [], "\(name) has a column that spills over")
        let env = ProcessInfo.processInfo.environment
        if let out = env["HUBVESSA_RENDERS"], env["HUBVESSA_SCREEN"] != nil, size == Self.sizes[0].1 { try await onScreen(m, "\(out)/\(name).png", size) }
        else if let out = env["HUBVESSA_RENDERS"] {
            try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
            try (r.converting(to: .sRGB, renderingIntent: .default) ?? r).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
        }
        win.orderOut(nil); win.contentView = nil
        return r
    }
    func onScreen(_ m: AppModel, _ file: String, _ size: CGSize) async throws {
        let screen = try XCTUnwrap(NSScreen.screens.first).frame, at = CGPoint(x: 200, y: 140)
        let back = NSWindow(contentRect: screen, styleMask: [.borderless], backing: .buffered, defer: false), win = NSWindow(contentRect: CGRect(origin: at, size: size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        for w in [back, win] { w.isReleasedWhenClosed = false; w.level = .floating }
        let light = !m.palette.dark, tints: [(Color, UnitPoint)] = light ? [(Color(red: 0.56, green: 0.72, blue: 1), .topLeading), (Color(red: 0.85, green: 0.7, blue: 1), .topTrailing), (Color(red: 0.62, green: 0.89, blue: 0.87), .bottomTrailing), (Color(red: 1, green: 0.76, blue: 0.83), .bottomLeading)] : [(Color(red: 0.23, green: 0.36, blue: 0.86), .topLeading), (Color(red: 0.56, green: 0.27, blue: 0.79), .topTrailing), (Color(red: 0.06, green: 0.55, blue: 0.55), .bottomTrailing), (Color(red: 0.76, green: 0.27, blue: 0.42), .bottomLeading)]
        back.contentView = NSHostingView(rootView: ZStack { light ? Color(red: 0.93, green: 0.93, blue: 0.98) : Color(red: 0.1, green: 0.12, blue: 0.22); ForEach(0..<4, id: \.self) { RadialGradient(colors: [tints[$0].0, .clear], center: tints[$0].1, startRadius: 0, endRadius: 1000) } })
        win.titlebarAppearsTransparent = true; win.titleVisibility = .hidden; for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { win.standardWindowButton(b)?.isHidden = true }
        win.contentView = NSHostingView(rootView: RootView(m, lights: true).frame(width: size.width, height: size.height).ignoresSafeArea())
        back.orderFrontRegardless(); win.orderFrontRegardless(); defer { for w in [win, back] { w.orderOut(nil); w.contentView = nil } }
        try await Task.sleep(for: .milliseconds(900)); XCTAssertEqual(win.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]), light ? .aqua : .darkAqua)
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-R\(Int(at.x)),\(Int(screen.height - at.y - size.height)),\(Int(size.width)),\(Int(size.height))", file]; try p.run(); while p.isRunning { try await Task.sleep(for: .milliseconds(50)) }; XCTAssertEqual(p.terminationStatus, 0)
    }
    /// A picture counts only when each part of the window has something drawn on it, on the theme's own background.
    func check(_ r: NSBitmapImageRep, _ name: String, _ p: Palette) {
        func rgb(_ x: Int, _ y: Int) -> Int { r.colorAt(x: x, y: y).map { Int($0.redComponent * 31) << 10 | Int($0.greenComponent * 31) << 5 | Int($0.blueComponent * 31) } ?? 0 }
        for (i, b) in [(0.0, 0.12, 0.17, 0.95), (0.2, 0.2, 0.6, 0.9), (0.72, 0.2, 1.0, 0.9), (0.0, 0.0, 1.0, 0.1), (0.0, 0.965, 1.0, 1.0)].enumerated() {
            var seen = Set<Int>()
            for y in stride(from: Int(b.1 * Double(r.pixelsHigh)), to: Int(b.3 * Double(r.pixelsHigh)), by: 5) { for x in stride(from: Int(b.0 * Double(r.pixelsWide)), to: Int(b.2 * Double(r.pixelsWide)), by: 5) { seen.insert(rgb(x, y)) } }
            XCTAssertGreaterThan(seen.count, 6, "\(name) region \(i) looks empty")
        }
        guard !p.native else { // the material shows through, so only light or dark can be told
            let at = r.converting(to: .sRGB, renderingIntent: .default)!.colorAt(x: 600, y: 204)!, y = (at.redComponent + at.greenComponent + at.blueComponent) / 3
            XCTAssertTrue(p.dark ? y < 0.35 : y > 0.75, "\(name) background is \(y)"); return
        }
        let c = NSColor(p.win).usingColorSpace(.sRGB)!, at = r.converting(to: .sRGB, renderingIntent: .default)!.colorAt(x: 600, y: 204)!
        XCTAssertEqual(c.redComponent, at.redComponent, accuracy: 0.03, name); XCTAssertEqual(c.blueComponent, at.blueComponent, accuracy: 0.03, name)
    }
    func testMessagesAndSettingsInEveryThemeAtEverySize() async throws {
        let m = try model(demo: true); await m.refresh()
        for (look, theme) in [(Preferences.Look.dark, "dark"), (.light, "light"), (.huddy, "huddy"), (.slate, "slate")] { for (n, s) in Self.sizes { for t in [Tab.messages, .settings] {
            m.setLook(look); m.tab = t; let name = "\(theme)-\(t.rawValue)\(n == "standard" ? "" : "-" + n)"
            check(try await picture(m, name, s), name, m.palette)
        } } }
    }
    /// NSApp's appearance is changed here only, in this test's own process. System must follow it while the window is open.
    func testSystemIsTheDefaultAndFollowsMacOS() async throws {
        _ = NSApplication.shared; let m = try model(demo: true); await m.refresh(); XCTAssertEqual(m.prefs.look, .system)
        let was = NSApp.appearance, watch = Appearance(m); defer { NSApp.appearance = was; withExtendedLifetime(watch) {} }
        for (name, look, theme) in [("light", NSAppearance.Name.aqua, Palette.light), ("dark", .darkAqua, .dark), ("light", .aqua, .light)] {
            NSApp.appearance = NSAppearance(named: look); for _ in 0..<40 where m.palette != theme { try await Task.sleep(for: .milliseconds(25)) }
            XCTAssertEqual(m.palette, theme); XCTAssertEqual(m.themeName, "System · macOS \(name)")
            for t in [Tab.messages, .settings] { m.tab = t; let n = "system-macos-\(name)-\(t.rawValue)"; check(try await picture(m, n, Self.sizes[0].1), n, theme) }
            m.setLook(.huddy); XCTAssertEqual(m.palette, .huddy); m.setLook(.system); XCTAssertEqual(m.palette, theme)
        }
    }
    func testReturnSendsAndOptionReturnStartsALine() async throws {
        _ = NSApplication.shared; let m = try model(); await m.refresh(); m.typed = "Sent with Return"
        let size = Self.sizes[0].1, v = NSHostingView(rootView: RootView(m).frame(width: size.width, height: size.height)), win = NSWindow(contentRect: CGRect(origin: CGPoint(x: -9000, y: -9000), size: size), styleMask: [.titled], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false; win.contentView = v; win.makeKeyAndOrderFront(nil); defer { win.orderOut(nil); win.contentView = nil }
        try await Task.sleep(for: .milliseconds(300))
        func fields(_ x: NSView) -> [NSTextField] { (x as? NSTextField).map { [$0] } ?? x.subviews.flatMap(fields) }
        let f = try XCTUnwrap(fields(v).first { $0.stringValue == "Sent with Return" }); XCTAssertTrue(win.makeFirstResponder(f))
        try await Task.sleep(for: .milliseconds(200)); f.currentEditor()?.selectedRange = NSRange(location: f.stringValue.utf16.count, length: 0)
        func press(_ flags: NSEvent.ModifierFlags) { win.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!) }
        press(.option); try await Task.sleep(for: .milliseconds(200)); XCTAssertTrue(m.shown.isEmpty); XCTAssertTrue(m.typed.contains("\n"), "Option-Return starts a line"); m.typed = "Sent with Return"; try await Task.sleep(for: .milliseconds(200))
        press([]); for _ in 0..<20 where m.shown.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(m.shown.map(\.body), ["Sent with Return"]); XCTAssertEqual(m.typed, "")
    }
    func testOtherStatesDraw() async throws {
        for look in [Preferences.Look.dark, .light, .huddy] {
        link?.on = true; let m = try model(demo: true); m.drafts = Drafts(); m.setLook(look); await m.refresh(); let size = Self.sizes[2].1, end = look == .huddy ? "" : "-" + look.rawValue
        m.typed = "This stays while \(HubNames.machine) is away."; let f = folder.appending(path: "seed-list.csv"); try Data("seed".utf8).write(to: f); m.attach([f]); link.on = false; await m.deliver(); XCTAssertFalse(m.online); _ = try await picture(m, "state-not-connected" + end, size)
        m.tab = .settings; m.link = .offline(HubLink.explain("Host key verification failed.", "a-rather-long-name.local")); _ = try await picture(m, "state-settings-not-connected" + end, size); link.on = true
        m.openPlan(.planning); _ = try await picture(m, "state-later-planning" + end, size); m.openFleet(.view3D); _ = try await picture(m, "state-later-3d-view" + end, size); m.openFleet(.graph); _ = try await picture(m, "state-later-graph" + end, size)
        m.tab = .messages; await m.refresh(); m.problem = nil; m.query = "planting"; m.found = try hub.search("planting"); _ = try await picture(m, "state-search" + end, size)
        m.dialog = Dialog(title: "Replace reuse-map.md?", text: "A file with this name is already in Hubvessa.", ok: "Replace", bad: true, action: nil); _ = try await picture(m, "state-replace" + end, size)
        let empty = AppModel(files: LocalFiles(folder.appending(path: "new")), mac: Demo.mac, connect: { HubLink($0, keys: []) }); empty.setLook(look); await empty.refresh(); _ = try await picture(empty, "state-first-open" + end, size)
        XCTAssertTrue(empty.link != .online)
        }
    }
}
