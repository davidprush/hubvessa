// The four themes. Every colour, corner and typeface in the window comes from here.
import SwiftUI
import HubvessaCore

public struct Palette: Equatable, Sendable {
    public let id: String, name: String
    /// `native` themes use macOS's own type and materials; the other two keep the HUD look.
    let native: Bool, dark: Bool
    let bg, win, bar, sf, card, dim, bd, bs, tx, t2, mu, ac, gn, am, rd, pu, cy, pri, pt, sel: Color
    /// Set inside a selected row, where everything is drawn on the accent colour.
    var lit = false
    private init(_ id: String, _ name: String, native: Bool = false, dark: Bool = true, line: Color? = nil, edge: Color? = nil, _ h: [UInt32]) {
        self.id = id; self.name = name; self.native = native; self.dark = dark
        let c = h.map { Color(.sRGB, red: Double($0 >> 16) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255) }
        bg = c[0]; win = c[1]; bar = c[2]; sf = c[3]; card = c[4]; dim = c[5]; bd = line ?? c[6]; bs = edge ?? c[7]; tx = c[8]; t2 = c[9]; mu = c[10]; ac = c[11]; gn = c[12]; am = c[13]; rd = c[14]; pu = c[15]; cy = c[16]; pri = c[17]; pt = c[18]; sel = c[19]
    }
    public static let dark = Palette("dark", "Dark", native: true, line: .white.opacity(0.13), edge: .white.opacity(0.18), [0x1e1e1e, 0x1e1e1e, 0x242427, 0x2c2c2e, 0x323236, 0x28282c, 0, 0, 0xf5f5f7, 0xc7c7cc, 0x98989d, 0x0a84ff, 0x30d158, 0xffd60a, 0xff453a, 0xbf5af2, 0x64d2ff, 0x0a84ff, 0xffffff, 0x0a84ff])
    public static let light = Palette("light", "Light", native: true, dark: false, line: .black.opacity(0.11), edge: .black.opacity(0.16), [0xf5f5f7, 0xf5f5f7, 0xfafafa, 0xffffff, 0xffffff, 0xf4f4f6, 0, 0, 0x1d1d1f, 0x3a3a3c, 0x6e6e73, 0x007aff, 0x248a3d, 0xa05a00, 0xd70015, 0x8944ab, 0x0071a4, 0x007aff, 0xffffff, 0x007aff])
    public static let huddy = Palette("huddy", "HUDdy", [0x04080f, 0x070d16, 0x0a1420, 0x0b1523, 0x0f1c2e, 0x0b1422, 0x1e3a5f, 0x2d5a8e, 0xebf5ff, 0x9dc0e0, 0x7fa3c7, 0x38bdf8, 0x34d399, 0xfbbf24, 0xfb7185, 0xc084fc, 0x22d3ee, 0x38bdf8, 0x04121f, 0x0d2c44])
    public static let slate = Palette("huddy-slate", "HUDdy Slate", [0x080b10, 0x0d1117, 0x11161e, 0x11161e, 0x161b22, 0x12161d, 0x30363d, 0x484f58, 0xe6edf3, 0xa9b3bf, 0x8d96a1, 0x4493f8, 0x3fb950, 0xd29922, 0xf85149, 0xbc8cff, 0x56d4dd, 0x2a74d8, 0xffffff, 0x152a45])
    /// System follows macOS, and only ever to Dark or Light.
    static func of(_ l: Preferences.Look, macIsDark: Bool) -> Palette { switch l { case .system: macIsDark ? .dark : .light; case .dark: .dark; case .light: .light; case .huddy: .huddy; case .slate: .slate } }

    func tone(_ t: Tone) -> Color {
        if lit { return t == .text ? .white : .white.opacity(0.85) }
        return switch t { case .accent: ac; case .good: gn; case .warn: am; case .plum: pu; case .cyan: cy; case .bad: rd; case .plain: t2; case .muted: mu; case .text: tx }
    }
    var selected: Palette { var p = self; p.lit = native; return p }

    // Shape and type. The native themes have hairlines, soft corners and the system typeface.
    var hair: CGFloat { native ? 0.5 : 1 }
    var faint: Color { native ? bd.opacity(0.65) : bd.opacity(0.55) }
    var corner: CGFloat { native ? 12 : 4 }
    var control: CGFloat { native ? 7 : 6 }
    /// Small labels: monospaced in the HUD themes, the system typeface with even digits in the native ones.
    func label(_ s: CGFloat, _ w: Font.Weight = .medium) -> Font { native ? .system(size: s, weight: w == .medium ? .regular : w).monospacedDigit() : .system(size: s, weight: w, design: .monospaced) }
    func kern(_ k: CGFloat) -> CGFloat { native ? 0.1 : k }
    // What sits on a panel lets the material show through.
    var knob: Color { native ? (dark ? .white.opacity(0.09) : .white.opacity(0.75)) : sf }
    var field: Color { native ? (dark ? .white.opacity(0.08) : .white.opacity(0.8)) : sf }
    var theirs: Color { native ? (dark ? .white.opacity(0.11) : .black.opacity(0.065)) : sf }
    var track: Color { native ? (dark ? .white.opacity(0.07) : .black.opacity(0.055)) : .clear }
    var thumb: Color { native ? (dark ? Color(.sRGB, red: 0.388, green: 0.388, blue: 0.4) : .white) : sel }
}
enum Tone: Sendable { case accent, good, warn, plum, cyan, bad, plain, muted, text }

private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette.dark }
private struct AwakeKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var pal: Palette { get { self[PaletteKey.self] } set { self[PaletteKey.self] = newValue } }
    /// Pictures draw the materials as in the front window. A real window follows its own state.
    var awake: Bool { get { self[AwakeKey.self] } set { self[AwakeKey.self] = newValue } }
}
extension Font { static func ui(_ s: CGFloat, _ w: Font.Weight = .regular) -> Font { .system(size: s, weight: w) } }
