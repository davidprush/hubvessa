// Media previews, the checked preview cache, and hubvessa:// links.
import XCTest
import SwiftUI
import AppKit
import AVFoundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import MachO
@testable import HubvessaCore
@testable import HubvessaUI

final class MediaProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var ops: [Request.Op] = []
    private var corrupt = false
    func note(_ o: Request.Op) -> Bool { lock.withLock { ops.append(o); return corrupt } }
    func set(corrupt c: Bool) { lock.withLock { corrupt = c } }
    var all: [Request.Op] { lock.withLock { ops } }
    var pieces: Int { all.filter { $0 == .piece }.count }
    func clear() { lock.withLock { ops = [] } }
}
struct MediaProbeHub: Hub {
    let inner: any Hub, probe: MediaProbe
    func call(_ q: Request) async throws -> Reply {
        let corrupt = probe.note(q.op)
        var a = try await inner.call(q)
        if corrupt, q.op == .piece, var d = a.data, !d.isEmpty { d[d.startIndex] ^= 0xff; a.data = d }
        return a
    }
}

@MainActor enum MediaFixtures {
    static func image(_ u: URL, _ type: UTType, variant: Int = 0, frames: Int = 1) throws {
        guard let dest = CGImageDestinationCreateWithURL(u as CFURL, type.identifier as CFString, frames, nil) else { throw HubError("Can't write \(type.identifier)") }
        if type == .gif { CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary) }
        for n in 0..<frames {
            let w = 800, h = 500
            let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: 1) }
            let palettes: [[CGColor]] = [
                [c(0.30, 0.55, 0.80), c(0.20, 0.39, 0.48), c(0.18, 0.48, 0.36), c(0.12, 0.34, 0.28)],
                [c(0.91, 0.57, 0.38), c(0.60, 0.34, 0.43), c(0.36, 0.30, 0.43), c(0.22, 0.23, 0.36)],
                [c(0.45, 0.72, 0.73), c(0.30, 0.52, 0.57), c(0.55, 0.60, 0.32), c(0.30, 0.43, 0.27)]
            ]
            let p = palettes[variant % palettes.count]
            ctx.setFillColor(p[0]); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.setFillColor(c(0.98, 0.90, 0.65)); ctx.fillEllipse(in: CGRect(x: 570 - n * 30, y: 330, width: 90, height: 90))
            for i in 1...3 {
                ctx.setFillColor(p[i])
                ctx.move(to: CGPoint(x: 0, y: 0)); ctx.addLine(to: CGPoint(x: 0, y: 160 + i * 20))
                ctx.addCurve(to: CGPoint(x: 800, y: 200 + (3 - i) * 30), control1: CGPoint(x: 220 + i * 40, y: 520 - i * 110), control2: CGPoint(x: 500, y: 80 + (3 - i) * 80))
                ctx.addLine(to: CGPoint(x: 800, y: 0)); ctx.closePath(); ctx.fillPath()
            }
            let props: CFDictionary? = type == .gif ? [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.2]] as CFDictionary : nil
            CGImageDestinationAddImage(dest, ctx.makeImage()!, props)
        }
        if !CGImageDestinationFinalize(dest) { throw HubError("Can't finish \(type.identifier)") }
    }

    static func wav(_ u: URL) throws {
        let rate = 22050, count = rate * 2
        var d = Data()
        func s(_ x: String) { d.append(contentsOf: x.utf8) }
        func u16(_ x: UInt16) { var v = x.littleEndian; withUnsafeBytes(of: &v) { d.append(contentsOf: $0) } }
        func u32(_ x: UInt32) { var v = x.littleEndian; withUnsafeBytes(of: &v) { d.append(contentsOf: $0) } }
        s("RIFF"); u32(UInt32(36 + count * 2)); s("WAVEfmt "); u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        s("data"); u32(UInt32(count * 2))
        for i in 0..<count { u16(UInt16(bitPattern: Int16(sin(Double(i) * 2 * .pi * 440 / Double(rate)) * 1000))) }
        try d.write(to: u)
    }

    static func pdf(_ u: URL) throws {
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let ctx = CGContext(u as CFURL, mediaBox: &box, nil) else { throw HubError("Can't write PDF") }
        for n in 1...2 {
            ctx.beginPDFPage(nil)
            ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(box)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            ("Garden plan" as NSString).draw(at: NSPoint(x: 60, y: 690), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 34), .foregroundColor: NSColor.black])
            ("Page \(n) of 2" as NSString).draw(at: NSPoint(x: 60, y: 650), withAttributes: [.font: NSFont.systemFont(ofSize: 18), .foregroundColor: NSColor.darkGray])
            for (i, line) in ["Mark the beds", "Plant the seeds", "Water in the morning", "Record what grows"].enumerated() {
                (line as NSString).draw(at: NSPoint(x: 60, y: 560 - i * 60), withAttributes: [.font: NSFont.systemFont(ofSize: 22), .foregroundColor: NSColor.black])
            }
            NSGraphicsContext.restoreGraphicsState()
            ctx.endPDFPage()
        }
        ctx.closePDF()
    }

    static func video(_ u: URL, from picture: URL) async throws {
        let pic = try PictureReader.read(picture, longest: 800).image
        let w = 640, h = 400
        let writer = try AVAssetWriter(outputURL: u, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? HubError("Can't write video") }
        writer.startSession(atSourceTime: .zero)
        for n in 0..<10 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(10)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32ARGB, nil, &buffer)
            guard let b = buffer else { throw HubError("No video frame") }
            CVPixelBufferLockBaseAddress(b, [])
            let ctx = CGContext(data: CVPixelBufferGetBaseAddress(b), width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
            ctx.draw(pic, in: CGRect(x: 0, y: 0, width: w, height: h))
            CVPixelBufferUnlockBaseAddress(b, [])
            adaptor.append(b, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: 5))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 2, timescale: 1))
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? HubError("Can't finish video") }
    }
}

