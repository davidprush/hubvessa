// 0.6.0: clean section titles, Markdown and code in both bubbles, pictures, the picture viewer, pasting, and a long thread.
// Set HUBVESSA_RETINA to a folder to keep the two-times pictures drawn here.
import XCTest
import SwiftUI
import UniformTypeIdentifiers
@testable import HubvessaCore
@testable import HubvessaUI

extension WindowTests {
    static let looks: [(Preferences.Look, String)] = [(.dark, "dark"), (.light, "light"), (.huddy, "huddy"), (.slate, "slate")]
    /// A window off the screen that stays open while the test uses it.
    func opened(_ m: AppModel, _ size: CGSize) async throws -> (NSWindow, NSView) {
        _ = NSApplication.shared; Fits.spills = []
        let v = NSHostingView(rootView: RootView(m, lights: true).frame(width: size.width, height: size.height)), win = NSWindow(contentRect: CGRect(origin: CGPoint(x: -9000, y: -9000), size: size), styleMask: [.titled], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false; win.contentView = v; v.frame.size = size; win.makeKeyAndOrderFront(nil); try await settle(v, 10); return (win, v)
    }
    func settle(_ v: NSView, _ n: Int = 8) async throws { for _ in 0..<n { try await Task.sleep(for: .milliseconds(40)); v.layoutSubtreeIfNeeded() } }
    func bitmap(_ v: NSView, _ k: Double = 2) -> NSBitmapImageRep {
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width * k), pixelsHigh: Int(v.bounds.height * k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        r.size = v.bounds.size; v.cacheDisplay(in: v.bounds, to: r); let c = r.converting(to: .sRGB, renderingIntent: .default) ?? r; c.size = v.bounds.size; return c
    }
    func keep(_ r: NSBitmapImageRep, _ name: String) throws {
        guard let out = ProcessInfo.processInfo.environment["HUBVESSA_RETINA"] else { return }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true); try r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/v120-\(name).png"))
    }
    /// Solid squares in the theme's cyan, 7 points on a side: what used to stand before every section title.
    func squares(_ r: NSBitmapImageRep, _ p: Palette) -> [CGPoint] {
        let k = Double(r.pixelsWide) / r.size.width, c = NSColor(p.cy).usingColorSpace(.sRGB)!, want = [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }, w = r.pixelsWide, h = r.pixelsHigh, n = r.samplesPerPixel, row = r.bytesPerRow, d = r.bitmapData!
        func hit(_ x: Int, _ y: Int) -> Bool { guard x >= 0, y >= 0, x < w, y < h else { return false }; let o = y * row + x * n; return (0..<3).allSatisfy { abs(Int(d[o + $0]) - want[$0]) < 14 } }
        var out: [CGPoint] = []; let side = Int(6 * k), most = Int(8.5 * k)
        // Looks at every fourth dot, and measures outwards from each one in the right colour.
        for y in stride(from: 1, to: h, by: 4) { for x in stride(from: 1, to: w, by: 4) where hit(x, y) {
            var l = x, r = x, t = y, b = y
            while x - l <= most, hit(l - 1, y) { l -= 1 }; while r - l <= most, hit(r + 1, y) { r += 1 }; while y - t <= most, hit(x, t - 1) { t -= 1 }; while b - t <= most, hit(x, b + 1) { b += 1 }
            guard (side...most).contains(r - l + 1), (side...most).contains(b - t + 1), hit(l, t), hit(r, t), hit(l, b), hit(r, b) else { continue }
            // Solid all through: a letter such as m reaches its corners too, now that text can be in a wider face.
            let inside = (r - l - 1) * (b - t - 1); guard (t + 1..<b).reduce(0, { n, v in n + (l + 1..<r).filter { hit($0, v) }.count }) * 10 >= inside * 9 else { continue }
            let at = CGPoint(x: (Double(l) / k).rounded(), y: (Double(t) / k).rounded()); if !out.contains(at) { out.append(at) }
        } }
        return out
    }
    func rich(plan: Bool = true) async throws -> AppModel {
        let m = try model(); if try hub.snapshot(for: .owner, thread: nil).threads[0].total == 0 { try RichDemo.fill(hub, plan: plan) }
        link = Switch(hub, service: Service(hub, wake: { .on })); m.hub = link; m.clock = { Demo.day }; await m.refresh(); return m
    }
    func scroller(_ v: NSView) -> NSScrollView? {
        func all(_ x: NSView) -> [NSScrollView] { ((x as? NSScrollView).map { [$0] } ?? []) + x.subviews.flatMap(all) }
        return all(v).filter { $0.frame.width > 400 }.max { $0.documentView?.frame.height ?? 0 < $1.documentView?.frame.height ?? 0 }
    }
    /// How far the conversation is from its end.
    func below(_ v: NSView) throws -> CGFloat { let s = try XCTUnwrap(scroller(v)), d = try XCTUnwrap(s.documentView); return d.frame.height - s.contentView.bounds.maxY }

