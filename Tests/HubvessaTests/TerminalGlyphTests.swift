// 1.2.0: the signs of a prompt, ligatures, and the grid they stand on.
// Set HUBVESSA_FONTS to a folder with font files to test those faces too. They are used by this process only and not installed.
import XCTest
import SwiftUI
@testable import HubvessaCore
@testable import HubvessaUI

@MainActor final class TerminalGlyphTests: XCTestCase {
    /// Signs of Powerlevel10k's prompts: separators, a branch, folders, a home, an apple, a lock, a clock, ticks and tools.
    static let prompt: [UInt32] = Array(0xe0a0...0xe0a2) + Array(0xe0b0...0xe0c8) + [0xe0d4, 0xf179, 0xf015, 0xf07c, 0xf115, 0xf023, 0xf017, 0xf00c, 0xf00d, 0xf013, 0xf126, 0xf09b, 0xf0e7, 0xe606, 0xe711, 0xe718, 0xe725, 0xf489, 0xf418, 0xf240, 0xf252]
    static let extra: [String] = {
        guard let p = ProcessInfo.processInfo.environment["HUBVESSA_FONTS"] else { return [] }
        let all = ((try? FileManager.default.contentsOfDirectory(atPath: p)) ?? []).filter { $0.hasSuffix(".ttf") }.map { URL(fileURLWithPath: p).appending(path: $0) }; for u in all { CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil) }
        return Array(Set(all.compactMap { (CTFontManagerCreateFontDescriptorsFromURL($0 as CFURL) as? [CTFontDescriptor])?.first.flatMap { CTFontDescriptorCopyAttribute($0, kCTFontFamilyNameAttribute) as? String } })).sorted()
    }()
    static let registeredHostFonts: [String] = {
        var dirs = [
            FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Fonts"),
            URL(fileURLWithPath: "/Library/Fonts"),
        ]
        if let p = ProcessInfo.processInfo.environment["HUBVESSA_FONTS"] { dirs.insert(URL(fileURLWithPath: p), at: 0) }
        for d in dirs {
            for name in ((try? FileManager.default.contentsOfDirectory(atPath: d.path)) ?? []) {
                let low = name.lowercased()
                guard low.hasSuffix(".ttf") || low.hasSuffix(".otf") else { continue }
                guard low.contains("meslo") || low.contains("nerd") || low.contains("symbols") else { continue }
                CTFontManagerRegisterFontsForURL(d.appending(path: name) as CFURL, .process, nil)
            }
        }
        return (CTFontManagerCopyAvailableFontFamilyNames() as? [String]) ?? NSFontManager.shared.availableFontFamilies
    }()
    var here: [TerminalFont] { [TerminalFont(), TerminalFont(installed: [])] + Self.extra.filter { !$0.hasPrefix("Symbols") }.map { TerminalFont(installed: [$0]) } }

    func testNerdFontsComeInTheRightOrder() {
        func c(_ a: String...) -> (text: String?, signs: [String]) { TerminalFont.choose(a) }
        XCTAssertEqual(c("Menlo", "Hack Nerd Font", "JetBrainsMono Nerd Font Mono", "MesloLGS NF").text, "MesloLGS NF"); XCTAssertEqual(c("FiraCode Nerd Font", "Hack Nerd Font Mono", "JetBrainsMono Nerd Font", "JetBrainsMono Nerd Font Mono").text, "JetBrainsMono Nerd Font Mono")
        XCTAssertEqual(c("FiraCode Nerd Font", "Hack Nerd Font").text, "Hack Nerd Font"); XCTAssertEqual(c("FiraCode Nerd Font Mono", "FiraCode Nerd Font").text, "FiraCode Nerd Font Mono"); XCTAssertEqual(c("Agave Nerd Font Propo", "Agave Nerd Font", "Agave Nerd Font Mono").text, "Agave Nerd Font Mono")
        let s = c("Symbols Nerd Font", "Menlo", "MesloLGS NF", "Hack Nerd Font", "Zed Nerd Font Mono"); XCTAssertEqual(s.text, "MesloLGS NF"); XCTAssertEqual(s.signs, ["Symbols Nerd Font", "Hack Nerd Font", "Zed Nerd Font Mono"], "the others stand behind it")
        let only = c("Menlo", "Symbols Nerd Font Mono"); XCTAssertNil(only.text, "it has no letters"); XCTAssertEqual(only.signs, ["Symbols Nerd Font Mono"]); let none = c("Menlo", "Helvetica"); XCTAssertNil(none.text); XCTAssertEqual(none.signs, [])
    }
    func testTheChainBehindTheFace() throws {
        for f in here { for n in [f.plain, f.bold, f.italic, f.both] {
            let l = try XCTUnwrap(CTFontCopyAttribute(n, kCTFontCascadeListAttribute) as? [CTFontDescriptor]).compactMap { CTFontDescriptorCopyAttribute($0, kCTFontFamilyNameAttribute) as? String }; XCTAssertEqual(l, f.signs + ["Apple Symbols", "Apple Color Emoji"])
        } }
        let bare = TerminalFont(installed: []); XCTAssertNil(bare.family); XCTAssertTrue(bare.plain.isFixedPitch); XCTAssertGreaterThan(bare.cell.width, 5)
    }
    func testNoSignOfAPromptIsAnEmptyBox() throws {
        for f in here { let g = TerminalGlyphs(f); for v in Self.prompt { for face in [TerminalStyleFace.plain, .bold] {
            let s = try XCTUnwrap(g.sign(v, face), String(v, radix: 16)); if case .glyph(let font, let glyph, _) = s { XCTAssertNotEqual(glyph, 0); XCTAssertFalse((CTFontCopyPostScriptName(font) as String).contains("LastResort"), String(v, radix: 16)) }
        } } }
        let f = TerminalFont(installed: Self.registeredHostFonts); guard f.family != nil else { throw XCTSkip("No Nerd Font is available to the test process") }
        for v in Self.prompt where !(0xe0b0...0xe0bf).contains(v) { let g = try XCTUnwrap(f.find(Unicode.Scalar(v)!), "\(f.family!) \(String(v, radix: 16))"); var u = Array(String(Character(Unicode.Scalar(v)!)).utf16), got = [CGGlyph](repeating: 0, count: u.count); XCTAssertTrue(CTFontGetGlyphsForCharacters(g.font, &u, &got, u.count)); XCTAssertEqual(got[0], g.glyph) }
    }
    func testWithoutANerdFontTheUsualSignsAreStillKnown() throws {
        for (v, n) in TerminalGlyphs.stand { XCTAssertNotNil(NSImage(systemSymbolName: n, accessibilityDescription: nil), "\(String(v, radix: 16)) \(n)") }
        XCTAssertNil(TerminalGlyphs(TerminalFont(installed: [])).sign(0x0378), "a character nobody has is left to macOS")
    }
    func testWhereLigaturesAre() {
        func l(_ s: String) -> [String] { TerminalLigature.all(in: Array(s.utf16)).map { "\($0.at.lowerBound)\($0.sign.rawValue)" } }
        XCTAssertEqual(l("p->x => y !== z >= 1 <= 2 === 3 != 4 == 5 <- 6"), ["1->", "5=>", "10!==", "16>=", "21<=", "26===", "32!=", "37==", "42<-"])
        XCTAssertEqual(l("--> ==== <-> --help a-b (?<=x) |-> ->> - > = >"), [], "only when the sign stands by itself")
    }
    /// Every character's glyph begins at its own place, with ligatures or without.
    func testEveryGlyphStaysOnTheGrid() {
        for f in here { let g = TerminalGlyphs(f); for s in ["a -> b => c !== d >= e === f", "fi fl ffi www iii WWW", "0123456789é", "if (x != y) { return x <= y }"] { for face in [TerminalStyleFace.plain, .bold, .italic, .both] {
            let p = g.shape(Array(s.utf16), face); XCTAssertEqual(p.count, s.utf16.count, "one glyph for each place"); for (i, q) in p.enumerated() { XCTAssertEqual(q.index, i); XCTAssertEqual(q.x, CGFloat(i) * f.cell.width, accuracy: 0.001) }
        } } }
    }
    func testAFaceWithItsOwnLigaturesUsesThem() throws {
        guard let n = Self.extra.first(where: { $0.contains("JetBrains") || $0.contains("Fira") }) else { throw XCTSkip("HUBVESSA_FONTS names no such face") }
        let f = TerminalFont(installed: [n]), g = TerminalGlyphs(f); XCTAssertEqual(f.family, n); for l in TerminalLigature.allCases { XCTAssertTrue(g.has(l), l.rawValue) }; XCTAssertFalse(TerminalGlyphs(TerminalFont(installed: [])).has(.right))
    }

    // MARK: Drawn

    /// The columns of dots with ink in them, at two dots a point.
    func ink(_ g: TerminalGlyphs, _ s: String, roomy: Bool = true) -> (columns: Set<Int>, rows: Set<Int>) {
        let t = TerminalScreen(columns: 20, rows: 2); t.feed(s); let k = 2.0, w = Int(20 * g.font.cell.width * k) + 40, h = Int(g.font.cell.height * k) + 40, c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 20, y: CGFloat(h) - 20); c.scaleBy(x: k, y: -k); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true); defer { NSGraphicsContext.current = nil }
        let l = t.line(0)!; var i = 0
        while i < 20 { let cell = l.cells[i]; if TerminalGlyphs.joins(cell) { var j = i + 1; while j < 20, TerminalGlyphs.joins(l.cells[j]) { j += 1 }; g.draw(l.cells[i..<j], [], CGColor(gray: 1, alpha: 1), CGFloat(i) * g.font.cell.width, 0, c); i = j } else { if cell.width > 0 { g.draw(t.string(cell), cell, roomy: roomy, [], CGColor(gray: 1, alpha: 1), CGFloat(i) * g.font.cell.width, 0, c) }; i += 1 } }
        let d = c.data!.assumingMemoryBound(to: UInt8.self); var xs = Set<Int>(), ys = Set<Int>(); for y in 0..<h { for x in 0..<w where d[y * w * 4 + x * 4 + 3] > 40 { xs.insert(x - 20); ys.insert(y - 20) } }; return (xs, ys)
    }
    func testLigaturesFillTheirPlacesAndMoveNothing() {
        for f in here { let g = TerminalGlyphs(f), w = f.cell.width * 2; for l in TerminalLigature.allCases {
            let n = l.rawValue.count, bare = ink(g, "I" + String(repeating: " ", count: n) + "I").columns, with = ink(g, "I" + l.rawValue + "I").columns; XCTAssertTrue(bare.isSubset(of: with), "the bars stay where they are"); let mine = with.subtracting(bare)
            XCTAssertGreaterThanOrEqual(CGFloat(mine.min()!), w * 0.98, l.rawValue); XCTAssertLessThanOrEqual(CGFloat(mine.max()!), w * CGFloat(n + 1) + 1, l.rawValue); XCTAssertGreaterThan(mine.count, Int(w), l.rawValue)
            if [.right, .doubleRight, .equal, .same].contains(l) { let mid = Int(w * 1.0 + w * CGFloat(n) / 2); XCTAssertTrue(mine.contains(mid) && mine.contains(mid - 1) && mine.contains(mid + 1), "\(l.rawValue) is one sign, without a gap") }
        } }
    }
    /// A sign that is wider than its place is made smaller, or uses the empty place after it, and is never cut off.
    func testSignsFitWhereTheyAre() {
        for f in here { let g = TerminalGlyphs(f), w = f.cell.width * 2, h = Int(f.cell.height * 2); for v in Self.prompt { let s = String(Character(Unicode.Scalar(v)!)); for roomy in [true, false] {
            let i = ink(g, s, roomy: roomy), n = String(v, radix: 16); XCTAssertFalse(i.columns.isEmpty, "\(n) is drawn"); XCTAssertGreaterThanOrEqual(i.columns.min() ?? 0, -1, n); XCTAssertLessThanOrEqual(CGFloat(i.columns.max() ?? 0), w * (roomy ? 1.8 : 1) + 1, n); XCTAssertGreaterThanOrEqual(i.rows.min() ?? 0, -1, n); XCTAssertLessThanOrEqual(i.rows.max() ?? 0, h, n)
        } } }
        let g = TerminalGlyphs(TerminalFont()), full = ink(g, "\u{e0b0}"); XCTAssertEqual(full.rows.count, Int(g.font.cell.height * 2), accuracy: 2, "a separator is as tall as its line")
    }
    func testTextOnASegmentCanBeRead() {
        XCTAssertEqual(TerminalTheme.readable(0x3a3a3c, on: 0x0b5fad), 0xffffff); XCTAssertEqual(TerminalTheme.readable(0xffffff, on: 0xe5c04b), 0x101012); XCTAssertEqual(TerminalTheme.readable(0xffffff, on: 0x0b5fad), 0xffffff); XCTAssertEqual(TerminalTheme.readable(0x123456, on: 0x123456), 0x123456)
        let t = TerminalTheme(.of(.light, macIsDark: false)), s = TerminalSession(.local, live: { false }, launch: { _ in .local() }), v = TerminalView(s, t); s.screen.feed("\u{1b}[97;44ma\u{1b}[34;45m\u{e0b0}\u{1b}[0m\u{1b}[97mb"); let p = v.split(s.screen.line(0)!, 0, -1, nil, 0)
        XCTAssertEqual(p[0].ink, 0xffffff); XCTAssertEqual(p[1].ink, t.ansi[4], "a separator keeps its colour"); XCTAssertEqual(p[2].ink, t.ansi[15], "and so does text without a background")
    }
    func testTheRunIsOpenedUnderTheCursor() {
        let s = TerminalSession(.local, live: { false }, launch: { _ in .local() }), v = TerminalView(s, TerminalTheme(.of(.dark, macIsDark: true))); s.screen.feed("a -> b \u{1b}[31mred\u{1b}[0m \u{e0b0}日x"); let l = s.screen.line(0)!
        XCTAssertEqual(Array(v.split(l, 0, -1, nil, 0).prefix(6)).map(\.at), [0..<7, 7..<10, 10..<11, 11..<12, 12..<14, 14..<80]); XCTAssertEqual(Array(v.split(l, 0, 3, nil, 0).prefix(3)).map(\.at), [0..<3, 3..<4, 4..<7])
    }
}
