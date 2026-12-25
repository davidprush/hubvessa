// The card every tab is built from, with the HUD corner marks.
import SwiftUI

struct Corners: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        for (x, sx) in [(r.minX, 1.0), (r.maxX, -1.0)] { for (y, sy) in [(r.minY, 1.0), (r.maxY, -1.0)] {
            p.addRect(CGRect(x: min(x, x + 14 * sx), y: min(y, y + 2 * sy), width: 14, height: 2))
            p.addRect(CGRect(x: min(x, x + 2 * sx), y: min(y, y + 14 * sy), width: 2, height: 14))
        } }
        return p
    }
}
/// `fill` cards take the space that is left; the others are as tall as what they hold.
struct Panel<Content: View>: View {
    @Environment(\.pal) private var p
    let title: String, note: String, fill: Bool, chosen: Bool
    @ViewBuilder var content: Content
    init(_ title: String, _ note: String = "", fill: Bool = false, chosen: Bool = false, @ViewBuilder _ content: () -> Content) { self.title = title; self.note = note; self.fill = fill; self.chosen = chosen; self.content = content() }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Rectangle().fill(p.cy).frame(width: 7, height: 7)
                Text(title).font(p.label(p.native ? 12.5 : 13, .semibold)).kerning(p.kern(0.5)).foregroundStyle(p.native ? p.t2 : p.tx).lineLimit(1).layoutPriority(2)
                Text(note).font(p.label(12)).foregroundStyle(p.native ? p.mu : p.t2).lineLimit(1)
                Spacer(minLength: 0)
            }.padding(.trailing, 12).frame(height: 33)
            p.bd.frame(height: p.hair)
            VStack(alignment: .leading, spacing: 4) { content }.padding(.horizontal, 11).padding(.vertical, 8).frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: .topLeading)
        }
        .background(Backing(surface: .panel)).clipShape(RoundedRectangle(cornerRadius: p.corner))
        .overlay(RoundedRectangle(cornerRadius: p.corner).strokeBorder(chosen ? p.ac.opacity(p.native ? 0.55 : 1) : p.bd, lineWidth: chosen ? 1 : p.hair))
        .overlay { if !p.native { Corners().fill(p.ac).allowsHitTesting(false) } }
        .fixedSize(horizontal: false, vertical: !fill)
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}
