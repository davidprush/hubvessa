// Receipts for recorded decisions: one under each decision in the conversation, and a list beside it.
import SwiftUI
import HubvessaCore

extension DecisionReceipt.Status {
    var tone: Tone { switch self { case .recorded: .accent; case .approved, .answered: .good; case .declined: .bad; case .open: .warn } }
    var icon: String { switch self { case .recorded: "checkmark.seal"; case .approved: "checkmark.seal.fill"; case .declined: "xmark.seal"; case .answered: "bubble.left.and.bubble.right"; case .open: "questionmark.circle" } }
}
struct DecisionCard: View {
    @Environment(\.pal) private var p
    let receipt: DecisionReceipt
    var body: some View {
        let r = receipt, c = p.tone(r.status.tone), round: CGFloat = p.native ? 8 : 4
        HStack(spacing: 9) {
            Image(systemName: r.status.icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(c).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                ViewThatFits(in: .horizontal) { ForEach((0...r.refs.count).reversed(), id: \.self) { n in HStack(spacing: 6) { Text("Decision receipt").font(.ui(11.5, .semibold)).foregroundStyle(p.tx); Text(r.status.title).font(p.label(10.5, .semibold)).foregroundStyle(c).padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(c.opacity(0.13))); ForEach(r.refs.prefix(n), id: \.self) { Text($0).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(p.t2) } } } }
                // In a narrow window the id goes first, then the name; the time stays.
                ViewThatFits(in: .horizontal) { ForEach([" · by \(r.by) · \(r.short)", " · by \(r.by)", ""], id: \.self) { Text("\(r.verb.capitalized) \(Receipt.exact(r.at))\($0)") } }.font(p.label(10.5)).foregroundStyle(p.t2)
            }.lineLimit(1)
        }
        .padding(.leading, 9).padding(.trailing, 12).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: round).fill(p.native ? p.knob : p.card)).overlay(RoundedRectangle(cornerRadius: round).strokeBorder(c.opacity(0.45), lineWidth: p.native ? 0.75 : 1))
        .accessibilityElement(children: .ignore).accessibilityLabel("Decision receipt, \(r.status.title), \(r.verb) \(Receipt.exact(r.at)) by \(r.by)")
    }
}
extension AppModel {
    /// The decisions of the open conversation, newest first.
    var receipts: [DecisionReceipt] { snap.messages.filter { $0.thread == thread && $0.decision }.reversed().map(DecisionReceipt.init) }
    var showsReceipts: Bool { thread == "decisions" || showing == .decisions }
}
struct ReceiptList: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        let all = m.receipts, open = all.filter { $0.status == .open }.count
        Panel("DECISION RECEIPTS · \(all.count)", open > 0 ? "\(open) open" : "", fill: true) {
            if all.isEmpty { Para("Messages marked as decisions are listed here with their time and how they stand.") }
            ScrollView { LazyVStack(spacing: 0) { ForEach(all) { r in
                Button { m.jump(to: r.id) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: r.status.icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.tone(r.status.tone)).frame(width: 16)
                        VStack(alignment: .leading, spacing: 1) { Text(r.title).font(.ui(12.5)).foregroundStyle(p.tx).truncationMode(.tail); Note("\(When.day(r.at).capitalized), \(When.time(r.at)) · \(r.by)", .muted, size: 10.5) }.lineLimit(1)
                        Spacer(minLength: 4); Pill(r.status.tone, r.status.title.lowercased())
                    }.frame(height: 40).overlay(alignment: .bottom) { p.faint.frame(height: p.hair) }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(r.title).accessibilityLabel("\(r.title), \(r.status.title), \(When.day(r.at).capitalized)").accessibilityHint("Shows that message")
            } } }
        }
    }
}
