// What can be done with one message: three reactions and Reply. And the reactions it already has.
import SwiftUI
import HubvessaCore

struct ActionBar: View {
    @Environment(\.pal) private var p
    let x: Message, react: (String) -> Void, reply: () -> Void
    var body: some View {
        HStack(spacing: 1) {
            ForEach(Reaction.all, id: \.self) { e in
                let on = x.reacted(.owner, e)
                Button { react(e) } label: { Text(e).font(.system(size: 11.5)).frame(width: 25, height: 18).background(Capsule().fill(on ? p.ac.opacity(0.28) : .clear)).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help(on ? "Take back \(e)" : "React with \(e)").accessibilityLabel(on ? "Take back \(e)" : "React with \(e)")
            }
            p.bd.frame(width: p.hair, height: 11).padding(.horizontal, 2)
            Button(action: reply) {
                HStack(spacing: 4) { Image(systemName: "arrowshape.turn.up.left.fill").font(.system(size: 9)); Text("Reply").font(.ui(11, .semibold)) }.foregroundStyle(p.tx).padding(.horizontal, 6).frame(height: 18).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Reply to this message").accessibilityLabel("Reply")
        }
        .fixedSize().padding(.horizontal, 2).frame(height: 20)
        .background(Capsule().fill(p.knob)).overlay(Capsule().strokeBorder(p.native ? p.bd : p.bs, lineWidth: p.native ? 0.5 : 1))
    }
}
/// One reaction and how many people gave it.
struct ReactionCount: Equatable, Identifiable {
    let emoji: String, count: Int, mine: Bool, names: [String]
    var id: String { emoji }
    var help: String { "\(names.joined(separator: " and ")) reacted with \(emoji)" }
    static func of(_ x: Message) -> [ReactionCount] {
        let r = x.reactions ?? []
        return Reaction.all.compactMap { e in let g = r.filter { $0.emoji == e }; return g.isEmpty ? nil : ReactionCount(emoji: e, count: g.count, mine: x.reacted(.owner, e), names: g.map(\.name)) }
    }
}
struct ReactionPills: View {
    @Environment(\.pal) private var p
    let counts: [ReactionCount], react: (String) -> Void
    var body: some View {
        HStack(spacing: 5) { ForEach(counts) { c in
            Button { react(c.emoji) } label: {
                HStack(spacing: 4) { Text(c.emoji).font(.system(size: 11)); Text("\(c.count)").font(p.label(11, .semibold)).foregroundStyle(c.mine ? p.ac : p.t2) }
                    .fixedSize().padding(.horizontal, 7).frame(height: 20)
                    .background(Capsule().fill(c.mine ? p.ac.opacity(0.16) : p.knob)).overlay(Capsule().strokeBorder(c.mine ? p.ac.opacity(0.75) : p.bd, lineWidth: p.native ? 0.75 : 1)).contentShape(Capsule())
            }.buttonStyle(.plain).help(c.help + (c.mine ? ". Click to take yours back." : ". Click to add yours.")).accessibilityLabel("\(c.emoji), \(c.count)").accessibilityHint(c.help).accessibilityAddTraits(c.mine ? .isSelected : [])
        } }
    }
}
