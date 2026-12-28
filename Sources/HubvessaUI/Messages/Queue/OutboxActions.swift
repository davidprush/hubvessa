// Messages written while HubMachine is away: kept here in order, sent when it is back, each stored once.
import SwiftUI
import HubvessaCore

extension AppModel {
    var outboxFiles: OutboxFiles { OutboxFiles(files.folder.appending(path: "outbox")) }
    /// Reads what an earlier run left. A file that can't be read is put aside, not written over.
    static func keptOutbox(_ files: LocalFiles, now: Date = Date()) -> Outbox {
        let f = files.folder.appending(path: "outbox.json")
        guard let d = try? Data(contentsOf: f) else { return Outbox() }
        if let o = try? JSONDecoder().decode(Outbox.self, from: d) { return o }
        try? FileManager.default.moveItem(at: f, to: files.folder.appending(path: "outbox-unreadable-\(Int(now.timeIntervalSince1970)).json")); return Outbox()
    }
    func keepOutbox() { do { try files.save("outbox.json", outbox) } catch { say(error.localizedDescription) } }
    /// Copies stay as long as a queued message or a draft needs them.
    func clearOutboxFiles() { outboxFiles.clear(keeping: Set(outbox.items.flatMap(\.draft.files).map(\.id)).union(drafts.fileIDs)) }

    /// Moves a written message into the queue. The composer is emptied only once the queue is on disk.
    func park(_ d: Draft, in t: String) {
        do {
            let (kept, sizes) = try outboxFiles.take(d); var o = outbox; o.add(Queued(thread: t, name: me, draft: kept, queued: clock().timeIntervalSince1970, sizes: sizes))
            try files.save("outbox.json", o); outbox = o; drafts.by[t] = nil; saveDrafts(); clearPasted()
        } catch { let why = "\(error.localizedDescription) Your message is kept here."; if t == thread { problem = why } else { say("The message in \(t) was not queued. It is kept there.") } }
    }
    /// Files first, then the message. The same ids every time, so a lost answer never makes a second copy.
    func transmit(_ m: Message, _ d: Draft, each: (Message) -> Void = { _ in }) async throws -> Message {
        let h = hub; var m = m; m.files = []
        for f in d.files { m.files.append(try await Transfer.send(URL(fileURLWithPath: f.path), id: f.id, over: h)); each(m) }
        var q = Request(.send); q.message = m
        guard let kept = try await h.call(q).message else { throw HubError("\(HubNames.machine) did not confirm the message.") }
        return kept
    }
    /// Sends what waits, oldest first. One that HubMachine turns down is set aside with the reason; when HubMachine goes away again, the rest keep waiting.
    func flush() async {
        guard !flushing, sending == nil, online, outbox.next != nil else { return }
        flushing = true; let r = round; var any = false
        while r == round, online, let q = outbox.next {
            flying = q.id
            do {
                let kept = try await transmit(q.message, q.draft); any = true
                if r == round, kept.thread == thread, snap.messages.last.map({ $0.thread == thread }) ?? true, !snap.messages.contains(where: { $0.id == kept.id }) { snap.messages.append(kept) }
                outbox.remove(q.id); keepOutbox(); clearOutboxFiles()
            } catch let e as Unreachable { if r == round { link = .offline(e.localizedDescription) }; break }
            catch { outbox.refuse(q.id, error.localizedDescription); keepOutbox() }
        }
        flying = nil; flushing = false
        if any { await lookForNew() }
    }
    func retry(_ id: String? = nil) {
        for q in outbox.items where id == nil || q.id == id { outbox.refuse(q.id, nil) }
        keepOutbox(); Task { await refresh() }
    }
    /// Takes a message out of the queue. Its words go back to an empty composer; otherwise the person is asked first.
    func cancel(_ id: String) {
        guard flying != id, let q = outbox[id] else { return }
        guard (drafts.by[q.thread] ?? Draft()).isEmpty else {
            dialog = Dialog(title: "Discard this queued message?", text: "It has not been confirmed by \(HubNames.machine), and there is already something else in the composer. Discarding it can't be undone.", ok: "Discard", bad: true) { guard self.flying != id else { return }; self.outbox.remove(id); self.keepOutbox(); self.clearOutboxFiles() }
            return
        }
        drafts.by[q.thread] = q.draft; saveDrafts(); outbox.remove(id); keepOutbox(); clearOutboxFiles(); open(q.thread); replyAsked += 1
    }
    /// Where the messages that wait belong, in words.
    var waitingLine: String {
        let n = outbox.items.count, held = outbox.items.filter { $0.refused != nil }.count
        return "\(n) message\(n == 1 ? "" : "s") queued on this Mac" + (held == 0 ? "" : ", \(held) turned down") + (flushing ? ". Sending in order…" : outbox.next == nil ? "." : online ? ". Sent in order." : ". Sent in order when \(HubNames.machine) is back.")
    }
}