@MainActor final class MediaDeepLinkTests: XCTestCase {
    nonisolated(unsafe) var base: URL!
    var windows: [NSWindow] = []

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appending(path: "hubvessa-media-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base.appending(path: "hub/media"), withIntermediateDirectories: true)
    }
    override func tearDown() async throws {
        await MainActor.run { for w in windows { w.orderOut(nil); w.contentView = nil }; windows = [] }
        try? FileManager.default.removeItem(at: base)
    }
    func at(_ name: String) -> URL { base.appending(path: "hub/media").appending(path: name) }

    func model() async throws -> (AppModel, MediaProbe) {
        _ = NSApplication.shared
        let store = try MessageStore(base.appending(path: "store"))
        try PolishDemo.fill(store)
        try Demo.fillHub(base)
        let probe = MediaProbe()
        let wired = MediaProbeHub(inner: LocalHub(Service(store, gauge: Demo.telemetry, wake: { .on })), probe: probe)
        let m = AppModel(files: LocalFiles(base.appending(path: "app")), mac: Demo.mac, connect: { _ in wired })
        m.clock = { Demo.day }
        m.reminderScheduler = ReminderScheduler(center: MockReminderCenter())
        m.prefs.downloads = base.appending(path: "downloads").path
        await m.refresh()
        return (m, probe)
    }

    func go(_ m: AppModel, _ s: String) async throws {
        let d = try XCTUnwrap(DeepLink.parse(s), s)
        m.linkGeneration += 1
        m.pendingLink = nil; m.linkNotice = nil
        await m.follow(d, generation: m.linkGeneration)
    }

