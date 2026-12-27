// Puts characters on the terminal's grid. Whole runs are shaped together so ligatures form, and every glyph is then set at the start of its own place.
import AppKit
import CoreText
import HubvessaCore

/// Signs made of two or three characters. A face that has them draws them; for one that doesn't, they are drawn here.
enum TerminalLigature: String, CaseIterable {
    case right = "->", left = "<-", doubleRight = "=>", atMost = "<=", atLeast = ">=", equal = "==", unequal = "!=", same = "===", different = "!=="
    private static let known = Dictionary(uniqueKeysWithValues: allCases.map { (Array($0.rawValue.utf16), $0) }), marks = Set("-=<>!|&+*/:~?.#%^$@\\".utf16)
    /// Where they are in a run. One inside a longer row of such characters, as in --> or ====, is left as it is.
    static func all(in t: [UniChar]) -> [(at: Range<Int>, sign: TerminalLigature)] {
        var out: [(at: Range<Int>, sign: TerminalLigature)] = [], i = 0
        while i < t.count { guard marks.contains(t[i]) else { i += 1; continue }; var j = i + 1; while j < t.count, marks.contains(t[j]) { j += 1 }; if (2...3).contains(j - i), let k = known[Array(t[i..<j])] { out.append((i..<j, k)) }; i = j }
        return out
    }
}

@MainActor final class TerminalGlyphs {
    let font: TerminalFont
    init(_ f: TerminalFont) { font = f }
    static var shared = TerminalGlyphs(.shared)
    private struct Key: Hashable { let code: UInt32, face: TerminalStyleFace }
    enum Sign { case glyph(CTFont, CGGlyph, CGRect), symbol(NSImage), dot, line }
    private var signs: [Key: Sign] = [:], own: [String: Bool] = [:], measured: [TerminalStyleFace: (dash: CGRect, bars: CGRect, angle: CGRect)] = [:]
    static func face(_ s: TerminalStyle) -> TerminalStyleFace { s.contains(.bold) ? (s.contains(.italic) ? .both : .bold) : s.contains(.italic) ? .italic : .plain }
    /// Letters, digits and marks that take one place each and are shaped together.
    static func joins(_ c: TerminalCell) -> Bool { c.width == 1 && c.code < 0x300 }

    // MARK: Runs

