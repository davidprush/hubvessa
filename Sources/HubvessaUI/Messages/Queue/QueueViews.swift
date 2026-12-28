// What the window shows about queued messages: a line under each one, and one above the composer.
import SwiftUI
import HubvessaCore

/// A small text button for a line under a message.
struct LineButton: View {
    @Environment(\.pal) private var p
    @Environment(\.isEnabled) private var on
    let title: String, action: () -> Void
    init(_ t: String, action: @escaping () -> Void) { title = t; self.action = action }
    var body: some View {
        Button(action: action) { Text(title).font(.ui(11, .semibold)).foregroundStyle(p.tx).padding(.horizontal, 8).frame(height: 18).background(Capsule().fill(p.knob)).overlay(Capsule().strokeBorder(p.native ? p.bd : p.bs, lineWidth: p.native ? 0.5 : 1)).contentShape(Capsule()).opacity(on ? 1 : 0.5) }.buttonStyle(.plain).fixedSize().accessibilityLabel(title)
    }
}
struct QueueLine: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let q: Queued
    var body: some View {
        let going = m.flying == q.id
        VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: 8) {
                (Text(Image(systemName: q.refused != nil ? "exclamationmark.triangle" : going ? "arrow.up.circle" : "clock")).font(.system(size: 9, weight: .semibold)) + Text(" \(q.refused != nil ? "Not sent" : going ? "Sending…" : "Queued") · \(q.name) · \(When.time(q.queued))"))
                    .font(p.label(10.5, .semibold)).foregroundStyle(q.refused != nil ? p.rd : p.am).lineLimit(1).help("Kept on this Mac until \(HubNames.machine) has stored it")
                LineButton("Retry") { m.retry(q.id) }.disabled(going || m.flushing)
                LineButton("Cancel") { m.cancel(q.id) }.disabled(going)
            }.frame(height: 20)
            if let why = q.refused { Text(why).font(.ui(11.5)).foregroundStyle(p.rd).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
        }
    }
}
struct OutboxBar: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        if !m.outbox.items.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Dot(m.outbox.next == nil ? .bad : .warn)
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.waitingLine).font(.ui(12.5, .semibold)).foregroundStyle(p.tx)
                    if case .offline(let why) = m.link { Text(why).font(.ui(12)).foregroundStyle(p.t2).textSelection(.enabled) }
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if !m.online { Btn("Connection") { m.tab = .settings; m.section = "Connection" } }
                Btn("Retry now") { m.retry() }.disabled(m.flushing)
            }.accessibilityElement(children: .contain)
        }
    }
}