    func testMediaKindsAndLimits() {
        for e in ["png", "jpg", "jpeg", "heic", "gif", "webp", "tif", "tiff", "bmp"] { XCTAssertEqual(MediaKind(name: "a.\(e)"), .image, e) }
        for e in ["mp4", "mov", "m4v"] { XCTAssertEqual(MediaKind(name: "a.\(e)"), .video, e) }
        for e in ["mp3", "m4a", "aac", "wav", "aiff", "aif", "flac", "caf"] { XCTAssertEqual(MediaKind(name: "a.\(e)"), .audio, e) }
        for e in ["webm", "mkv", "avi", "ogg"] { XCTAssertEqual(MediaKind(name: "a.\(e)"), .unsupportedMedia, e); XCTAssertFalse(MediaKind(name: "a.\(e)").loads) }
        XCTAssertEqual(MediaKind(name: "PHOTO.PNG"), .image)
        XCTAssertEqual(MediaKind(name: "a.pdf"), .pdf)
        XCTAssertEqual(MediaKind(name: "a.svg"), .svg)
        XCTAssertFalse(MediaKind(name: "a.svg").loads)
        XCTAssertEqual(MediaKind(name: "png"), .other)
        XCTAssertEqual(MediaKind(name: "a.mp4.zip"), .other)
        XCTAssertFalse(MediaKind.image.asksFirst(50 << 20)); XCTAssertTrue(MediaKind.image.asksFirst((50 << 20) + 1))
        XCTAssertFalse(MediaKind.audio.asksFirst(100 << 20)); XCTAssertTrue(MediaKind.audio.asksFirst((100 << 20) + 1))
        XCTAssertFalse(MediaKind.video.asksFirst(200 << 20)); XCTAssertTrue(MediaKind.video.asksFirst((200 << 20) + 1))
        XCTAssertFalse(GIF.shouldAnimate(reduceMotion: true)); XCTAssertTrue(GIF.shouldAnimate(reduceMotion: false))
    }

    func testFormatsDecode() async throws {
        let types: [(String, UTType)] = [("png", .png), ("jpg", .jpeg), ("heic", .heic), ("gif", .gif), ("tiff", .tiff), ("bmp", .bmp)]
        for (e, t) in types {
            let u = at("a.\(e)")
            try MediaFixtures.image(u, t)
            let p = try PictureReader.read(u, longest: 480)
            XCTAssertEqual(p.image.width, 480, e)
        }
        let webp = try XCTUnwrap(Data(base64Encoded: "UklGRjgAAABXRUJQVlA4ICwAAACQAQCdASoIAAgAAgA0JaACdLoAA5gA/u8pR8TxdvIb/6MP/xpH/GkfDmAAAA=="))
        try webp.write(to: at("a.webp"))
        XCTAssertEqual(try PictureReader.read(at("a.webp"), longest: 480).image.width, 8)
        let gif = at("animated.gif")
        try MediaFixtures.image(gif, .gif, frames: 3)
        XCTAssertEqual(CGImageSourceCreateWithURL(gif as CFURL, nil).map { CGImageSourceGetCount($0) }, 3)
        try MediaFixtures.wav(at("a.wav"))
        let playable = try await AVURLAsset(url: at("a.wav")).load(.isPlayable)
        XCTAssertTrue(playable)
        try MediaFixtures.pdf(at("a.pdf"))
        XCTAssertEqual(PDFDocument(url: at("a.pdf"))?.pageCount, 2)
    }

