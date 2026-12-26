// What one place on the terminal holds, and how wide a character is there.
import Foundation

public struct TerminalStyle: OptionSet, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let bold = TerminalStyle(rawValue: 1), dim = TerminalStyle(rawValue: 2), italic = TerminalStyle(rawValue: 4), underline = TerminalStyle(rawValue: 8)
    public static let inverse = TerminalStyle(rawValue: 16), hidden = TerminalStyle(rawValue: 32), strike = TerminalStyle(rawValue: 64)
}
/// The theme's own colour, one of the 256 numbered ones, or an exact one.
public struct TerminalColor: Hashable, Sendable {
    let raw: UInt32
    public static let usual = TerminalColor(raw: 0)
    public static func number(_ n: Int) -> TerminalColor { TerminalColor(raw: 1 << 24 | UInt32(clamping: min(max(n, 0), 255))) }
    public static func exact(_ r: Int, _ g: Int, _ b: Int) -> TerminalColor { func c(_ v: Int) -> UInt32 { UInt32(min(max(v, 0), 255)) }; return TerminalColor(raw: 2 << 24 | c(r) << 16 | c(g) << 8 | c(b)) }
    /// The colour as 0xRRGGBB, with the theme's 16 for the first numbers.
    public func rgb(_ ansi: [UInt32], usual: UInt32) -> UInt32 {
        switch raw >> 24 {
        case 0: return usual
        case 2: return raw & 0xffffff
        default:
            let n = Int(raw & 255)
            if n < 16 { return ansi[n] }
            if n >= 232 { let g = UInt32(8 + (n - 232) * 10); return g << 16 | g << 8 | g }
            func level(_ v: Int) -> UInt32 { v == 0 ? 0 : UInt32(55 + v * 40) }
            let k = n - 16; return level(k / 36) << 16 | level(k / 6 % 6) << 8 | level(k % 6)
        }
    }
    /// 0 to 15, or nil for any other colour.
    public var ansi: Int? { raw >> 24 == 1 && raw & 255 < 16 ? Int(raw & 255) : nil }
}
public struct TerminalCell: Equatable, Sendable {
    /// A Unicode scalar, or from 0x110000 on a combined character kept by the screen.
    public var code: UInt32 = 32
    public var ink = TerminalColor.usual, back = TerminalColor.usual, style: TerminalStyle = []
    /// 2 for a wide character, and 0 for the place it also covers.
    public var width: UInt8 = 1
    public init() {}
    var isBlank: Bool { code == 32 && back == .usual && style.isDisjoint(with: [.inverse, .underline, .strike]) && width == 1 }
}
public struct TerminalLine: Equatable, Sendable {
    public var cells: [TerminalCell]
    /// The text goes on in the next line without a line break.
    public var wraps = false
    func trimmed() -> TerminalLine { var l = self; if !wraps { while let c = l.cells.last, c.isBlank { l.cells.removeLast() } }; return l }
}
enum TerminalWidth {
    static func of(_ s: Unicode.Scalar) -> Int {
        let v = s.value
        if v < 0x300 { return v == 0xad ? 0 : 1 }
        switch s.properties.generalCategory { case .nonspacingMark, .enclosingMark, .format: return 0; default: break }
        if (0x1f3fb...0x1f3ff).contains(v) { return 0 } // skin tones belong to the emoji before them
        switch v {
        case 0x1100...0x115f, 0x2e80...0x303e, 0x3041...0x4dbf, 0x4e00...0xa4cf, 0xa960...0xa97f, 0xac00...0xd7a3, 0xf900...0xfaff, 0xfe30...0xfe6f, 0xff00...0xff60, 0xffe0...0xffe6, 0x20000...0x3fffd: return 2
        default: return s.properties.isEmojiPresentation ? 2 : 1
        }
    }
}
