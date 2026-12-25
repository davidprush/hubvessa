// A made-up conversation with Markdown, code and pictures. No real person, Mac, file or key appears here.
import AppKit
import ImageIO
import UniformTypeIdentifiers
@testable import HubvessaCore

enum RichDemo {
    static let zsh = """
        (
          set -euo pipefail
          local bed plan_file
          bed="$(basename "${PWD}")"
          case "${bed:l}" in
            herbs)  plan_file="herbs.md" ;;
            roses)  plan_file="roses.md" ;;
          esac
          garden-plan --water 12 --notes "$HOME/Garden/$plan_file"   # this bed's own plan, with a comment that is long enough to need more room than the card has
        )
        """
    static let swift = """
        /// How much water a bed needs today.
        func water(for bed: Bed, rain: Double) -> Double {
            guard rain < 12 else { return 0 }
            return bed.area * 1.5 // litres
        }
        """
    static let plan = """
        # Garden planner 2.1 is ready

        The new sheet passed **every check** with *zero* warnings, and the old one is ~~deleted~~ kept. Run `garden-plan --help` for the options.

        ## What changed
        - Beds can be **moved** and turned
          - Snapping is on by default
        - Labels show both names
        1. Open the sheet
        2. Pick a bed
        - [x] Drawn in both themes
        - [ ] Printed on paper

        | Bed | Plants | Water |
        | :-- | :-: | --: |
        | Herbs | Basil, thyme | 4 l |
        | Roses | Climbers | 12 l |

        > The planting list stays read-only until you say so.

        ---
        Read more in the [planner notes](https://example.com/planner).

        ```swift
        \(swift)
        ```
        """
    static let install = """
        Here is the block for each Mac, and the pictures from the check.

        ```zsh
        \(zsh)
        ```
        """
    static let ask = """
        Please set up the **garden planner** on both demo Macs:
        1. Use `garden-plan` 2.1
        2. Send the pictures, as in [last week's note](https://example.com/note)
        > Keep the beds as they are.
        """
    static let names = ["overview.png", "herb-bed.jpg", "rose-arch.png", "pond.tiff", "greenhouse.png"]

    /// A small landscape in the colours given, so no two pictures look alike.
    static func picture(_ i: Int, _ w: Int = 1440, _ h: Int = 900) -> CGImage {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!, W = CGFloat(w), H = CGFloat(h)
        func col(_ hue: CGFloat, _ s: CGFloat, _ b: CGFloat) -> CGColor { NSColor(colorSpace: .sRGB, hue: hue.truncatingRemainder(dividingBy: 1), saturation: s, brightness: b, alpha: 1).cgColor }
        let k = CGFloat(i) * 0.17
        c.setFillColor(col(0.55 + k, 0.5, 0.85)); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
        c.setFillColor(col(0.13 + k, 0.7, 1)); c.fillEllipse(in: CGRect(x: W * 0.68, y: H * 0.62, width: H * 0.2, height: H * 0.2))
        for r in 0..<3 { c.setFillColor(col(0.33 + k * 0.5, 0.6, 0.72 - CGFloat(r) * 0.17)); c.fillEllipse(in: CGRect(x: W * (CGFloat(r) * 0.3 - 0.25), y: -H * (0.35 + CGFloat(r) * 0.08), width: W * 0.85, height: H * 0.85)) }
        for b in 0..<9 { c.setFillColor(col(0.9 + k + CGFloat(b) * 0.03, 0.65, 0.95)); c.fillEllipse(in: CGRect(x: W * (0.08 + CGFloat(b) * 0.1), y: H * (0.12 + CGFloat(b % 3) * 0.06), width: H * 0.06, height: H * 0.06)) }
        return c.makeImage()!
    }
    static func data(_ i: CGImage, _ t: UTType) -> Data {
        let d = NSMutableData(), o = CGImageDestinationCreateWithData(d, t.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(o, i, nil); CGImageDestinationFinalize(o); return d as Data
    }
    static func file(_ i: Int, _ name: String, in s: MessageStore) throws -> Attachment {
        let t: UTType = name.hasSuffix("jpg") ? .jpeg : name.hasSuffix("tiff") ? .tiff : .png, d = data(picture(i, t == .tiff ? 720 : 1440, t == .tiff ? 450 : 900), t), id = UUID().uuidString
        var at = 0, a: Attachment?
        while a == nil { let p = d.subdata(in: at..<min(at + 500_000, d.count)), last = at + p.count >= d.count; a = try s.receive(id, name: name, offset: at, data: p, sha256: last ? Checksum.of(d) : nil); at += p.count }
        return a!
    }
    static func fill(_ s: MessageStore, day: Date = Demo.day, plan with: Bool = true) throws {
        func at(_ h: Int, _ m: Int) -> Double { Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: day)!.timeIntervalSince1970 }
        let clock = s.now; defer { s.now = clock }
        func say(_ from: Side, _ m: Int, _ t: String, files: [Attachment] = [], cites: [String] = [], to: String? = nil) throws -> Message {
            s.now = { at(9, m) }
            return try s.add(Message(thread: "strategist", from: from, name: from == .owner ? Demo.person : "Strategist", body: t, sent: at(9, m), replyTo: to, cites: cites, files: files))
        }
        if with { _ = try say(.strategist, 10, plan) }
        let a = try say(.owner, 12, ask); try s.markRead(by: .strategist)
        let note = Data("# Notes\n".utf8), f = try s.receive(UUID().uuidString, name: "planner-notes.md", offset: 0, data: note, sha256: Checksum.of(note))!
        _ = try say(.strategist, 15, install, files: try names.enumerated().map { try file($0.offset, $0.element, in: s) } + [f], cites: ["Planner 2.1"], to: a.id)
        _ = try say(.owner, 18, "All good. Thank you!")
    }
}
