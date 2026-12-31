// Everything the Messages tab does.
import SwiftUI
import AppKit
import HubvessaCore

extension AppModel {
    var current: Conversation? { snap.threads.first { $0.id == thread } }
    var title: String { current?.title ?? thread.capitalized }
    var draft: Draft { get { drafts.by[thread] ?? Draft() } set { drafts.by[thread] = newValue.isEmpty && !newValue.decision && newValue.replyTo == nil ? nil : newValue; keepDrafts() } }
    var typed: String { get { draft.text } set { guard newValue != draft.text else { return }; draft.text = newValue } }
    var canSend: Bool { sending == nil && !draft.isEmpty }
    /// The messages under the chosen filter, with the one on its way at the end.
    var shown: [Message] {
        var m = snap.messages.filter { $0.thread == thread }
        if let s = sending, s.thread == thread, !m.contains(where: { $0.id == s.id }) { m.append(s) }
        for q in outbox.items where q.thread == thread && !m.contains(where: { $0.id == q.id }) { m.append(q.message) }
        switch showing { case .all: return m; case .files: return m.filter { !$0.files.isEmpty }; case .decisions: return m.filter(\.decision) }
    }
    var threadFiles: [Attachment] { snap.messages.filter { $0.thread == thread }.flatMap(\.files) }
    var today: Int { snap.messages.filter { $0.thread == thread && Calendar.current.isDateInToday(Date(timeIntervalSince1970: $0.sent)) }.count }
    var hasEarlier: Bool { (current?.total ?? 0) > snap.messages.count && snap.messages.first?.thread == thread }

    // MARK: Drafts

    func keepDrafts() { saveTask?.cancel(); saveTask = Task { try? await Task.sleep(for: .milliseconds(400)); if !Task.isCancelled { saveDrafts() } } }
    func saveDrafts() { saveTask?.cancel(); do { try files.save("drafts.json", drafts) } catch { say(error.localizedDescription) } }

    // MARK: Looking

    /// Looks for what is new, and sends what waited as soon as HubMachine answers.
    func refresh() async { await lookForNew(); await flush() }
    func lookForNew() async {
        if busy { again = true; return }
        busy = true; defer { busy = false }
        repeat {
            again = false
            let r = round, t = thread
            var q = Request(.sync); q.thread = t; q.limit = limit
            // Unchanged since last time means nothing is sent back.
            q.rev = snap.rev > 0 && loaded == "\(t)|\(limit)" ? snap.rev : nil
            do {
                let a = try await hub.call(q)
                guard r == round else { again = true; continue }
                if let h = a.helper, helperVersion != h { helperVersion = h }
                follow(a)
                if let s = a.snapshot { if t == thread { snap = s; loaded = "\(t)|\(q.limit!)" } else { again = true }; notice(s) }
                if link != .online { link = .online }
                Task { await self.considerHelperUpdate() }
                autoMarkRead()
                let w = a.wake.flatMap(Wake.init); if wake != w { wake = w }
                let now = a.activity ?? [:]; if doing != now { doing = now }; if roster != a.roster { roster = a.roster }
            } catch { guard r == round else { again = true; continue }; link = .offline(error.localizedDescription) }
        } while again && !Task.isCancelled
    }
    /// The hub that answers says what it is called. Helpers before 2.0.0 say it only by their first conversation.
    func follow(_ a: Reply) {
        guard let s = a.snapshot, let first = s.threads.first else { return }
        if let h = a.helper, helperVersion != h { helperVersion = h }
        var reported = (a.names ?? HubNames.current).retainingFleet(from: HubProfile.edition())
        if machineSetup.configured {
            reported = machineSetup.apply(to: reported)
        }
        var n = reported; n.key = first.id; n.bot = first.title
        guard n != HubNames.current, n.isUsable else { return }
        let was = HubNames.key; HubNames.current = n; if thread == was, was != n.key { thread = n.key }; objectWillChange.send()
    }
    /// Announces each new reply once. What was already there when the app opened is not announced.
    func notice(_ s: Snapshot) {
        let last = Dictionary(uniqueKeysWithValues: s.threads.map { ($0.id, $0.newest?.seq ?? 0) })
        if let seen, prefs.notify { for c in s.threads { if let m = c.newest, m.seq > (seen[c.id] ?? 0), m.read == nil { announce(m, c.title) } } }
        seen = last
    }
    /// Choosing the conversation that is already open looks at it again, so it is marked read if it has something new.
    func open(_ t: String) { markedFailed = []; if t == thread { autoMarkRead() }; clearSearch(); guard t != thread else { return }; thread = t; limit = 300; problem = nil; focus = nil; acting = nil; jumpTask?.cancel(); Task { await refresh() } }
    func showEarlier() { limit += 300; Task { await refresh() } }
    func markRead() {
        guard let last = snap.messages.last?.seq, snap.messages.last?.thread == thread else { return }
        var q = Request(.read); q.thread = thread; q.through = last
        act(q)
    }
    func pin(_ m: Message) { var q = Request(.flag); q.id = m.id; q.pinned = !m.pinned; act(q) }
    func decide(_ m: Message) { var q = Request(.flag); q.id = m.id; q.decision = !m.decision; act(q) }
    private func act(_ q: Request) { Task { do { _ = try await hub.call(q); await refresh() } catch { problem = error.localizedDescription } } }

