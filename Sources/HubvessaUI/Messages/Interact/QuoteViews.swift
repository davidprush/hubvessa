// The message a reply answers: as a heading in the bubble, and as a bar above the composer.
import SwiftUI
import HubvessaCore

struct QuoteHeader: View {
    @Environment(\.pal) private var p
    let quote: Quote, ink: BubbleInk, go: () -> Void
    var body: some View {
        Button(action: go) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5).fill(ink.bar).frame(width: 3)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) { Image(systemName: "arrowshape.turn.up.left.fill").font(.system(size: 8.5)); Text(quote.name).font(.ui(11.5, .semibold)) }.foregroundStyle(ink.text)
                    if !quote.text.isEmpty { Text(quote.text).font(.ui(12)).foregroundStyle(ink.soft) }
                }.lineLimit(1).truncationMode(.tail)
            }
            .fixedSize(horizontal: false, vertical: true).padding(.leading, 6).padding(.trailing, 9).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: p.native ? 7 : 4).fill(ink.head)).contentShape(Rectangle())
        }.buttonStyle(.plain).help("Show the message this answers").accessibilityLabel("Replying to \(quote.name): \(quote.text)").accessibilityHint("Shows that message")
    }
}
struct ReplyBar: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        if m.draft.replyTo != nil {
            let q = m.draft.quote
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5).fill(p.ac).frame(width: 3, height: 16)
                Image(systemName: "arrowshape.turn.up.left.fill").font(.system(size: 9.5)).foregroundStyle(p.ac)
                (Text("Replying to \(q?.name ?? "a message")\(q?.text.isEmpty ?? true ? "" : ": ")").font(.ui(12, .semibold)).foregroundStyle(p.tx) + Text(q?.text ?? "").font(.ui(12)).foregroundStyle(p.t2)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                Button { m.cancelReply() } label: { Image(systemName: "xmark").font(.system(size: 9.5, weight: .bold)).foregroundStyle(p.t2).frame(width: 20, height: 20).contentShape(Rectangle()) }
                    .buttonStyle(.plain).keyboardShortcut(m.dialog == nil && m.lightbox == nil ? .cancelAction : nil).disabled(m.sending != nil).help("Don't reply to this message (Esc)").accessibilityLabel("Cancel reply")
            }
            .padding(.leading, 7).padding(.trailing, 4).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: p.native ? 7 : 5).fill(p.theirs)).overlay(RoundedRectangle(cornerRadius: p.native ? 7 : 5).strokeBorder(p.bd, lineWidth: p.hair))
        }
    }
}