    struct Placed { let font: CTFont, glyph: CGGlyph, index: Int, x: CGFloat }
    /// Every glyph of a run, set at the start of the place its character has.
    func shape(_ t: [UniChar], _ face: TerminalStyleFace = .plain) -> [Placed] {
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: String(utf16CodeUnits: t, count: t.count), attributes: [.font: font.of(face), .ligature: 1])); var out: [Placed] = []
        for r in CTLineGetGlyphRuns(l) as! [CTRun] {
            let n = CTRunGetGlyphCount(r); guard n > 0 else { continue }; var g = [CGGlyph](repeating: 0, count: n), p = [CGPoint](repeating: .zero, count: n), at = [CFIndex](repeating: 0, count: n)
            CTRunGetGlyphs(r, CFRange(), &g); CTRunGetPositions(r, CFRange(), &p); CTRunGetStringIndices(r, CFRange(), &at)
            let f = (CTRunGetAttributes(r) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            var last = -1, from: CGFloat = 0
            for k in 0..<n { if at[k] != last { last = at[k]; from = p[k].x }; out.append(Placed(font: f, glyph: g[k], index: at[k], x: CGFloat(at[k]) * font.cell.width + p[k].x - from)) } // an accent keeps its distance from its letter
        }
        return out
    }
    /// Whether the face itself turns these characters into one sign.
    func has(_ l: TerminalLigature, _ face: TerminalStyleFace = .plain) -> Bool {
        let key = "\(face.rawValue)\(l.rawValue)"; if let k = own[key] { return k }
        let t = Array(l.rawValue.utf16), whole = shape(t, face).map(\.glyph), single = t.compactMap { Unicode.Scalar($0).flatMap { TerminalFont.glyph(font.of(face), $0) } }
        own[key] = whole != single; return whole != single
    }
    /// x is where the run starts, y the top of its line.
    func draw(_ cells: ArraySlice<TerminalCell>, _ style: TerminalStyle, _ ink: CGColor, _ x: CGFloat, _ y: CGFloat, _ c: CGContext) {
        let face = Self.face(style); var t = cells.map { $0.code < 0x20 ? 32 : UniChar($0.code) }; let mine = TerminalLigature.all(in: t).filter { !has($0.sign, face) }
        for l in mine { for i in l.at { t[i] = 32 } }
        c.saveGState(); c.translateBy(x: x, y: y + font.rise); c.scaleBy(x: 1, y: -1); c.textMatrix = .identity; c.setFillColor(ink)
        if t.contains(where: { $0 != 32 }) {
            let p = shape(t, face); var i = 0
            while i < p.count { var j = i + 1; while j < p.count, p[j].font === p[i].font { j += 1 }; CTFontDrawGlyphs(p[i].font, p[i..<j].map(\.glyph), p[i..<j].map { CGPoint(x: $0.x, y: 0) }, j - i, c); i = j }
        }
        c.setStrokeColor(ink); for l in mine { stroke(l.sign, CGFloat(l.at.lowerBound) * font.cell.width, face, c) }
        c.restoreGState()
    }
    /// Drawn with the weight and height of the face's own - = and >, in one stroke.
    private func stroke(_ l: TerminalLigature, _ x: CGFloat, _ face: TerminalStyleFace, _ c: CGContext) {
        let m = measured[face] ?? { let f = font.of(face); func box(_ s: Unicode.Scalar) -> CGRect { guard var g = TerminalFont.glyph(f, s) else { return CGRect(x: 1, y: 3, width: 5, height: 1) }; return CTFontGetBoundingRectsForGlyphs(f, .horizontal, &g, nil, 1) }; let m = (box("-"), box("="), box(">")); measured[face] = m; return m }()
        let w = font.cell.width * CGFloat(l.rawValue.count), th = max(1, m.dash.height), a = max(0.6, m.dash.minX * 0.7), b = w - a, mid = m.bars.midY, gap = (m.bars.height - th) / 2, p = CGMutablePath()
        func line(_ q: [CGPoint]) { p.addLines(between: q.map { CGPoint(x: x + $0.x, y: $0.y) }) }
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        c.setLineWidth(th); c.setLineJoin(.miter); c.setLineCap(.butt)
        switch l {
        case .right, .left:
            let r = m.angle.height * 0.36, tip = b - th * 0.7, y = m.dash.midY, f: (CGFloat) -> CGFloat = { l == .right ? $0 : w - $0 }
            line([at(f(a), y), at(f(tip), y)]); line([at(f(tip - r), y + r), at(f(tip), y), at(f(tip - r), y - r)])
        case .doubleRight:
            let r = gap + m.angle.height * 0.24, tip = b - th * 0.7; for s in [gap, -gap] { line([at(a, mid + s), at(tip - gap, mid + s)]) }; line([at(tip - r, mid + r), at(tip, mid), at(tip - r, mid - r)])
        case .atMost, .atLeast:
            let r = font.cell.width * 0.6, up = m.angle.height * 0.4, y = mid + th * 0.9, f: (CGFloat) -> CGFloat = { l == .atLeast ? w / 2 + $0 : w / 2 - $0 }
            line([at(f(-r), y + up), at(f(r), y), at(f(-r), y - up)]); line([at(w / 2 - r, y - up - th * 1.9), at(w / 2 + r, y - up - th * 1.9)])
        case .equal, .unequal: for s in [gap, -gap] { line([at(a, mid + s), at(b, mid + s)]) }
        case .same, .different: let g = max(gap * 1.45, th * 1.9); for s in [g, 0, -g] { line([at(a, mid + s), at(b, mid + s)]) }
        }
        if l == .unequal || l == .different { let r = m.angle.height * 0.62; line([at(w / 2 - r * 0.42, mid - r), at(w / 2 + r * 0.42, mid + r)]) }
        c.addPath(p); c.strokePath()
    }

    // MARK: Signs

    static func isPrivate(_ v: UInt32) -> Bool { (0xe000...0xf8ff).contains(v) || (0xf0000...0x10fffd).contains(v) }
    /// What stands for a character. Never the empty box for a prompt's sign: without a Nerd Font it is one of macOS's own symbols, or a dot.
    func sign(_ code: UInt32, _ face: TerminalStyleFace = .plain) -> Sign? {
        let k = Key(code: code, face: face); if let s = signs[k] { return s }; guard let v = Unicode.Scalar(code) else { return nil }
        let s: Sign? = if (0xe0b0...0xe0bf).contains(code) { .line } else if let (f, g) = font.find(v, face) { { var g = g; return .glyph(f, g, CTFontGetBoundingRectsForGlyphs(f, .horizontal, &g, nil, 1)) }() }
            else if !Self.isPrivate(code) { nil } else if let n = Self.stand[code], let i = NSImage(systemSymbolName: n, accessibilityDescription: nil) { .symbol(i) } else { .dot }
        signs[k] = s; return s
    }
    /// One character that is not part of a run. roomy says that the place after it is empty, so a prompt's sign may use it too.
    func draw(_ text: String, _ cell: TerminalCell, roomy: Bool, _ style: TerminalStyle, _ ink: CGColor, _ x: CGFloat, _ y: CGFloat, _ c: CGContext) {
        let w = font.cell.width, h = font.cell.height, icon = Self.isPrivate(cell.code), room = w * (CGFloat(max(1, Int(cell.width))) + (icon && roomy ? 0.7 : 0)) // a little of the empty place is left
        func placed(_ size: CGSize) -> (CGRect, CGFloat) { // in the middle of its place, smaller when it would not fit
            let k = min(1, room / max(size.width, 0.1), (h - 1) / max(size.height, 0.1)), z = CGSize(width: size.width * k, height: size.height * k), span = z.width <= w ? w * CGFloat(max(1, Int(cell.width))) : room
            return (CGRect(x: x + (span - z.width) / 2, y: y + (h - z.height) / 2, width: z.width, height: z.height), k)
        }
        c.saveGState(); defer { c.restoreGState() }; c.setFillColor(ink); c.setStrokeColor(ink)
        switch cell.code < 0x110000 ? sign(cell.code, Self.face(style)) : nil {
        case .line: powerline(cell.code, CGRect(x: Self.snap(x), y: y, width: Self.snap(x + w) - Self.snap(x), height: h), c)
        case .glyph(let f, let g, let b):
            // Lines and blocks reach over their edges on purpose, and small overhangs are how letters are made.
            let fits = !icon && ((0x2500...0x259f).contains(cell.code) || b.width <= room * 1.12 && b.height <= h * 1.05); let (r, k) = placed(b.size)
            if fits { c.translateBy(x: x, y: y + font.rise); c.scaleBy(x: 1, y: -1) } else { c.translateBy(x: r.minX, y: r.maxY); c.scaleBy(x: k, y: -k); c.translateBy(x: -b.minX, y: -b.minY) }
            c.textMatrix = .identity; CTFontDrawGlyphs(f, [g], [.zero], 1, c)
        case .symbol(let i):
            let t = i.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium).applying(.init(paletteColors: [NSColor(cgColor: ink) ?? .textColor]))) ?? i
            t.draw(in: placed(t.size).0, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        case .dot: c.fillEllipse(in: CGRect(x: x + w / 2 - 1.5, y: y + h / 2 - 1.5, width: 3, height: 3))
        case nil: // joined characters, such as a letter with an accent or a family of emoji
            let l = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font.of(Self.face(style)), .init(kCTForegroundColorAttributeName as String): ink])), k = min(1, room * 1.12 / max(0.1, CTLineGetTypographicBounds(l, nil, nil, nil)))
            c.translateBy(x: x, y: y + font.rise); c.scaleBy(x: k, y: -k); c.textMatrix = .identity; c.textPosition = .zero; CTLineDraw(l, c)
        }
    }
    /// To the edge of a dot on a Retina screen, so two coloured places side by side leave no seam.
    static func snap(_ x: CGFloat) -> CGFloat { (x * 2).rounded() / 2 }
    /// The separators are drawn to the edges of their place, whatever the face, so they join the colours on both sides.
    private func powerline(_ v: UInt32, _ r: CGRect, _ c: CGContext) {
        let a = CGPoint(x: r.minX, y: r.minY), b = CGPoint(x: r.maxX, y: r.minY), d = CGPoint(x: r.minX, y: r.maxY), e = CGPoint(x: r.maxX, y: r.maxY)
        func fill(_ p: [CGPoint]) { c.addLines(between: p); c.closePath(); c.fillPath() }
        func line(_ p: [CGPoint]) { c.clip(to: r); c.setLineWidth(1); c.addLines(between: p); c.strokePath() }
        func round(_ x: CGFloat, _ full: Bool) { c.clip(to: r); let o = CGRect(x: x - r.width, y: r.minY, width: 2 * r.width, height: r.height); if full { c.fillEllipse(in: o) } else { c.setLineWidth(1); c.strokeEllipse(in: o.insetBy(dx: 0.5, dy: 0.5)) } }
        switch v {
        case 0xe0b0: fill([a, CGPoint(x: r.maxX, y: r.midY), d]); case 0xe0b1: line([a, CGPoint(x: r.maxX - 0.5, y: r.midY), d]); case 0xe0b2: fill([b, CGPoint(x: r.minX, y: r.midY), e]); case 0xe0b3: line([b, CGPoint(x: r.minX + 0.5, y: r.midY), e])
        case 0xe0b4: round(r.minX, true); case 0xe0b5: round(r.minX, false); case 0xe0b6: round(r.maxX, true); case 0xe0b7: round(r.maxX, false)
        case 0xe0b8: fill([a, e, d]); case 0xe0ba: fill([b, e, d]); case 0xe0bc: fill([a, b, d]); case 0xe0be: fill([a, b, e])
        case 0xe0b9, 0xe0bf: line([a, e]); default: line([b, d])
        }
    }
    /// macOS's own symbols for the signs that prompts use most.
    static let stand: [UInt32: String] = [
        0xf179: "apple.logo", 0xe711: "apple.logo", 0xf015: "house.fill", 0xf07b: "folder.fill", 0xf07c: "folder.fill", 0xf114: "folder", 0xf115: "folder", 0xe5fe: "folder.fill", 0xe5ff: "folder.fill", 0xf023: "lock.fill", 0xf13e: "lock.open.fill",
        0xe0a0: "arrow.triangle.branch", 0xf126: "arrow.triangle.branch", 0xe725: "arrow.triangle.branch", 0xf418: "arrow.triangle.branch", 0xe702: "arrow.triangle.branch", 0xf1d3: "arrow.triangle.branch", 0xf09b: "chevron.left.forwardslash.chevron.right", 0xf113: "chevron.left.forwardslash.chevron.right",
        0xe0a2: "lock.fill", 0xf017: "clock", 0xe384: "clock", 0xf252: "hourglass", 0xf00c: "checkmark", 0xf42e: "checkmark", 0xf00d: "xmark", 0xf467: "xmark", 0xf013: "gearshape.fill", 0xf085: "gearshape.2.fill", 0xf423: "gearshape", 0xf0e7: "bolt.fill", 0xf0ac: "globe",
        0xf240: "battery.100", 0xf242: "battery.50", 0xf244: "battery.0", 0xf0a0: "internaldrive", 0xf1c0: "cylinder.fill", 0xf12a: "exclamationmark", 0xf06a: "exclamationmark.circle.fill", 0xf071: "exclamationmark.triangle.fill", 0xf059: "questionmark.circle.fill", 0xf128: "questionmark",
        0xf1eb: "wifi", 0xf120: "terminal", 0xf489: "terminal", 0xf019: "arrow.down.circle", 0xf093: "arrow.up.circle", 0xf01a: "arrow.down.circle", 0xf01b: "arrow.up.circle", 0xf02b: "tag.fill", 0xf02e: "bookmark.fill", 0xf461: "bookmark.fill", 0xf007: "person.fill", 0xf005: "star.fill",
        0xf111: "circle.fill", 0xf10c: "circle", 0xf055: "plus.circle.fill", 0xf067: "plus", 0xf068: "minus", 0xf040: "pencil", 0xf044: "square.and.pencil", 0xf053: "chevron.left", 0xf054: "chevron.right", 0xf15b: "doc.fill", 0xf15c: "doc.text.fill", 0xf002: "magnifyingglass", 0xf0c2: "cloud.fill", 0xf21b: "eye.slash", 0xf308: "shippingbox.fill",
    ]
}
