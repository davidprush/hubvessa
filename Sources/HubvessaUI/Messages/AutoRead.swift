// 1.0.1: a conversation is marked read when the person is looking at it, without the Mark read button.
import Foundation
import HubvessaCore

extension AppModel {
    /// True while the person can see the Messages tab: Hubvessa is in front, its window is on screen, and Messages is chosen.
    /// The app follows this from its own window. Tests and pictures leave it off unless they turn it on.
    var looking: Bool { watching && tab == .messages }

    /// Called by the app when Hubvessa comes to the front or goes behind, and when its window is shown, hidden or covered.
    public func watchMessages(_ on: Bool) {
        guard watching != on else { return }
        watching = on
        if on { markedFailed = []; autoMarkRead() }
    }

    /// Marks the open conversation read when it is being looked at and holds unread messages from the other side.
    /// The badges clear at once; HubMachine is told through the same mark-read request as the button, once per conversation and message.
    func autoMarkRead() {
        guard !access.monitoring, looking, online, loaded == "\(thread)|\(limit)", let c = current, c.unread > 0,
              let last = snap.messages.last, last.thread == thread else { return }
        let t = thread, key = "\(t)|\(last.seq)"
        guard !marking.contains(key), !markedFailed.contains(key) else { return }
        marking.insert(key)
        let at = clock().timeIntervalSince1970
        if let i = snap.threads.firstIndex(where: { $0.id == t }) { snap.threads[i].unread = 0 }
        for i in snap.messages.indices where snap.messages[i].thread == t && snap.messages[i].from != .owner && snap.messages[i].read == nil && snap.messages[i].seq <= last.seq { snap.messages[i].read = at }
        var q = Request(.read); q.thread = t; q.through = last.seq
        Task {
            do {
                _ = try await hub.call(q)
                marking.remove(key)
                await refresh()
            } catch {
                marking.remove(key)
                // Not tried again by itself, so a refusal cannot turn into a loop. The Mark read button still works.
                markedFailed.insert(key)
                await refresh()
            }
        }
    }
}
