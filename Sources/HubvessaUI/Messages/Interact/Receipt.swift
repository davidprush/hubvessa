// How far one's own message has come, in a word and a time. The exact times are in its tooltip.
import SwiftUI
import HubvessaCore

struct Receipt: Equatable {
    let label: String, icon: String, time: String?, help: String
    /// `away` is true until HubMachine has confirmed the message.
    init(_ x: Message, away: Bool = false) {
        func short(_ t: Double) -> String {
            Calendar.current.isDate(Date(timeIntervalSince1970: t), inSameDayAs: Date(timeIntervalSince1970: x.sent)) ? When.time(t) : Date(timeIntervalSince1970: t).formatted(Date.FormatStyle(locale: Locale(identifier: "en_US")).month(.abbreviated).day()) + ", " + When.time(t)
        }
        switch away ? .sent : x.delivery {
        case .sent: label = "Sending…"; icon = "clock"; time = nil
        case .stored: label = "Sent"; icon = "checkmark"; time = nil
        case .read: label = "Read"; icon = "eye"; time = x.read.map(short)
        case .replied: label = "Replied"; icon = "arrowshape.turn.up.left"; time = x.replied.map(short)
        }
        help = [("Sent", x.sent), ("Stored on \(HubNames.machine)", x.stored), ("Read by \(HubNames.bot)", x.read), ("Replied", x.replied)].compactMap { n, t in t.map { "\(n): \(Self.exact($0))" } }.joined(separator: "\n")
    }
    var text: String { time.map { "\(label) \($0)" } ?? label }
    static func exact(_ t: Double) -> String { Date(timeIntervalSince1970: t).formatted(Date.FormatStyle(locale: Locale(identifier: "en_US")).month(.abbreviated).day().year().hour().minute().second()).replacingOccurrences(of: "\u{202F}", with: " ") }
}
/// The small line under a bubble: who, when, and for one's own messages the receipt.
struct MetaLine: View {
    @Environment(\.pal) private var p
    let x: Message, away: Bool
    var body: some View {
        let who = Text("\(x.name) · \(When.time(x.sent))"), end = Text(x.decision ? " · decision" : "")
        Group {
            if x.from == .owner { let r = Receipt(x, away: away); (who + Text(" · ") + Text(Image(systemName: r.icon)).font(.system(size: 8.5, weight: .semibold)) + Text(" \(r.text)") + end).help(r.help).accessibilityLabel("\(x.name), \(When.time(x.sent)), \(r.text)\(x.decision ? ", decision" : "")") }
            else { (who + end).help(Receipt.exact(x.sent)) }
        }.font(p.label(10.5)).foregroundStyle(p.mu).lineLimit(1).contentShape(Rectangle())
    }
}