    // MARK: Section titles

    func testTheSquareIsFoundWhereItIsDrawn() async throws {
        for (look, _) in Self.looks {
            let p = Palette.of(look, macIsDark: true), v = NSHostingView(rootView: HStack(spacing: 8) { Rectangle().fill(p.cy).frame(width: 7, height: 7); Text("ROADMAP") }.padding(12).background(p.card).environment(\.pal, p))
            let win = NSWindow(contentRect: CGRect(x: -9000, y: -9000, width: 200, height: 60), styleMask: [.borderless], backing: .buffered, defer: false); win.isReleasedWhenClosed = false; win.contentView = v; try await settle(v, 3)
            XCTAssertEqual(squares(bitmap(v, 1.5), p).count, 1, p.name); XCTAssertEqual(squares(bitmap(v, 2), p).count, 1, p.name); win.contentView = nil
        }
    }
    func testNoSectionTitleHasASquareOnAnyTabInAnyTheme() async throws {
        let m = try await loaded()
        for (look, theme) in Self.looks { for t in HubvessaUI.Tab.allCases { for s in [Self.sizes[2].1, Self.sizes[1].1] {
            m.setLook(look); m.tab = t; await m.lookAtHub(now: true); let (win, v) = try await opened(m, s); defer { win.orderOut(nil); win.contentView = nil }
            XCTAssertEqual(squares(bitmap(v, 1.5), m.palette), [], "\(t.rawValue) in \(theme)"); XCTAssertEqual(Fits.spills, [], "\(t.rawValue) in \(theme)")
        } } }
    }
    func testHUDdyKeepsItsCornerMarks() async throws {
        for look in [Preferences.Look.huddy, .slate, .dark] {
            let p = Palette.of(look, macIsDark: true), v = NSHostingView(rootView: Panel("TITLE") { Text("x") }.frame(width: 200).environment(\.pal, p)), win = NSWindow(contentRect: CGRect(x: -9000, y: -9000, width: 200, height: 90), styleMask: [.borderless], backing: .buffered, defer: false)
            win.isReleasedWhenClosed = false; win.contentView = v; try await settle(v, 3); let r = bitmap(v), top = Int((v.bounds.height - v.fittingSize.height) / 2 * 2) + 1, at = r.colorAt(x: 20, y: top + 1)!, c = NSColor(p.ac).usingColorSpace(.sRGB)!
            XCTAssertEqual(abs(at.redComponent - c.redComponent) + abs(at.blueComponent - c.blueComponent) < 0.1, !p.native, "\(p.name) \(at)"); win.contentView = nil
        }
    }

    // MARK: The conversation

