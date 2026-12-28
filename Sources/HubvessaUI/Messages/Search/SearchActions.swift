// Searching messages, alone or narrowed to kinds, and going to pinned ones.
import SwiftUI
import HubvessaCore

extension AppModel {
    /// Looks once the typing stops. Kinds work without any words.
    func search() {
        searchTask?.cancel()
        let q = query.trimmingCharacters(in: .whitespaces), k = SearchKind.allCases.filter(kinds.contains)
        guard !q.isEmpty || !k.isEmpty else { found = nil; searchNote = nil; return }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(250)); guard !Task.isCancelled else { return }
            await find(q, k)
        }
    }
    func find(_ q: String, _ k: [SearchKind]) async {
        var r = Request(.search); r.text = q; r.kinds = k.isEmpty ? nil : k
        do {
            let a = try await hub.call(r); guard !Task.isCancelled else { return }
            if k.isEmpty || a.narrowed == true { found = a.found ?? []; searchNote = nil; return }
            // Helpers before 1.0.0 search words only, so their answer, or what is loaded here, is narrowed on this Mac.
            var seen = Set<String>(); let here = q.isEmpty ? (snap.messages + snap.pinned).sorted { $0.seq > $1.seq } : a.found ?? []
            found = here.filter { m in seen.insert(m.id).inserted && k.allSatisfy { $0.matches(m) } }
            searchNote = q.isEmpty ? "Only the messages loaded here were looked through. Update hubvessactl on \(HubNames.machine) to search all of them." : nil
        } catch { if !Task.isCancelled { found = nil; problem = "Search needs \(HubNames.machine). \(error.localizedDescription)" } }
    }
    func toggle(_ k: SearchKind) { if kinds.remove(k) == nil { kinds.insert(k) }; search() }
    func clearSearch() { searchTask?.cancel(); query = ""; kinds = []; found = nil; searchNote = nil }
    /// ⌘F. The field takes the keyboard as soon as it is on screen.
    func askToSearch() { switcher = nil; tab = .messages; if online { searchWanted = true } else { say("Search needs \(HubNames.machine) to be connected") } }

    /// Scrolls to a message anywhere in the store and outlines it for a moment, opening its conversation and loading older messages when needed.
    func reveal(_ m: Message) { reveal(m.id, in: m.thread) }
    func reveal(_ id: String, in t: String) {
        clearSearch(); showing = .all; acting = nil; tab = .messages; jumpTask?.cancel(); focus = nil
        let other = thread != t
        if other { thread = t; limit = 300; problem = nil }
        jumpTask = Task { if other { await refresh(); await arrived() }; await go(to: id) }
    }
    /// Waits for the open conversation, also when a look for another one was already under way.
    func arrived() async { for _ in 0..<50 where !Task.isCancelled && online && loaded != "\(thread)|\(limit)" { try? await Task.sleep(for: .milliseconds(100)) } }
    /// ⇧⌘P goes through the pinned messages, newest first, and starts over after the last.
    func nextPinned() {
        guard !snap.pinned.isEmpty else { say("Nothing is pinned yet"); return }
        let i = snap.pinned.firstIndex { $0.id == lastPin }.map { ($0 + 1) % snap.pinned.count } ?? 0
        lastPin = snap.pinned[i].id; reveal(snap.pinned[i])
    }

    // MARK: ↑

    /// What ↑ answers: the Coordinator's newest message, or the newest one there is.
    var latest: Message? { let m = snap.messages.filter { $0.thread == thread }; return m.last { $0.from == .bot } ?? m.last }
    /// ↑ in an empty composer starts a reply to the newest message; from the conversation it goes to the composer. In text it moves the cursor as always.
    func composeUp(typing: Bool, inText: Bool) -> Bool {
        guard tab == .messages, dialog == nil, lightbox == nil, switcher == nil, sending == nil, typing || !inText else { return false }
        guard typed.isEmpty else { if typing { return false }; replyAsked += 1; return true }
        if draft.replyTo == nil, let x = latest { reply(to: x) } else if typing { return false }
        replyAsked += 1; return true
    }
}
