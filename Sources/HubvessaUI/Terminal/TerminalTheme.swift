// The terminal's colours in each theme: text, background, cursor, selection and the 16 that programs name by number.
import SwiftUI
import HubvessaCore

struct TerminalTheme: Equatable, Sendable {
    /// All as 0xRRGGBB. The selection and the staged block are the accent colour laid thinly over the background.
    let id: String, back: UInt32, text: UInt32, cursor: UInt32, onCursor: UInt32, ansi: [UInt32], picked: Double, staged: Double
    init(_ p: Palette) {
        id = p.id
        switch p.id {
        case "light": back = 0xffffff; text = 0x1d1d1f; cursor = 0x007aff; onCursor = 0xffffff; picked = 0.24; staged = 0.07
            ansi = [0x1d1d1f, 0xc41a16, 0x1b7a2e, 0x855400, 0x0b5fad, 0x8a3aa8, 0x0b6b78, 0x66666c, 0x5d6b79, 0xad110d, 0x156b26, 0x744900, 0x0a4f93, 0x742f90, 0x085a66, 0x3a3a3c]
        case "huddy": back = 0x050b14; text = 0xebf5ff; cursor = 0x38bdf8; onCursor = 0x04121f; picked = 0.32; staged = 0.11
            ansi = [0x1e3a5f, 0xfb7185, 0x34d399, 0xfbbf24, 0x38bdf8, 0xc084fc, 0x22d3ee, 0x9dc0e0, 0x7fa3c7, 0xfca5a5, 0x6ee7b7, 0xfcd34d, 0x7dd3fc, 0xd8b4fe, 0x67e8f9, 0xebf5ff]
        case "huddy-slate": back = 0x0a0e14; text = 0xe6edf3; cursor = 0x4493f8; onCursor = 0xffffff; picked = 0.36; staged = 0.12
            ansi = [0x30363d, 0xff7b72, 0x3fb950, 0xd29922, 0x58a6ff, 0xbc8cff, 0x39c5cf, 0xb1bac4, 0x8d96a1, 0xffa198, 0x56d364, 0xe3b341, 0x79c0ff, 0xd2a8ff, 0x56d4dd, 0xffffff]
        default: back = 0x1b1b1d; text = 0xe8e8ec; cursor = 0x0a84ff; onCursor = 0xffffff; picked = 0.4; staged = 0.13
            ansi = [0x3a3a3e, 0xff6961, 0x5dd879, 0xe5c04b, 0x6cb6ff, 0xd18cff, 0x6fd6e8, 0xd1d1d6, 0x98989f, 0xff8b84, 0x86e59c, 0xffe066, 0x93caff, 0xe0adff, 0x98e6f2, 0xffffff]
        }
    }
    /// Text on a coloured place, such as a prompt's segment. Colours that are close to each other there are replaced by white or black; the same colour twice is meant to be unseen.
    static func readable(_ ink: UInt32, on ground: UInt32) -> UInt32 {
        func light(_ v: UInt32) -> Double { func f(_ x: UInt32) -> Double { let c = Double(x & 255) / 255; return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }; return 0.2126 * f(v >> 16) + 0.7152 * f(v >> 8) + 0.0722 * f(v) }
        let g = light(ground), i = light(ink); guard ink != ground, (max(g, i) + 0.05) / (min(g, i) + 0.05) < 3 else { return ink }; return g > 0.18 ? 0x101012 : 0xffffff
    }
    func color(_ v: UInt32, _ a: Double = 1) -> Color { Color(.sRGB, red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, opacity: a) }
    static func ink(_ v: UInt32, _ a: Double = 1) -> CGColor { CGColor(srgbRed: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, alpha: a) }
}
