// Reactions, replies to one message, and going to the message a reply answers.
import SwiftUI
import HubvessaCore

extension AppModel {
    /// What the Coordinator is doing in the open conversation. Nothing is claimed while HubMachine is away.
    var working: Activity? { online ? doing[thread] : nil }

    func react(_ x: Message, _ emoji: String) {
        // The wanted state is sent, not "toggle", so two quick clicks can't undo each other.
        let now = snap.messages.first { $0.id == x.id } ?? x
        var q = Request(.react); q.id = x.id; q.emoji = emoji; q.name = me; q.on = !now.reacted(.owner, emoji)
        Task {
            do {
                if let k = try await hub.call(q).message, let i = snap.messages.firstIndex(where: { $0.id == k.id }) { snap.messages[i] = k }
                await refresh()
            } catch { problem = error.localizedDescription }
        }
    }

    // MARK: Replying

    func reply(to x: Message) {
        guard sending == nil else { return }
        found = nil; draft.replyTo = x.id; draft.quote = Quote(x); acting = nil; replyAsked += 1
    }
    func cancelReply() { guard sending == nil, draft.replyTo != nil else { return }; var d = draft; d.replyTo = nil; d.quote = nil; draft = d }

    // MARK: Going to the original

    /// The line to show for a reply. Helpers before 0.7.0 send none, so the loaded messages are asked too.
    func quote(of x: Message) -> Quote? {
        guard let r = x.replyTo else { return nil }
        return x.quote ?? snap.messages.first { $0.id == r }.map(Quote.init) ?? Quote(id: r, from: x.from.other, name: "Earlier message", text: "")
    }
    /// Brings the original into view and outlines it for a moment. Older messages are loaded when it is not here yet.
    func jump(to id: String) { jumpTask?.cancel(); jumpTask = Task { await go(to: id) } }
    func go(to id: String) async {
        let t = thread
        focus = nil
        if !snap.messages.contains(where: { $0.id == id }), online {
            limit = 1_000_000; await refresh()
            // A look that was already under way finishes first.
            for _ in 0..<50 where !Task.isCancelled && online && loaded != "\(t)|\(limit)" { try? await Task.sleep(for: .milliseconds(100)) }
        }
        guard !Task.isCancelled, thread == t else { return }
        guard snap.messages.contains(where: { $0.id == id }) else { say(online ? "The original message is not in this conversation any more" : "The original message can be shown when \(HubNames.machine) is connected"); return }
        if !shown.contains(where: { $0.id == id }) { showing = .all }
        try? await Task.sleep(for: .milliseconds(60)); guard !Task.isCancelled else { return }
        focus = id
        try? await Task.sleep(for: .milliseconds(2600)); if !Task.isCancelled, focus == id { focus = nil }
    }
}
