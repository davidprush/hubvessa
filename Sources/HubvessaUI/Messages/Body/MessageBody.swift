// Draws a message body: headings, lists, tables, quotes, rules, links and code, all as native text.
import SwiftUI
import HubvessaCore

/// Compared by what it says, so typing in the composer or a routine refresh never draws a message again.
struct MessageBody: View, Equatable {
    @Environment(\.pal) private var p
    let id: String, text: String, mine: Bool
    nonisolated static func == (a: MessageBody, b: MessageBody) -> Bool { a.id == b.id && a.mine == b.mine && a.text == b.text }
    var body: some View { Blocks(blocks: MarkdownCache.document(id: id, body: text).blocks, ink: BubbleInk(p, mine: mine)) }
}
struct Blocks: View {
    @Environment(\.pal) private var p
    let blocks: [MarkdownBlock], ink: BubbleInk
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in block(b) } }
    }
    @ViewBuilder private func block(_ b: MarkdownBlock) -> some View {
        switch b {
        case .heading(let n, let t): RichText(t, ink, size: [18, 16, 14.5, 13.5, 13, 13][n - 1], weight: n < 3 ? .bold : .semibold).padding(.top, 1).accessibilityAddTraits(.isHeader)
        case .paragraph(let t): RichText(t, ink)
        case .list(let l): VStack(alignment: .leading, spacing: 4) { ForEach(Array(l.enumerated()), id: \.offset) { _, i in ListLine(item: i, ink: ink) } }
        case .code(let c): CodeCard(block: c)
        case .table(let t): TableCard(table: t, ink: ink)
        case .quote(let q): AnyView(Blocks(blocks: q, ink: ink)).padding(.leading, 11).padding(.vertical, 1).overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 1.5).fill(ink.bar).frame(width: 3) }
        case .rule: Rectangle().fill(ink.line).frame(height: 1).frame(maxWidth: .infinity).padding(.vertical, 3).accessibilityHidden(true)
        }
    }
}
/// One run of text that may wrap, be selected and hold links.
struct RichText: View {
    let runs: [Inline], ink: BubbleInk, size: CGFloat, weight: Font.Weight
    init(_ r: [Inline], _ ink: BubbleInk, size: CGFloat = 13, weight: Font.Weight = .regular) { runs = r; self.ink = ink; self.size = size; self.weight = weight }
    var body: some View {
        Text(Self.styled(runs, ink, size: size, weight: weight)).lineSpacing(2).foregroundStyle(ink.text).tint(ink.link).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
    static func styled(_ runs: [Inline], _ ink: BubbleInk, size: CGFloat, weight: Font.Weight) -> AttributedString {
        var out = AttributedString()
        for r in runs {
            var a = AttributedString(r.text), f = r.code ? Font.system(size: size - 0.5, weight: r.bold ? .semibold : weight, design: .monospaced) : .system(size: size, weight: r.bold && weight == .regular ? .semibold : weight)
            if r.italic { f = f.italic() }
            a.font = f; a.foregroundColor = ink.text
            if r.code { a.backgroundColor = ink.codeBack }
            if r.strike { a.strikethroughStyle = .single }
            if let u = r.link { a.link = u; a.foregroundColor = ink.link; a.underlineStyle = .single }
            out += a
        }
        return out
    }
}
private struct ListLine: View {
    let item: ListItem, ink: BubbleInk
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Group {
                switch item.marker {
                case .bullet: Text(["•", "◦", "▪"][item.depth % 3]).font(.ui(13, .semibold))
                case .number(let n): Text("\(n).").font(.ui(13).monospacedDigit())
                case .task(let done): Image(systemName: done ? "checkmark.square.fill" : "square").font(.ui(12)).accessibilityLabel(done ? "Done" : "Not done")
                }
            }.foregroundStyle(ink.soft).frame(minWidth: 15, alignment: .trailing).fixedSize()
            RichText(item.text, ink)
        }.padding(.leading, CGFloat(item.depth) * 18)
    }
}
struct TableCard: View {
    @Environment(\.pal) private var p
    let table: MarkdownTable, ink: BubbleInk
    var body: some View {
        // At its natural width when that fits; else a small table wraps its cells and a large one scrolls sideways.
        ViewThatFits(in: .horizontal) {
            grid(wraps: false)
            if table.header.count <= 4 { grid(wraps: true) } else { ScrollView(.horizontal) { grid(wraps: false).padding(.bottom, 8) } }
        }
    }
    private func grid(wraps: Bool) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
            row(table.header, header: true, wraps: wraps)
            ForEach(Array(table.rows.enumerated()), id: \.offset) { _, r in
                ink.line.frame(height: p.hair).gridCellUnsizedAxes(.horizontal)
                row(r, header: false, wraps: wraps)
            }
        }
        .fixedSize(horizontal: !wraps, vertical: true)
        .clipShape(RoundedRectangle(cornerRadius: p.native ? 7 : 3)).overlay(RoundedRectangle(cornerRadius: p.native ? 7 : 3).strokeBorder(ink.line, lineWidth: p.native ? 0.75 : 1))
    }
    private func row(_ cells: [[Inline]], header: Bool, wraps: Bool) -> some View {
        GridRow {
            ForEach(Array(cells.enumerated()), id: \.offset) { i, c in
                let side: HorizontalAlignment = switch table.align[i] { case .left: .leading; case .center: .center; case .right: .trailing }
                RichText(c, ink, size: 12.5, weight: header ? .semibold : .regular).multilineTextAlignment(side == .leading ? .leading : side == .center ? .center : .trailing)
                    .padding(.horizontal, 10).padding(.vertical, 5).gridColumnAlignment(side)
                    .frame(maxWidth: wraps ? .infinity : nil, alignment: Alignment(horizontal: side, vertical: .top))
            }
        }.background(header ? ink.head : .clear)
    }
}