    func testCacheChecksReusesAndEvicts() async throws {
        for (n, t) in [("a.txt", "aaaa"), ("b.txt", "bbbb"), ("c.txt", "cccc")] { try Data(t.utf8).write(to: at(n)) }
        let (m, probe) = try await model()
        let h = HubFolder(base)
        let cache = PreviewCache(base.appending(path: "cache"), limit: 8)
        let a = try h.look("media/a.txt").file, b = try h.look("media/b.txt").file, c = try h.look("media/c.txt").file
        probe.clear()
        let ua = try await cache.fetch(a, over: m.hub)
        XCTAssertEqual(try Data(contentsOf: ua), Data("aaaa".utf8))
        let first = probe.pieces
        XCTAssertGreaterThan(first, 0)
        _ = try await cache.fetch(a, over: m.hub)
        XCTAssertEqual(probe.pieces, first, "a checked copy is reused")

        try Data("xxxx".utf8).write(to: ua)
        let corrupted = await cache.cached(a)
        XCTAssertNil(corrupted)
        _ = try await cache.fetch(a, over: m.hub)
        XCTAssertGreaterThan(probe.pieces, first)

        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 10)], ofItemAtPath: ua.deletingLastPathComponent().path)
        let ub = try await cache.fetch(b, over: m.hub)
        var total = await cache.total()
        XCTAssertEqual(total, 8)
        _ = try await cache.fetch(c, over: m.hub)
        total = await cache.total()
        XCTAssertLessThanOrEqual(total, 8)
        XCTAssertFalse(FileManager.default.fileExists(atPath: ua.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: ub.path))

        probe.set(corrupt: true)
        do { _ = try await cache.fetch(a, over: m.hub); XCTFail("a mismatched transfer was accepted") } catch {}
        probe.set(corrupt: false)
        let bad = await cache.cached(a)
        XCTAssertNil(bad)
        XCTAssertFalse(FileManager.default.fileExists(atPath: ua.deletingLastPathComponent().path))

        try Data("new!".utf8).write(to: at("a.txt"))
        let changed = try h.look("media/a.txt").file
        XCTAssertNotEqual(PreviewCache.key(a), PreviewCache.key(changed))
        let uc = try await cache.fetch(changed, over: m.hub)
        XCTAssertEqual(try String(contentsOf: uc, encoding: .utf8), "new!")

        var huge = a; huge.size = 9; huge.sha256 = "huge"
        do { _ = try await cache.fetch(huge, over: m.hub); XCTFail("over the cap") } catch {}

        let shared = PreviewCache(base.appending(path: "shared"))
        async let x = shared.fetch(b, over: m.hub)
        async let y = shared.fetch(b, over: m.hub)
        let both = try await (x, y)
        XCTAssertEqual(both.0, both.1)
        XCTAssertEqual(PreviewCache.cap, 1024 * 1024 * 1024)
        XCTAssertTrue(m.saved.isEmpty)
    }

    func testDeepLinkGrammar() {
        let cases: [(String, DeepLink)] = [
            ("hubvessa://files/projects/a.png", .files(path: "projects/a.png", folder: false)),
            ("hubvessa://files/projects/", .files(path: "projects", folder: true)),
            ("hubvessa://files", .files(path: "", folder: true)),
            ("hubvessa://files/", .files(path: "", folder: true)),
            ("hubvessa://files/my%20photos/caf%C3%A9.png", .files(path: "my photos/café.png", folder: false)),
            ("hubvessa://tab/records/files", .tab("records", segment: "files")),
            ("hubvessa://tab/settings", .tab("settings", segment: nil)),
            ("hubvessa://records/files", .tab("records", segment: "files")),
            ("hubvessa://plan/today", .tab("plan", segment: "today")),
            ("hubvessa://records/history", .tab("records", segment: "history")),
            ("hubvessa://fleet/telemetry", .tab("fleet", segment: "telemetry")),
            ("hubvessa://messages", .tab("messages", segment: nil)),
            ("hubvessa://knowledge/skills/planning", .knowledge("skills", name: "planning")),
            ("hubvessa://knowledge/scripts/check.zsh", .knowledge("scripts", name: "check.zsh")),
            ("hubvessa://roadmap", .roadmap(version: nil, stage: nil)),
            ("hubvessa://plan/roadmap", .roadmap(version: nil, stage: nil)),
            ("hubvessa://roadmap/2.1.0#planting", .roadmap(version: "2.1.0", stage: "planting")),
            ("hubvessa://messages/abc", .message("abc")),
            ("hubvessa://plan/today?run=delete&action=download", .tab("plan", segment: "today"))
        ]
        for (s, want) in cases { XCTAssertEqual(DeepLink.parse(s), want, s) }
        for name in ["a b.png", "a#b.md", "q?.md", "x&y.txt", "café.png"] {
            let link = DeepLink.files("media/" + name)
            XCTAssertEqual(DeepLink.parse(link), .files(path: "media/" + name, folder: false), link)
        }
    }

    func testDeepLinksRejectHostileInput() {
        let bad = [
            "", "https://files/a", "file:///etc/passwd", "javascript:alert(1)", "hubvessa:files/a", "hubvessa:/files/a",
            "hubvessa://", "hubvessa://files/../a", "hubvessa://files/a/./b", "hubvessa://files//etc/passwd",
            "hubvessa://files/a//", "hubvessa://files/%2e%2e/a", "hubvessa://files/%2E%2E/a",
            "hubvessa://files/a%2fb", "hubvessa://files/a%2Fb", "hubvessa://files/a%5cb",
            #"hubvessa://files/a\b"#, "hubvessa://files/a%00b", "hubvessa://files/a\u{0}b",
            "hubvessa://files/%252e%252e/a", "hubvessa://files/%zz", "hubvessa://files/a%0Ab",
            "hubvessa://user@files/a", "hubvessa://files:80/a", "hubvessa://%66iles/a",
            "hubvessa://files/.hidden/a", "hubvessa://files/%2ehidden", "hubvessa://files/keys/id_ed25519",
            "hubvessa://files/credentials.json", "hubvessa://files/server.pem", "hubvessa://files/my-secret.txt",
            "hubvessa://unknown", "hubvessa://tab", "hubvessa://tab/unknown", "hubvessa://tab/plan/unknown",
            "hubvessa://records/files/extra", "hubvessa://knowledge/run/a", "hubvessa://run/scripts/a",
            "hubvessa://roadmap/1.0/2.0", "hubvessa://roadmap/1.0#a/b", "hubvessa://settings#x",
            "hubvessa://files/" + String(repeating: "a", count: 2100)
        ]
        for s in bad { XCTAssertNil(DeepLink.parse(s), s) }
    }

    func testMarkdownAndCopiedLinks() async throws {
        let links = Markdown.inline("See [plan](hubvessa://plan/roadmap) and hubvessa://files/media/a.png. Also hubvessa://files/../x and [bad](javascript:alert(1)). `hubvessa://messages`").compactMap { $0.link?.absoluteString }
        XCTAssertEqual(links, ["hubvessa://plan/roadmap", "hubvessa://files/media/a.png"])
        try Data("hello".utf8).write(to: at("a b.txt"))
        let (m, _) = try await model()
        try await go(m, "hubvessa://files/media/a%20b.txt")
        let pb = NSPasteboard(name: .init("hubvessa-media-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        XCTAssertTrue(m.copyLink(m.selectedLink, to: pb))
        XCTAssertEqual(pb.string(forType: .string), "hubvessa://files/media/a%20b.txt")
        XCTAssertFalse(m.copyLink("hubvessa://files/../x", to: pb))
        XCTAssertEqual(pb.string(forType: .string), "hubvessa://files/media/a%20b.txt")
    }

    func testNavigationMissingTargetsPrivateFilesAndOffline() async throws {
        let fm = FileManager.default
        try fm.createDirectory(at: base.appending(path: "hub/scripts"), withIntermediateDirectories: true)
        try Data("echo hi\n".utf8).write(to: base.appending(path: "hub/scripts/check.zsh"))
        try Data("private".utf8).write(to: base.appending(path: "hub/.private.txt"))
        try Data("outside".utf8).write(to: base.appending(path: "outside.txt"))
        try fm.createSymbolicLink(at: at("linked.txt"), withDestinationURL: base.appending(path: "hub/.private.txt"))
        try fm.createSymbolicLink(at: at("outside.txt"), withDestinationURL: base.appending(path: "outside.txt"))
        try Data("hello".utf8).write(to: at("note.txt"))
        let (m, probe) = try await model()
        probe.clear()

        try await go(m, "hubvessa://files/media/note.txt")
        XCTAssertEqual(m.tab, .records); XCTAssertEqual(m.recordsSegment, .files)
        XCTAssertEqual(m.folder, "media"); XCTAssertEqual(m.file, "media/note.txt")
        XCTAssertNil(m.linkNotice)

        try await go(m, "hubvessa://files/media/missing.png")
        XCTAssertEqual(m.folder, "media"); XCTAssertNil(m.file)
        XCTAssertEqual(m.linkNotice, "missing.png is not in the hub store any more.")
        try await go(m, "hubvessa://files/media/gone/deeper/")
        XCTAssertEqual(m.folder, "media"); XCTAssertEqual(m.linkNotice, "gone is not in the hub store any more.")

        for n in ["linked.txt", "outside.txt"] {
            try await go(m, "hubvessa://files/media/\(n)")
            XCTAssertNil(m.file, n); XCTAssertNil(m.looked, n)
        }

        try await go(m, "hubvessa://knowledge/scripts/check.zsh")
        XCTAssertEqual(m.tab, .knowledge); XCTAssertEqual(m.knowledgeSegment, .scripts); XCTAssertEqual(m.script?.name, "check.zsh")
        XCTAssertFalse(m.drawerOpen, "a link never stages or runs a script")
        await m.lookAtHub(now: true)
        if let s = m.records?.skills.last {
            try await go(m, DeepLink.skill(s))
            XCTAssertEqual(m.skill?.id, s.id)
        }
        let rm = try XCTUnwrap(Roadmap.read(HubFolder(base)).last)
        let st = try XCTUnwrap(rm.stages.last)
        try await go(m, DeepLink.roadmap(rm.version, stage: st.id))
        XCTAssertEqual(m.tab, .plan); XCTAssertEqual(m.planSegment, .roadmap)
        XCTAssertEqual(m.roadmap?.id, rm.id); XCTAssertEqual(m.stage?.id, st.id)

        try await go(m, "hubvessa://fleet/telemetry?action=delete")
        XCTAssertEqual(m.tab, .fleet); XCTAssertEqual(m.fleetSegment, .telemetry)

        m.receiveDeepLink("hubvessa://files/../outside.txt")
        XCTAssertNotNil(m.linkNotice)
        XCTAssertEqual(m.tab, .fleet)

        m.file = nil
        m.link = .offline("test")
        m.receiveDeepLink("hubvessa://files/media/note.txt")
        try await until("offline notice") { m.pendingLink != nil }
        XCTAssertEqual(m.tab, .records)
        XCTAssertTrue(m.linkNotice?.contains("can't be reached") == true)
        m.link = .online
        try await until("pending link opens") { m.pendingLink == nil && m.file == "media/note.txt" }

        let reads: Set<Request.Op> = [.hello, .sync, .records, .history, .list, .look, .piece, .find, .telemetry, .plans, .bots, .board, .reminders, .hub, .search]
        XCTAssertTrue(probe.all.allSatisfy { reads.contains($0) }, "navigation only reads: \(probe.all)")
        XCTAssertTrue(m.saved.isEmpty)
    }

    func until(_ why: String, _ v: NSView? = nil, file: StaticString = #filePath, line: UInt = #line, _ done: () -> Bool) async throws {
        for _ in 0..<100 {
            v?.layoutSubtreeIfNeeded()
            if done() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail(why, file: file, line: line)
    }

    func open(_ m: AppModel) -> (NSWindow, NSView) {
        let size = CGSize(width: 1400, height: 820)
        let win = NSWindow(contentRect: NSRect(origin: NSPoint(x: 80, y: 80), size: size), styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        let host = NSHostingView(rootView: RootView(m))
        host.frame = NSRect(origin: .zero, size: size)
        win.contentView = host
        win.makeKeyAndOrderFront(nil)
        windows.append(win)
        return (win, host)
    }

    func spoken(_ o: NSObject, _ depth: Int = 0) -> [(String, NSObject)] {
        guard depth < 60 else { return [] }
        let t = o.value(forKey: "accessibilityLabel") as? String
        let v = o.value(forKey: "accessibilityValue") as? String
        let own = [t, v].compactMap { $0 }.map { ($0, o) }
        return own + ((o.value(forKey: "accessibilityChildren") as? [Any]) ?? []).compactMap { $0 as? NSObject }.flatMap { spoken($0, depth + 1) }
    }
    func has(_ v: NSView, _ text: String) -> Bool { spoken(v).contains { $0.0.contains(text) } }
    func views<T: NSView>(_ v: NSView, _ type: T.Type) -> [T] {
        ((v as? T).map { [$0] } ?? []) + v.subviews.flatMap { views($0, type) }
    }
    func listen(_ on: Bool) {
        NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: on as NSNumber, with: "AXEnhancedUserInterface")
    }

    func fillMedia() async throws {
        try MediaFixtures.image(at("a-morning.png"), .png, variant: 0)
        try MediaFixtures.image(at("b-evening.jpg"), .jpeg, variant: 1)
        try MediaFixtures.image(at("c-animated.gif"), .gif, variant: 2, frames: 3)
        try await MediaFixtures.video(at("d-walk.mp4"), from: at("b-evening.jpg"))
        try MediaFixtures.wav(at("e-birds.wav"))
        try MediaFixtures.pdf(at("f-garden-plan.pdf"))
        try Data("""
        <svg xmlns="http://www.w3.org/2000/svg" width="120" height="80">
          <rect x="10" y="10" width="100" height="60" fill="teal"/>
          <circle cx="60" cy="40" r="20" fill="gold"/>
        </svg>
        """.utf8).write(to: at("g-diagram.svg"))
        let large = at("z-large.png")
        FileManager.default.createFile(atPath: large.path, contents: nil)
        let h = try FileHandle(forWritingTo: large)
        try h.truncate(atOffset: UInt64((50 << 20) + 1))
        try h.close()
    }

    func testWindowShowsPreviewsAndLargeFilesWait() async throws {
        try await fillMedia()
        try Data("unsupported".utf8).write(to: at("h-clip.webm"))
        let (m, probe) = try await model()
        listen(true); defer { listen(false) }
        try await go(m, "hubvessa://files/media/c-animated.gif")
        m.previewing = true
        let (_, v) = open(m)
        try await until("GIF preview", v) { self.views(v, NSImageView.self).contains { $0.image != nil && $0.accessibilityLabel() == "c-animated.gif" } }
        let gif = try XCTUnwrap(views(v, NSImageView.self).first { $0.accessibilityLabel() == "c-animated.gif" })
        XCTAssertEqual(gif.animates, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)

        try await go(m, "hubvessa://files/media/f-garden-plan.pdf")
        try await until("PDF preview", v) { self.views(v, PDFView.self).first?.document?.pageCount == 2 }

        try await go(m, "hubvessa://files/media/d-walk.mp4")
        try await until("video preview", v) { self.views(v, VideoSurface.Surface.self).first?.video.player != nil }
        XCTAssertFalse(m.media.playing, "nothing autoplays")
        XCTAssertEqual(m.media.player?.rate, 0)

        try await go(m, "hubvessa://files/media/e-birds.wav")
        try await until("audio preview", v) { m.media.owner == m.looked.map { PreviewCache.key($0.file) } && m.media.player != nil }
        let audio = try XCTUnwrap(m.looked?.file)
        m.media.setVolume(0)
        m.media.toggle(audio)
        XCTAssertTrue(m.media.playing)
        m.tab = .messages
        XCTAssertNil(m.media.player, "changing tabs stops playback")

        probe.clear()
        try await go(m, "hubvessa://files/media/z-large.png")
        try await until("Load preview button", v) { self.has(v, "Load preview") }
        XCTAssertEqual(probe.pieces, 0, "a large file is not fetched automatically")

        try await go(m, "hubvessa://files/media/h-clip.webm")
        try await until("unsupported message", v) { self.has(v, "Download it to open it") }
        try await go(m, "hubvessa://files/media/g-diagram.svg")
        try await until("SVG source", v) { self.has(v, "SVG source") }

        try await go(m, "hubvessa://files/media/")
        m.previewing = false
        m.thumbnailGrid = true
        try await until("thumbnail grid", v) { self.has(v, "a-morning.png, Image") }
        XCTAssertTrue(has(v, "Copy Link"))

        let first = try XCTUnwrap(m.listings["media"]?.files.first { $0.name == "a-morning.png" })
        m.showHubPictures(first)
        XCTAssertNotNil(m.lightbox?.hubFiles)
        m.lightbox?.move(1)
        XCTAssertEqual(m.lightbox?.file.name, "b-evening.jpg")
        m.lightbox = nil

        try await go(m, "hubvessa://files/media/missing.png")
        try await until("missing target notice", v) { self.has(v, "missing.png is not in the hub store any more.") }
        try await go(m, "hubvessa://files/media/")
        m.receiveDeepLink("hubvessa://files/%2e%2e/outside.txt")
        try await until("refused link notice", v) { self.has(v, "was refused") }
    }

    func testURLSchemeRegistration() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let d = try Data(contentsOf: repo.appending(path: "Resources/Info.plist"))
        let p = try XCTUnwrap(PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any])
        let types = try XCTUnwrap(p["CFBundleURLTypes"] as? [[String: Any]])
        XCTAssertTrue(types.contains { ($0["CFBundleURLSchemes"] as? [String])?.contains("hubvessa") == true })
    }

    func testCaptureMediaRendersWhenRequested() async throws {
        guard let outPath = ProcessInfo.processInfo.environment["HUBVESSA_MEDIA_RENDERS"], !outPath.isEmpty else { return }
        let out = URL(fileURLWithPath: outPath)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try await fillMedia()
        let (m, _) = try await model()
        m.openRecords(.files)
        let (win, v) = open(m)
        let prefix = ProcessInfo.processInfo.environment["HUBVESSA_MEDIA_PREFIX"] ?? "v220-media"
        let shots: [(String, String)] = [
            ("image", "a-morning.png"), ("video", "d-walk.mp4"), ("audio", "e-birds.wav"),
            ("pdf", "f-garden-plan.pdf"), ("svg", "g-diagram.svg"), ("large", "z-large.png"), ("grid", "")
        ]
        let only = ProcessInfo.processInfo.environment["HUBVESSA_MEDIA_KINDS"].map { Set($0.split(separator: ",").map(String.init)) }
        for (look, label, appearance) in [(Preferences.Look.light, "light", NSAppearance.Name.aqua), (.dark, "dark", .darkAqua)] {
            win.appearance = NSAppearance(named: appearance)
            m.setLook(look)
            for (kind, name) in shots where only == nil || only!.contains(kind) {
                if kind == "grid" {
                    try await go(m, "hubvessa://files/media/a-morning.png")
                    m.previewing = false; m.thumbnailGrid = true
                } else {
                    try await go(m, DeepLink.files("media/" + name))
                    m.previewing = true; m.thumbnailGrid = false
                }
                m.said = nil
                for _ in 0..<20 { try await Task.sleep(for: .milliseconds(60)); v.layoutSubtreeIfNeeded() }
                win.makeKeyAndOrderFront(nil)
                let target = out.appending(path: "\(prefix)-\(kind)-\(label).png")
                XCTAssertFalse(FileManager.default.fileExists(atPath: target.path), "never overwrite a render")
                if FileManager.default.fileExists(atPath: target.path) { continue }
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                p.arguments = ["-x", "-o", "-l", String(win.windowNumber), target.path]
                try p.run(); p.waitUntilExit()
                XCTAssertEqual(p.terminationStatus, 0)
                XCTAssertTrue(FileManager.default.fileExists(atPath: target.path))
            }
        }
    }
}
