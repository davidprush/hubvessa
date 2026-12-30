// A table whose rows can be chosen, and the frames the read-only tabs share.
import SwiftUI
import HubvessaCore

struct Col { let title: String, part: CGFloat; init(_ t: String, _ p: CGFloat = 1) { title = t; part = p } }
enum Cell { case name(String), text(String), tone(String, Tone), pill(String, Tone) }
struct Rows<Row: Identifiable>: View {
    @Environment(\.pal) private var p
    let cols: [Col], rows: [Row], chosen: Row.ID?, gap: CGFloat, cells: (Row) -> [Cell], tap: (Row) -> Void
    private var linkModel: AppModel?
    private var linkFor: ((Row) -> String)?
    func links(_ m: AppModel, _ f: @escaping (Row) -> String) -> Self { var c = self; c.linkModel = m; c.linkFor = f; return c }
    /// gap is the space between columns; a table whose columns are tight can use less than the usual 10.
    init(_ cols: [Col], _ rows: [Row], chosen: Row.ID? = nil, gap: CGFloat = 10, tap: @escaping (Row) -> Void = { _ in }, cells: @escaping (Row) -> [Cell]) { self.cols = cols; self.rows = rows; self.chosen = chosen; self.gap = gap; self.tap = tap; self.cells = cells }
    var body: some View {
        GeometryReader { g in
            let all = cols.reduce(0) { $0 + $1.part }, room = max(1, g.size.width - 12 - CGFloat(cols.count - 1) * gap), wide = cols.map { room * $0.part / all }
            VStack(spacing: 0) {
                HStack(spacing: gap) { ForEach(cols.indices, id: \.self) { i in Text(cols[i].title.uppercased()).font(p.label(11, .semibold)).kerning(p.kern(0.4)).foregroundStyle(p.mu).lineLimit(1).frame(width: wide[i], alignment: .leading) } }.padding(.horizontal, 6).frame(height: 24)
                p.bs.opacity(p.native ? 0.5 : 1).frame(height: p.hair)
                ScrollView { LazyVStack(spacing: 0) { ForEach(rows) { r in
                    let on = r.id == chosen, c = cells(r)
                    Button { tap(r) } label: {
                        HStack(spacing: gap) { ForEach(cols.indices, id: \.self) { i in face(c[i]).frame(width: wide[i], alignment: .leading) } }.environment(\.pal, on ? p.selected : p)
                            .padding(.horizontal, 6).frame(height: 27).background(RoundedRectangle(cornerRadius: p.native ? 5 : 0).fill(on ? p.sel : .clear)).overlay(alignment: .bottom) { p.faint.frame(height: p.hair) }.contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).modifier(CopyLinkMenu(link: linkFor?(r), m: linkModel))
                } } }
            }
        }
    }
    @ViewBuilder func face(_ c: Cell) -> some View {
        switch c {
        case .name(let t): Name(t).truncationMode(.middle).help(t)
        case .text(let t): Note(t).help(t)
        case .tone(let t, let k): Note(t, k)
        case .pill(let t, let k): Pill(k, t)
        }
    }
}
/// The side list of a read-only tab: a list that scrolls, and a line about where it comes from.
struct SideList<C: View>: View {
    let foot: String
    @ViewBuilder var content: C
    init(_ foot: String = "", @ViewBuilder _ c: () -> C) { self.foot = foot; content = c() }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView { VStack(alignment: .leading, spacing: 6) { content }.padding(.horizontal, 6).frame(maxWidth: .infinity, alignment: .leading) }.padding(.horizontal, -6).frame(maxHeight: .infinity)
            if !foot.isEmpty { Para(foot) }
        }
    }
}
/// Two columns, the second a third of the width.
struct Halves<A: View, B: View>: View {
    let name: String, part: CGFloat
    @ViewBuilder var left: A
    @ViewBuilder var right: B
    init(_ n: String, _ part: CGFloat = 0.32, @ViewBuilder left: () -> A, @ViewBuilder right: () -> B) { name = n; self.part = part; self.left = left(); self.right = right() }
    var body: some View {
        GeometryReader { g in
            let side = max(300, (g.size.width - 12) * part)
            HStack(spacing: 12) {
                Fits("\(name), left") { VStack(spacing: 12) { left } }.frame(width: g.size.width - side - 12)
                Fits("\(name), right") { VStack(spacing: 12) { right } }.frame(width: side)
            }
        }
    }
}
/// Text or bullets that scroll when they do not fit.
struct Bullets: View {
    @Environment(\.pal) private var p
    let items: [String], tone: Tone, empty: String
    init(_ i: [String], _ tone: Tone = .muted, empty: String) { items = i; self.tone = tone; self.empty = empty }
    var body: some View {
        if items.isEmpty { Para(empty) } else { ScrollView { VStack(alignment: .leading, spacing: 5) { ForEach(items.indices, id: \.self) { i in HStack(alignment: .firstTextBaseline, spacing: 7) { Circle().fill(p.tone(tone)).frame(width: 5, height: 5).offset(y: -2); Para(items[i]) } } } } }
    }
}
struct Meter: View {
    @Environment(\.pal) private var p
    let name: String, value: Double, text: String, tone: Tone
    var body: some View {
        HStack(spacing: 8) {
            Note(name, size: 11).frame(width: 38, alignment: .leading)
            GeometryReader { g in Capsule().fill(p.tx.opacity(0.12)).overlay(alignment: .leading) { Capsule().fill(p.tone(tone)).frame(width: max(5, g.size.width * min(1, max(0, value)))) } }.frame(height: 5)
            Note(text, .text, size: 11.5).fixedSize()
        }.frame(height: 18).accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue(text)
    }
}
/// What a read-only tab says before its records are here.
struct Waiting: View {
    @ObservedObject var m: AppModel
    let title: String, text: String
    var body: some View {
        if let t = m.hubProblem { Vacant("\(HubNames.machine) could not show this", t) }
        else { switch m.link { case .offline(let t): Vacant("\(HubNames.machine) is not connected", t); case .looking: Vacant("Connecting to \(HubNames.machine)", "This appears in a moment."); case .online: Vacant(m.records == nil ? "Reading from \(HubNames.machine)" : title, m.records == nil ? "This appears in a moment." : text) } }
    }
}
