// Which faces the terminal draws with. A Nerd Font is used when one is installed, and the others stand behind it for the signs it lacks.
import AppKit
import CoreText

@MainActor struct TerminalFont {
    let plain, bold, italic, both: NSFont, cell: CGSize, rise: CGFloat
    /// The family text is drawn in, or nil for macOS's own monospaced face.
    let family: String?
    /// The families asked for a sign that the text face does not have, in this order.
    let signs: [String]
    private let behind: [NSFont]
    static var shared = TerminalFont()

    /// The best known first. The -Mono ones keep their signs in one place.
    static let preferred = ["MesloLGS NF", "MesloLGS Nerd Font Mono", "MesloLGS Nerd Font", "JetBrainsMono Nerd Font Mono", "JetBrainsMono Nerd Font", "Hack Nerd Font Mono", "Hack Nerd Font", "FiraCode Nerd Font Mono", "FiraCode Nerd Font", "CaskaydiaCove Nerd Font Mono", "CaskaydiaCove Nerd Font"]
    static let symbols = ["Symbols Nerd Font Mono", "Symbols Nerd Font"]
    /// The text family and the ones behind it, from what is installed.
    static func choose(_ all: [String]) -> (text: String?, signs: [String]) {
        let have = Set(all), known = preferred.filter(have.contains), rest = all.filter { f in !preferred.contains(f) && !symbols.contains(f) && !f.contains("Propo") && !f.hasSuffix("NFP") && (f.contains("Nerd Font") || f.hasSuffix(" NF") || f.hasSuffix(" NFM")) }.sorted { ($0.contains("Mono") ? 0 : 1, $0) < ($1.contains("Mono") ? 0 : 1, $1) }
        let text = known.first ?? rest.first
        // Older Nerd Fonts and newer ones keep some signs in different places, so more than one is asked.
        return (text, (symbols.filter(have.contains) + known + rest.prefix(3)).filter { $0 != text })
    }

    init(_ size: CGFloat = 12.5, installed: [String] = NSFontManager.shared.availableFontFamilies) {
        let made = Self.choose(installed), fm = NSFontManager.shared
        let cascade = (made.signs + ["Apple Symbols", "Apple Color Emoji"]).map { NSFontDescriptor(fontAttributes: [.family: $0]) }
        func behindIt(_ f: NSFont) -> NSFont { NSFont(descriptor: f.fontDescriptor.addingAttributes([.cascadeList: cascade]), size: size) ?? f }
        func even(_ f: NSFont) -> Bool { Self.advance(f, 0x69) == Self.advance(f, 0x4d) && Self.advance(f, 0x4d) > 0 }
        if let t = made.text, let f = fm.font(withFamily: t, traits: [], weight: 5, size: size), even(f) {
            func face(_ m: NSFontTraitMask, _ w: Int) -> NSFont? { fm.font(withFamily: t, traits: m, weight: w, size: size).flatMap { Self.advance($0, 0x4d) == Self.advance(f, 0x4d) ? behindIt($0) : nil } }
            family = t; plain = behindIt(f); bold = face(.boldFontMask, 9) ?? plain; italic = face(.italicFontMask, 5) ?? plain; both = face([.boldFontMask, .italicFontMask], 9) ?? bold
        } else {
            func face(_ w: NSFont.Weight, slanted: Bool = false) -> NSFont {
                let f = NSFont.monospacedSystemFont(ofSize: size, weight: w); return behindIt(slanted ? NSFont(descriptor: f.fontDescriptor.withSymbolicTraits(f.fontDescriptor.symbolicTraits.union(.italic)), size: size) ?? f : f)
            }
            family = nil; plain = face(.regular); bold = face(.bold); italic = face(.regular, slanted: true); both = face(.bold, slanted: true)
        }
        signs = made.signs; behind = made.signs.compactMap { fm.font(withFamily: $0, traits: [], weight: 5, size: size) }
        let up = CTFontGetAscent(plain), low = CTFontGetDescent(plain)
        cell = CGSize(width: Self.advance(plain, 0x30), height: ceil(up + low + CTFontGetLeading(plain)) + 2); rise = ((cell.height - up - low) / 2 + up).rounded()
    }
    private static func advance(_ f: NSFont, _ c: UniChar) -> CGFloat { var c = c, g = CGGlyph(), a = CGSize.zero; guard CTFontGetGlyphsForCharacters(f, &c, &g, 1) else { return 0 }; CTFontGetAdvancesForGlyphs(f, .horizontal, &g, &a, 1); return a.width }
    func of(_ s: TerminalStyleFace) -> NSFont { switch s { case .plain: plain; case .bold: bold; case .italic: italic; case .both: both } }

    nonisolated static func glyph(_ f: CTFont, _ v: Unicode.Scalar) -> CGGlyph? { var u = Array(String(Character(v)).utf16), g = [CGGlyph](repeating: 0, count: u.count); return CTFontGetGlyphsForCharacters(f, &u, &g, u.count) && g[0] != 0 ? g[0] : nil }
    /// The face and glyph for a character: the text face, then the Nerd Fonts behind it, then whatever macOS finds. Nil when only an empty box would be left.
    func find(_ v: Unicode.Scalar, _ face: TerminalStyleFace = .plain) -> (font: CTFont, glyph: CGGlyph)? {
        let f = of(face); for x in [f] + behind { if let g = Self.glyph(x, v) { return (x, g) } }
        let s = String(Character(v)), other = CTFontCreateForString(f, s as CFString, CFRange(location: 0, length: s.utf16.count))
        guard !(CTFontCopyPostScriptName(other) as String).contains("LastResort") else { return nil }; return Self.glyph(other, v).map { (other, $0) }
    }
}
enum TerminalStyleFace: Int { case plain, bold, italic, both }