    func testMarkdownCodeAndPicturesInEveryTheme() async throws {
        let m = try await rich()
        for (look, theme) in Self.looks { for (n, s) in [("", CGSize(width: 1600, height: 1800)), ("-default", Self.sizes[0].1), ("-smallest", Self.sizes[2].1)] {
            m.setLook(look); m.tab = .messages; let (win, v) = try await opened(m, s); defer { win.orderOut(nil); win.contentView = nil }
            for _ in 0..<60 where m.threadFiles.filter(\.isPicture).prefix(3).contains(where: { m.shelf.held($0) == nil }) { try await settle(v, 2) }
            try await settle(v); let r = bitmap(v); check(bitmap(v, 1.5), "\(theme)\(n)", m.palette); try keep(r, "messages-\(theme)\(n)")
            XCTAssertEqual(squares(r, m.palette), []); XCTAssertEqual(v.fittingSize, s); XCTAssertEqual(Fits.spills, []); XCTAssertLessThan(try below(v), 3, "\(theme)\(n) opens at the newest message")
        } }
    }
    /// Both bubbles, and code, must be easy to read in every theme.
    func testInkHasEnoughContrast() {
        func lum(_ c: NSColor) -> Double { let f = { (v: Double) in v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }; return 0.2126 * f(c.redComponent) + 0.7152 * f(c.greenComponent) + 0.0722 * f(c.blueComponent) }
        func over(_ c: Color, _ b: NSColor) -> NSColor { let c = NSColor(c).usingColorSpace(.sRGB)!, a = c.alphaComponent; return NSColor(srgbRed: c.redComponent * a + b.redComponent * (1 - a), green: c.greenComponent * a + b.greenComponent * (1 - a), blue: c.blueComponent * a + b.blueComponent * (1 - a), alpha: 1) }
        func ratio(_ c: Color, _ b: NSColor) -> Double { let x = lum(over(c, b)), y = lum(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
        for (look, theme) in Self.looks {
            let p = Palette.of(look, macIsDark: true), card = NSColor(p.card).usingColorSpace(.sRGB)!
            for mine in [false, true] {
                let back = over(mine ? p.sel : p.theirs, card), ink = BubbleInk(p, mine: mine), need = mine && p.native ? 3.2 : 4.5 // white on macOS's own blue
                XCTAssertGreaterThan(ratio(ink.text, back), need, "\(theme) \(mine) text"); XCTAssertGreaterThan(ratio(ink.link, back), need, "\(theme) \(mine) link"); XCTAssertGreaterThan(ratio(ink.text, over(ink.codeBack, back)), need, "\(theme) \(mine) code")
            }
            let c = CodeInk(p), b = NSColor(c.back).usingColorSpace(.sRGB)!
            for k in [CodeToken.Kind.plain, .keyword, .string, .comment, .flag, .variable, .number, .type, .key, .added, .removed, .mark] { XCTAssertGreaterThan(ratio(c.color(k), b), 4.5, "\(theme) \(k)") }
            XCTAssertGreaterThan(ratio(c.soft, NSColor(c.bar).usingColorSpace(.sRGB)!), 4.5, theme)
        }
    }
    func testStyledTextCarriesItsLooks() throws {
        let ink = BubbleInk(.dark, mine: false), a = RichText.styled(Markdown.inline("a **b** ~~c~~ `d` [e](https://example.com)"), ink, size: 13, weight: .regular)
        func run(_ s: String) throws -> AttributedString.Runs.Run { try XCTUnwrap(a.runs.first { String(a[$0.range].characters) == s }, s) }
        XCTAssertEqual(try run("b").font, .system(size: 13, weight: .semibold)); XCTAssertEqual(try run("c").strikethroughStyle, .single); XCTAssertEqual(try run("d").backgroundColor, ink.codeBack); XCTAssertEqual(try run("e").link, URL(string: "https://example.com")); XCTAssertEqual(try run("e").underlineStyle, .single)
        XCTAssertEqual(String(CodeCard.colored(HighlightCache.tokens(CodeBlock(.zsh, RichDemo.zsh)), CodeInk(.dark)).characters), RichDemo.zsh)
    }
    func testCopyPutsExactlyTheCodeOnTheClipboard() {
        let b = NSPasteboard(name: .init("hubvessa-test-\(UUID().uuidString)")); defer { b.releaseGlobally() }
        XCTAssertTrue(Clip.copy(RichDemo.zsh, to: b)); XCTAssertEqual(b.string(forType: .string), RichDemo.zsh); XCTAssertEqual(b.pasteboardItems?.count, 1)
        guard case .code(let c)? = Markdown.parse(RichDemo.install).blocks.last else { return XCTFail() }; XCTAssertEqual(c.code, RichDemo.zsh, "nothing is added to a paste block"); XCTAssertEqual(c.language, .zsh)
    }

    // MARK: A long thread

    func long(_ n: Int) throws { for i in 0..<n { try hub.add(message(i % 7 == 0 ? "# Entry \(i)\n\n- one\n- two\n\n```swift\nlet n = \(i)\nprint(n)\n```" : "Entry \(i). " + String(repeating: "Some words. ", count: i % 23), i % 2 == 0 ? .owner : .bot)) } }
    func testALongThreadDrawsOnlyWhatIsNearAndStaysAtTheEnd() async throws {
        let m = try model(); try long(290); await m.refresh(); MarkdownCache.shared.clear()
        let (win, v) = try await opened(m, Self.sizes[2].1); defer { win.orderOut(nil); win.contentView = nil }
        try await settle(v, 20); XCTAssertEqual(m.shown.count, 290); XCTAssertLessThan(MarkdownCache.shared.count, 120, "only messages near the window are built"); XCTAssertGreaterThan(MarkdownCache.shared.count, 4); XCTAssertLessThan(try below(v), 3, "opens at the end")
        m.typed = "The newest one"; await m.deliver(); try await settle(v, 40); XCTAssertEqual(m.shown.last?.body, "The newest one"); XCTAssertLessThan(try below(v), 3, "sending goes to the end")
        try hub.add(message("# Reply\n\n" + String(repeating: "A long answer. ", count: 80), .bot)); await m.refresh(); try await settle(v, 40); XCTAssertLessThan(try below(v), 3, "a reply goes to the end")
        let old = m.shown[40]; m.reveal(old); try await until("outlined", v) { m.focus == old.id }; XCTAssertEqual(m.focus, old.id)
        // The outline fades by itself after 2.6 s. A fixed settle can finish after that fade on a busy Mac, and a smooth scroll can still be moving.
        // Look until the outline is on screen, and stop while the focus is still held.
        func outlineRows() -> Int {
            let r = bitmap(v, 1), c = NSColor(m.palette.tx).usingColorSpace(.sRGB)!; var rows: [Int] = []
            for y in 130..<560 { var run = 0, best = 0; for x in 265..<840 { let a = r.colorAt(x: x, y: y)!; if abs(a.redComponent - c.redComponent) < 0.12, abs(a.blueComponent - c.blueComponent) < 0.12 { run += 1; best = max(best, run) } else { run = 0 } }; if best > 60 { rows.append(y) } }
            return rows.count
        }
        var rows = 0
        for _ in 0..<40 {
            v.layoutSubtreeIfNeeded()
            rows = outlineRows()
            if rows >= 1, (try? below(v)) ?? 0 > 1000 { break }
            if m.focus != old.id { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        XCTAssertGreaterThanOrEqual(rows, 1, "the message that was looked for is not on screen"); XCTAssertGreaterThan(try below(v), 1000)
    }

    /// Two fingers over a wide code card move the conversation up and down, and the code sideways.
    func testScrollingOverWideCodeStillMovesTheConversation() async throws {
        let m = try model(); try long(20); try hub.add(message(RichDemo.install, .bot)); await m.refresh(); let (win, v) = try await opened(m, Self.sizes[2].1); defer { win.orderOut(nil); win.contentView = nil }; try await settle(v)
        func all(_ x: NSView) -> [NSScrollView] { ((x as? NSScrollView).map { [$0] } ?? []) + x.subviews.flatMap(all) }
        let outer = try XCTUnwrap(scroller(v)), inner = try XCTUnwrap(all(outer.documentView!).first), y = outer.contentView.bounds.minY; XCTAssertGreaterThan(inner.documentView!.frame.width, inner.frame.width + 100)
        func wheel(_ dy: Int32, _ dx: Int32) async throws { inner.scrollWheel(with: NSEvent(cgEvent: CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0)!)!); try await settle(v, 3) }
        try await wheel(60, 0); XCTAssertEqual(outer.contentView.bounds.minY, y - 60, accuracy: 2); XCTAssertEqual(inner.contentView.bounds.minX, 0); try await wheel(0, -40); XCTAssertEqual(inner.contentView.bounds.minX, 40, accuracy: 2)
    }

    // MARK: How replies arrive

    func testTheWakeNoteSaysWhatIsTrue() async throws {
        let m = try model(); XCTAssertEqual(m.wakeNote.tone, .muted); XCTAssertTrue(m.wakeNote.text.contains("can't be checked"))
        for (w, tone, text) in [(Wake.on, Tone.good, "Live wake is on. \(HubNames.bot) is woken as soon as a message is stored."), (.off, .warn, "Live wake is off"), (.failing, .warn, "last run failed"), (.unknown, .muted, "not known")] {
            m.hub = LocalHub(Service(hub, wake: { w })); await m.refresh(); XCTAssertEqual(m.wake, w); XCTAssertEqual(m.wakeNote.tone, tone); XCTAssertTrue(m.wakeNote.text.contains(text), m.wakeNote.text)
        }
        struct Old: Hub { let inner: any Hub; func call(_ q: Request) async throws -> Reply { var r = try await inner.call(q); r.wake = nil; return r } }
        m.hub = Old(inner: LocalHub(Service(hub, wake: { .on }))); await m.refresh(); XCTAssertNil(m.wake); XCTAssertTrue(m.wakeNote.text.contains("not known")); XCTAssertTrue(m.wakeStep.contains("webhook wakes \(HubNames.bot) right away"))
    }

    // MARK: Pictures

    func testGalleryShowsThreeAndCountsTheRest() {
        for (n, shown, more, badge) in [(1, 1, 0, nil), (2, 2, 0, nil), (3, 3, 0, nil), (4, 3, 1, "+1"), (5, 3, 2, "+2"), (103, 3, 100, "+100")] as [(Int, Int, Int, String?)] {
            let g = GalleryPlan(count: n, width: 700); XCTAssertEqual(g.shown, shown); XCTAssertEqual(g.more, more); XCTAssertEqual(g.badge(shown - 1), badge); if shown > 1 { XCTAssertNil(g.badge(0)); XCTAssertEqual(g.size, CGSize(width: 196, height: 122)) }
            for w in [200.0, 426, 526, 900] { let q = GalleryPlan(count: n, width: w); XCTAssertLessThanOrEqual(CGFloat(q.shown) * q.size.width + CGFloat(q.shown - 1) * GalleryPlan.gap, w, "\(n) in \(w)") }
        }
        let names = ["a.png", "b.JPG", "c.jpeg", "d.heic", "e.webp", "f.gif", "g.tiff", "h.pdf", "i.zsh", "png"].map { Attachment(id: "1", name: $0, size: 1, sha256: "") }; XCTAssertEqual(names.map(\.isPicture), [true, true, true, true, true, true, true, false, false, false])
    }
    func testSmallCopiesAreSmallBoundedAndFetchedOnce() async throws {
        let m = try await rich(plan: false), pics = m.threadFiles.filter(\.isPicture); XCTAssertEqual(pics.count, 5); XCTAssertEqual(m.shelf.cache.totalCostLimit, 32 * 1024 * 1024); XCTAssertEqual(m.shelf.cache.countLimit, 0)
        let counter = PictureFetchCounter(self.link)
        let first = ImageShelf(m.files.pictures, cache: PictureCache(deterministic: true)) { counter }
        for a in pics {
            let p = try await first.small(a); XCTAssertEqual(max(p.image.width, p.image.height), 480, a.name); XCTAssertLessThan(p.cost, 700_000)
            XCTAssertTrue(first.held(a) === p)
            let cached = try await first.small(a); XCTAssertTrue(cached === p)
        }
        XCTAssertEqual(counter.ids, pics.map(\.id)) // each original was fetched once
        let f = try await first.file(pics[0]); XCTAssertEqual(try Checksum.of(file: f), pics[0].sha256); XCTAssertTrue(f.path.hasPrefix(folder.path)); XCTAssertTrue(f.path.contains(pics[0].sha256))
        link.on = false; first.cache.removeAllObjects() // as when the system drops cached pictures under memory pressure
        for a in pics {
            let recovered = try await first.small(a); XCTAssertEqual(max(recovered.image.width, recovered.image.height), 480, a.name)
            let original = try await first.file(a); XCTAssertEqual(try Checksum.of(file: original), a.sha256)
        }
        XCTAssertEqual(counter.ids, pics.map(\.id))
        let again = ImageShelf(m.files.pictures, cache: PictureCache(deterministic: true)) { counter }; _ = try await again.small(pics[1]); let whole = try await again.full(pics[1]); XCTAssertEqual(whole.image.width, 1440)
        do { _ = try await again.small(Attachment(id: "gone", name: "x.png", size: 9, sha256: "ab")); XCTFail() } catch {}
        link.on = true; do { _ = try await again.small(Attachment(id: pics[0].id, name: "x.png", size: pics[0].size, sha256: String(repeating: "0", count: 64))); XCTFail("a wrong SHA-256 must not be shown") } catch { XCTAssertTrue(error.localizedDescription.contains("SHA-256")) }
        // Two views asking together share one download, and the memory limit holds.
        for f in try FileManager.default.contentsOfDirectory(at: m.files.pictures, includingPropertiesForKeys: nil) { try FileManager.default.removeItem(at: f) }
        let shelf = again; shelf.cache.removeAllObjects()
        let before = counter.ids.count
        async let x = shelf.small(pics[2]); async let y = shelf.small(pics[2]); let (p, q) = try await (x, y); XCTAssertEqual(p.size, q.size)
        XCTAssertEqual(Array(counter.ids.dropFirst(before)), [pics[2].id])
        shelf.cache.removeAllObjects()
        shelf.cache.totalCostLimit = 1_300_000; for a in pics { _ = try await shelf.small(a) }
        let held = pics.compactMap { shelf.held($0) }
        XCTAssertFalse(held.isEmpty); XCTAssertLessThanOrEqual(held.count, 2); XCTAssertLessThanOrEqual(held.reduce(0) { $0 + $1.cost }, 1_300_000)
        XCTAssertNotNil(shelf.held(pics[4]))
        XCTAssertEqual(ImageShelf.key(Attachment(id: "../../x/", name: "a", size: 1, sha256: "../b")), "x-b")
    }
    func testTheDiskCopyIsBounded() async throws {
        let d = folder.appending(path: "p"), fm = FileManager.default
        for i in 0..<6 { let f = d.appending(path: "k\(i)"); try fm.createDirectory(at: f, withIntermediateDirectories: true); try Data(count: 1000).write(to: f.appending(path: "a")); try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(i) * 100)], ofItemAtPath: f.path) }
        await PictureReader().trim(d, limit: 3500); XCTAssertEqual(try fm.contentsOfDirectory(atPath: d.path).sorted(), ["k3", "k4", "k5"])
    }
    func testThePictureViewer() async throws {
        let m = try await rich(plan: false); let pics = m.threadFiles.filter(\.isPicture)
        XCTAssertEqual(Zoom.fit(CGSize(width: 1440, height: 900), in: CGSize(width: 720, height: 900)), CGSize(width: 720, height: 450)); XCTAssertEqual(Zoom.fit(CGSize(width: 100, height: 50), in: CGSize(width: 720, height: 900)), CGSize(width: 100, height: 50)); XCTAssertEqual(Zoom.clamp(0.2), 1); XCTAssertEqual(Zoom.clamp(99), 8)
        var b = Lightbox(files: pics, at: 0); b.move(-1); XCTAssertEqual(b.at, 0); b.move(1); XCTAssertEqual(b.at, 1); b.move(9); XCTAssertEqual(b.at, 4); m.showPictures(pics, at: 9); XCTAssertNil(m.lightbox)
        for (look, theme) in Self.looks { for (n, s) in [("", Self.sizes[0].1), ("-smallest", Self.sizes[2].1)] {
            m.setLook(look); m.showPictures(pics, at: 1); let (win, v) = try await opened(m, s); defer { win.orderOut(nil); win.contentView = nil }
            try await settle(v, 14); let r = bitmap(v); try keep(r, "lightbox-\(theme)\(n)"); XCTAssertEqual(v.fittingSize, s)
            let mid = r.colorAt(x: r.pixelsWide / 2, y: r.pixelsHigh / 2)!, back = NSColor(CodeInk(m.palette).back).usingColorSpace(.sRGB)!; XCTAssertGreaterThan(abs(mid.redComponent - back.redComponent) + abs(mid.greenComponent - back.greenComponent) + abs(mid.blueComponent - back.blueComponent), 0.25, "\(theme) shows the picture")
        } }
        // Keys, in a real window.
        m.showPictures(pics, at: 1); let (win, v) = try await opened(m, Self.sizes[0].1); defer { win.orderOut(nil); win.contentView = nil }; try await settle(v, 10)
        func press(_ c: String, _ code: UInt16, _ f: NSEvent.ModifierFlags = []) async throws {
            let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code)!
            if !win.performKeyEquivalent(with: e) { win.sendEvent(e) }; try await settle(v, 6)
        }
        let before = bitmap(v, 1); try await press("=", 24, .command); XCTAssertNotEqual(bitmap(v, 1).tiffRepresentation, before.tiffRepresentation, "⌘= zooms in"); try await press("0", 29, .command)
        try await press("\u{F703}", 124, [.numericPad, .function]); XCTAssertEqual(m.lightbox?.at, 2, "right arrow"); try await press("\u{F702}", 123, [.numericPad, .function]); XCTAssertEqual(m.lightbox?.at, 1, "left arrow")
        await m.fetch(pics[1], replace: false); XCTAssertEqual(try Checksum.of(file: m.prefs.folder.appending(path: pics[1].name)), pics[1].sha256); m.download(pics[1]); XCTAssertTrue(m.dialog!.title.contains("Replace")); m.dialog = nil; try await settle(v)
        try await press("\u{1b}", 53); XCTAssertNil(m.lightbox, "Escape closes it")
    }

    // MARK: Pasting

    func testPastingAPictureFilesOrText() async throws {
        let m = try model(); await m.refresh(); let b = NSPasteboard(name: .init("hubvessa-test-\(UUID().uuidString)")); defer { b.releaseGlobally() }
        let img = RichDemo.picture(1, 300, 200), png = RichDemo.data(img, .png), now = Date(timeIntervalSince1970: 1_800_000_000)
        b.clearContents(); XCTAssertFalse(m.paste(from: b)); b.setString("just text", forType: .string); XCTAssertFalse(m.paste(from: b)); XCTAssertTrue(m.draft.isEmpty)
        b.clearContents(); b.declareTypes([.string, .tiff], owner: nil); b.setString("cells", forType: .string); b.setData(RichDemo.data(img, .tiff), forType: .tiff); XCTAssertFalse(m.paste(from: b), "copied text wins over its picture")
        b.clearContents(); b.setData(png, forType: .png); let one = try PastedFiles.read(b, into: folder.appending(path: "x"), now: now), two = try PastedFiles.read(b, into: folder.appending(path: "x"), now: now); XCTAssertNotEqual(one, two); XCTAssertEqual(try Data(contentsOf: one[0]), png); XCTAssertEqual(one[0].pathExtension, "png")
        XCTAssertTrue(m.paste(from: b)); XCTAssertEqual(m.draft.files.count, 1); XCTAssertTrue(m.draft.files[0].name.hasPrefix("Pasted image"))
        b.clearContents(); b.setData(RichDemo.data(img, .tiff), forType: .tiff); XCTAssertTrue(m.paste(from: b)); XCTAssertEqual(m.draft.files.count, 2); XCTAssertEqual(try PictureReader.read(URL(fileURLWithPath: m.draft.files[1].path), longest: 480).image.width, 300)
        let f = folder.appending(path: "plan.md"), g = folder.appending(path: "beds.txt"); for u in [f, g] { try Data("x".utf8).write(to: u) }
        b.clearContents(); b.writeObjects([f as NSURL, g as NSURL]); XCTAssertTrue(m.paste(from: b)); XCTAssertEqual(m.draft.files.map(\.name).suffix(2), ["plan.md", "beds.txt"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: m.pastedFolder.path).count, 2); m.draft.files.remove(at: 0); m.clearPasted(); XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: m.pastedFolder.path).count, 1)
        await m.deliver(); XCTAssertNil(m.problem); XCTAssertEqual(m.shown.last?.files.count, 3); XCTAssertTrue(m.shown.last!.files[0].isPicture); XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: m.pastedFolder.path), [], "sent pictures are not kept twice"); XCTAssertTrue(FileManager.default.fileExists(atPath: f.path), "a person's own files are never removed")
    }
    func testCommandVReachesTheComposer() async throws {
        let m = try model(); await m.refresh(); let (win, v) = try await opened(m, Self.sizes[2].1); defer { win.orderOut(nil); win.contentView = nil }
        func probe(_ x: NSView) -> PasteCatcher.Probe? { (x as? PasteCatcher.Probe) ?? x.subviews.lazy.compactMap(probe).first }
        let c = try XCTUnwrap(probe(v)); var n = 0, take = true; c.paste = { n += 1; return take }
        func key(_ s: String, _ f: NSEvent.ModifierFlags) -> NSEvent { NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: win.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: 9)! }
        XCTAssertTrue(c.handle(key("v", .command))); XCTAssertEqual(n, 1); take = false; XCTAssertFalse(c.handle(key("v", .command)), "text is left to the text field"); XCTAssertEqual(n, 2)
        for e in [key("v", []), key("v", [.command, .shift]), key("c", .command)] { XCTAssertFalse(c.handle(e)) }; XCTAssertEqual(n, 2)
    }
    func testOtherTabsForTheRecord() async throws {
        let m = try await loaded()
        for (look, theme) in [(Preferences.Look.dark, "dark"), (.light, "light")] { for seg in [PlanSegment.planning, .roadmap] { m.openPlan(seg); let t = HubvessaUI.Tab.plan;
            m.setLook(look); m.tab = t; await m.lookAtHub(now: true); let (win, v) = try await opened(m, Self.sizes[0].1); defer { win.orderOut(nil); win.contentView = nil }
            let r = bitmap(v); XCTAssertEqual(squares(r, m.palette), []); try keep(r, "\(t.rawValue)-\(theme)")
        } }
    }
}

private final class PictureFetchCounter: Hub, @unchecked Sendable {
    let inner: Switch
    private let lock = NSLock()
    private var fetched: [String] = []
    init(_ inner: Switch) { self.inner = inner }
    var ids: [String] { lock.withLock { fetched } }
    func call(_ q: Request) async throws -> Reply {
        let r = try await inner.call(q)
        if q.op == .get, q.offset == 0, let id = q.id { lock.withLock { fetched.append(id) } }
        return r
    }
}
