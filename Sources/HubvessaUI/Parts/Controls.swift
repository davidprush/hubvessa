// Buttons, pills, fields and the other small parts.
import SwiftUI

struct BtnFace: View {
    enum Kind { case plain, primary, bad }
    @Environment(\.pal) private var p
    @Environment(\.isEnabled) private var on
    let title: String, kind: Kind
    var body: some View {
        let k = on ? kind : .plain, edge = switch k { case .plain: p.native ? p.bd : p.bs; case .primary: p.pri; case .bad: p.rd }, ink = switch k { case .plain: p.tx; case .primary: p.pt; case .bad: p.rd }
        Text(title).font(.ui(12.5, .semibold)).foregroundStyle(ink).lineLimit(1).fixedSize().padding(.horizontal, 12).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: p.control).fill(k == .primary ? p.pri : p.knob)).overlay(RoundedRectangle(cornerRadius: p.control).strokeBorder(edge, lineWidth: p.native ? 0.5 : 1.3))
            .contentShape(Rectangle()).opacity(on ? 1 : 0.55)
    }
}
struct Btn: View {
    let title: String, kind: BtnFace.Kind, action: () -> Void
    init(_ title: String, _ kind: BtnFace.Kind = .plain, action: @escaping () -> Void) { self.title = title; self.kind = kind; self.action = action }
    var body: some View { Button(action: action) { BtnFace(title: title, kind: kind) }.buttonStyle(.plain).accessibilityLabel(title) }
}
struct Pick<C: View>: View { // a button that opens a menu
    let title: String, label: String
    @ViewBuilder var items: C
    init(_ title: String, label: String, @ViewBuilder _ items: () -> C) { self.title = title; self.label = label; self.items = items() }
    var body: some View { Menu { items } label: { BtnFace(title: title, kind: .plain) }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel(label) }
}
struct Pill: View {
    @Environment(\.pal) private var p
    let tone: Tone, text: String
    init(_ tone: Tone, _ text: String) { self.tone = tone; self.text = text }
    var body: some View {
        let c = p.tone(tone)
        Text(text).font(p.label(11, .semibold)).foregroundStyle(c).lineLimit(1).fixedSize().padding(.horizontal, 8).padding(.vertical, 2.5)
            .background(Capsule().fill(c.opacity(0.11))).overlay(Capsule().strokeBorder(c.opacity(0.55), lineWidth: p.native ? 0.75 : 1.3))
    }
}
struct Dot: View { @Environment(\.pal) private var p; let tone: Tone; init(_ t: Tone) { tone = t }; var body: some View { Circle().fill(p.lit ? p.ac : p.tone(tone)).frame(width: 8, height: 8).overlay { if p.lit { Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.5) } } } }
struct Note: View { // small monospaced text
    @Environment(\.pal) private var p
    let text: String, tone: Tone, size: CGFloat, wraps: Bool
    /// wraps lets a long note, such as a planning error, run onto more lines instead of ending in an ellipsis.
    init(_ t: String, _ tone: Tone = .plain, size: CGFloat = 12, wraps: Bool = false) { text = t; self.tone = tone; self.size = size; self.wraps = wraps }
    var body: some View {
        if wraps { Text(text).font(p.label(size)).foregroundStyle(p.tone(tone)).lineLimit(nil).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
        else { Text(text).font(p.label(size)).foregroundStyle(p.tone(tone)).lineLimit(1) }
    }
}
struct Para: View { // explanatory text that may wrap
    @Environment(\.pal) private var p
    let text: String, tone: Tone
    init(_ t: String, _ tone: Tone = .plain) { text = t; self.tone = tone }
    var body: some View { Text(text).font(.ui(12)).lineSpacing(2.5).foregroundStyle(p.tone(tone)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
}
struct Head: View { let text: String; init(_ t: String) { text = t }; var body: some View { Text(text).font(p.label(11, .semibold)).kerning(p.kern(0.5)).foregroundStyle(p.mu).padding(.top, 4) }; @Environment(\.pal) private var p }
/// A name and its value on one line.
struct Pair: View {
    @Environment(\.pal) private var p
    let name: String, value: String, tone: Tone
    init(_ n: String, _ v: String, _ tone: Tone = .text) { name = n; value = v; self.tone = tone }
    var body: some View {
        HStack(spacing: 10) { Text(name).font(.ui(12.5)).foregroundStyle(p.t2).lineLimit(1).fixedSize(); Spacer(minLength: 0); Text(value).font(p.label(12)).foregroundStyle(p.tone(tone)).lineLimit(1).truncationMode(.middle) }
            .frame(height: 23).overlay(alignment: .bottom) { p.faint.frame(height: p.hair) }.accessibilityElement(children: .combine)
    }
}
struct Segments: View {
    @Environment(\.pal) private var p
    let items: [String], chosen: Int, pick: (Int) -> Void
    init(_ items: [String], _ chosen: Int, pick: @escaping (Int) -> Void) { self.items = items; self.chosen = chosen; self.pick = pick }
    var body: some View {
        HStack(spacing: p.native ? 0 : -1) {
            ForEach(items.indices, id: \.self) { i in
                Button { pick(i) } label: {
                    if p.native {
                        Text(items[i]).font(.ui(12, i == chosen ? .semibold : .medium)).foregroundStyle(i == chosen ? p.tx : p.t2).lineLimit(1).fixedSize().padding(.horizontal, 11).padding(.vertical, 3.5)
                            .background { if i == chosen { RoundedRectangle(cornerRadius: 6).fill(p.thumb).shadow(color: .black.opacity(0.18), radius: 1, y: 0.5) } }.contentShape(Rectangle())
                    } else {
                        Text(items[i]).font(p.label(12, .semibold)).foregroundStyle(i == chosen ? p.ac : p.t2).lineLimit(1).fixedSize().padding(.horizontal, 9).padding(.vertical, 4.5)
                            .background(i == chosen ? p.sel : .clear).overlay(Rectangle().strokeBorder(i == chosen ? p.ac : p.bs, lineWidth: 1)).contentShape(Rectangle())
                    }
                }.buttonStyle(.plain).zIndex(i == chosen ? 1 : 0).accessibilityAddTraits(i == chosen ? .isSelected : [])
            }
        }.padding(p.native ? 2 : 0).background(RoundedRectangle(cornerRadius: 8).fill(p.track))
    }
}
struct Field: View {
    @Environment(\.pal) private var p
    let hint: String, mono: Bool
    @Binding var text: String
    var submit: () -> Void
    @FocusState private var own: Bool
    private let focus: FocusState<Bool>.Binding?
    init(_ hint: String, _ text: Binding<String>, mono: Bool = true, focus: FocusState<Bool>.Binding? = nil, submit: @escaping () -> Void = {}) { self.hint = hint; _text = text; self.mono = mono; self.focus = focus; self.submit = submit }
    var body: some View {
        TextField("", text: $text, prompt: Text(hint).foregroundStyle(p.mu)).textFieldStyle(.plain).font(mono ? p.label(12) : .ui(12.5)).foregroundStyle(p.tx).focused(focus ?? $own).onSubmit(submit).accessibilityLabel(hint)
            .padding(.horizontal, 10).frame(height: 28).background(RoundedRectangle(cornerRadius: p.native ? 7 : 5).fill(p.field)).overlay(RoundedRectangle(cornerRadius: p.native ? 7 : 5).strokeBorder(p.native ? p.bd : p.bs, lineWidth: p.hair))
    }
}
/// Shown inside a card that has nothing to list yet.
struct Vacant: View {
    @Environment(\.pal) private var p
    let title: String, text: String
    init(_ title: String, _ text: String) { self.title = title; self.text = text }
    var body: some View {
        VStack(spacing: 8) { Text(title).font(.ui(15, .semibold)).foregroundStyle(p.tx); Text(text).font(.ui(13)).foregroundStyle(p.t2).multilineTextAlignment(.center).frame(maxWidth: 440) }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
struct Name: View { @Environment(\.pal) private var p; let text: String; init(_ t: String) { text = t }; var body: some View { Text(text).font(.ui(13)).foregroundStyle(p.tone(.text)).lineLimit(1) } }
/// One line in the side list.
struct SideRow<C: View>: View {
    @Environment(\.pal) private var p
    let lit: Bool, action: () -> Void
    @ViewBuilder var content: C
    init(lit: Bool, action: @escaping () -> Void, @ViewBuilder _ content: () -> C) { self.lit = lit; self.action = action; self.content = content() }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) { content }.environment(\.pal, lit ? p.selected : p).padding(.leading, lit && !p.native ? 9 : p.native ? 8 : 6).padding(.trailing, 6).frame(height: 26).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: p.native ? 6 : 0).fill(lit ? p.sel : .clear)).overlay(alignment: .leading) { if lit, !p.native { p.ac.frame(width: 3) } }.contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.horizontal, -6).accessibilityAddTraits(lit ? .isSelected : [])
    }
}
/// Holds one column. The window tests require that no column needs more room than it has.
struct Fits: Layout {
    let name: String
    init(_ n: String) { name = n }
    #if DEBUG
    nonisolated(unsafe) static var spills: [String] = []
    #endif
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions(by: CGSize(width: 300, height: 300)) }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for s in subviews {
            #if DEBUG
            let n = s.sizeThatFits(ProposedViewSize(b.size))
            if b.width > 1, b.height > 1, n.width > b.width + 1 || n.height > b.height + 1 { Fits.spills.append("\(name) needs \(n), has \(b.size)") }
            #endif
            s.place(at: b.origin, proposal: ProposedViewSize(b.size))
        }
    }
}
struct Wrap: Layout { // small items on as many lines as they need
    var gap: CGFloat = 6
    private func lines(_ w: CGFloat, _ s: Subviews) -> ([CGPoint], CGSize) {
        var p: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, h: CGFloat = 0, most: CGFloat = 0
        for v in s { let z = v.sizeThatFits(.unspecified); if x > 0, x + z.width > w { x = 0; y += h + gap; h = 0 }; p.append(CGPoint(x: x, y: y)); x += z.width + gap; h = max(h, z.height); most = max(most, x - gap) }
        return (p, CGSize(width: most, height: y + h))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { lines(proposal.width ?? 300, subviews).1 }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { for (i, p) in lines(b.width, subviews).0.enumerated() { subviews[i].place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) } }
}