    // MARK: Sending

    func attach(_ urls: [URL]) { guard sending == nil else { return }; for u in urls where u.isFileURL && !draft.files.contains(where: { $0.path == u.path }) { draft.files.append(Draft.File(path: u.path)) } }
    func chooseFiles() { let o = NSOpenPanel(); o.allowsMultipleSelection = true; o.canChooseDirectories = false; o.prompt = "Attach"; if o.runModal() == .OK { attach(o.urls) } }
    /// The text stays in the composer, and on disk, until HubMachine says the message is stored.
    func send() { Task { await deliver() } }
    func deliver() async {
        guard canSend else { return }
        let t = thread; var d = draft; d.willTry(); drafts.by[t] = d; saveDrafts(); problem = nil; showing = .all
        // Behind others that wait, or without a connection, it joins the queue at once.
        if outbox.next != nil { park(d, in: t); await refresh(); return }
        if case .offline = link { park(d, in: t); await refresh(); return }
        var m = Message(id: d.id, thread: t, from: .owner, name: me, body: d.text.trimmingCharacters(in: .whitespacesAndNewlines), replyTo: d.replyTo, decision: d.decision)
        m.quote = d.quote; sending = m
        do {
            let kept = try await transmit(m, d) { self.sending = $0 }
            if snap.messages.last?.thread == t || snap.messages.isEmpty, t == thread, !snap.messages.contains(where: { $0.id == kept.id }) { snap.messages.append(kept) }
            drafts.by[t] = nil; saveDrafts(); clearPasted(); clearOutboxFiles(); sending = nil
            await refresh()
        } catch let e as Unreachable { sending = nil; link = .offline(e.localizedDescription); park(d, in: t) }
        catch {
            sending = nil
            if t == thread { problem = "\(error.localizedDescription) Your message is kept here." } else { say("The message in \(t) was not sent. It is kept there.") }
        }
    }

    // MARK: Downloads

    func download(_ a: Attachment) {
        let f = Transfer.target(a, in: prefs.folder)
        guard FileManager.default.fileExists(atPath: f.path) else { Task { await fetch(a, replace: false) }; return }
        dialog = Dialog(title: "Replace \(f.lastPathComponent)?", text: "A file with this name is already in \(prefs.folder.lastPathComponent). Replacing it can't be undone.", ok: "Replace", bad: true) { Task { await self.fetch(a, replace: true) } }
    }
    func fetch(_ a: Attachment, replace: Bool) async {
        guard fetching.insert(a.id).inserted else { return }
        defer { fetching.remove(a.id) }
        do { let u = try await Transfer.fetch(a, into: prefs.folder, replace: replace, over: hub); say("Saved \(u.lastPathComponent), SHA-256 checked") } catch { problem = error.localizedDescription }
    }
    func showDownloads() { try? FileManager.default.createDirectory(at: prefs.folder, withIntermediateDirectories: true); NSWorkspace.shared.open(prefs.folder) }
}
