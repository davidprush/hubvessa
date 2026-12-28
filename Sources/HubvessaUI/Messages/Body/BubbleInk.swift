// The colours inside a bubble, so text reads the same on the owner's blue one and the Coordinator's neutral one.
import SwiftUI
import HubvessaCore

struct BubbleInk: Equatable {
    let text, soft, link, codeBack, line, bar, head: Color
    init(_ p: Palette, mine: Bool) {
        if mine, p.native { // white on the accent colour
            text = .white; soft = .white.opacity(0.86); link = .white; codeBack = .black.opacity(0.2); line = .white.opacity(0.4); bar = .white.opacity(0.75); head = .black.opacity(0.13)
        } else {
            text = p.tx; soft = p.t2; link = p.native ? (p.dark ? Color(.sRGB, red: 0.55, green: 0.78, blue: 1) : Color(.sRGB, red: 0, green: 0.38, blue: 0.82)) : p.ac
            codeBack = p.dark ? .white.opacity(0.1) : .black.opacity(0.07); line = p.native ? (p.dark ? .white.opacity(0.2) : .black.opacity(0.17)) : p.bs; bar = p.ac.opacity(0.8); head = p.dark ? .white.opacity(0.06) : .black.opacity(0.045)
        }
    }
}
/// A code card has its own solid background, so its colours are the same in both bubbles.
struct CodeInk: Equatable {
    let back, bar, line, text, soft: Color
    private let hues: [UInt32]
    static func rgb(_ h: UInt32) -> Color { Color(.sRGB, red: Double(h >> 16) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255) }
    init(_ p: Palette) {
        // keyword, string, comment, flag, variable, number, type, key, added, removed, mark
        if !p.dark { hues = [0x9b2393, 0x1b7a2e, 0x5d6b79, 0x0b5fad, 0x8a4b00, 0x1c00cf, 0x3e6d74, 0x0b5fad, 0x1b7a2e, 0xc41a16, 0x6b36a8] }
        else if p.native { hues = [0xff7ab2, 0x7fd98a, 0x98a2ad, 0x6cb6ff, 0xffb45e, 0xd9c97c, 0x78dce8, 0x6cb6ff, 0x7fd98a, 0xff8170, 0xc9a7ff] }
        else if p.id == "huddy" { hues = [0xc084fc, 0x34d399, 0x7fa3c7, 0x38bdf8, 0xfbbf24, 0xfca5a5, 0x22d3ee, 0x38bdf8, 0x34d399, 0xfb7185, 0xc084fc] }
        else { hues = [0xff7b72, 0x7ee787, 0x8d96a1, 0x79c0ff, 0xffa657, 0xd2a8ff, 0x56d4dd, 0x79c0ff, 0x7ee787, 0xff7b72, 0xbc8cff] }
        back = Self.rgb(p.native ? (p.dark ? 0x1b1b1d : 0xfcfcfd) : p.id == "huddy" ? 0x050b14 : 0x0a0e14); bar = Self.rgb(p.native ? (p.dark ? 0x29292c : 0xf0f0f3) : p.id == "huddy" ? 0x0c1827 : 0x131922)
        line = p.native ? (p.dark ? .white.opacity(0.16) : .black.opacity(0.15)) : p.bd; text = p.native ? Self.rgb(p.dark ? 0xe8e8ec : 0x1d1d1f) : p.tx; soft = Self.rgb(p.native ? (p.dark ? 0xb4b4ba : 0x55555a) : p.id == "huddy" ? 0x9dc0e0 : 0xa9b3bf)
    }
    func hue(_ k: CodeToken.Kind) -> UInt32? { switch k { case .plain: nil; case .keyword: hues[0]; case .string: hues[1]; case .comment: hues[2]; case .flag: hues[3]; case .variable: hues[4]; case .number: hues[5]; case .type: hues[6]; case .key: hues[7]; case .added: hues[8]; case .removed: hues[9]; case .mark: hues[10] } }
    func color(_ k: CodeToken.Kind) -> Color { hue(k).map(Self.rgb) ?? text }
}
