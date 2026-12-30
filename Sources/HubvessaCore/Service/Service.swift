// Answers the app's requests. It runs only while an app is connected, and nothing on HubMachine listens on the network for it.
import Foundation

public struct Service: Sendable {
    public let store: MessageStore, side: Side, hub: HubFolder
    let gauge: @Sendable (HubFolder) -> Telemetry, wake: WakeWatch
    public init(_ store: MessageStore, as side: Side = .owner, hub: HubFolder? = nil, gauge: @escaping @Sendable (HubFolder) -> Telemetry = Telemetry.read, wake: (@Sendable () -> Wake)? = nil) {
        self.store = store; self.side = side; self.hub = hub ?? HubFolder(store.folder.deletingLastPathComponent()); self.gauge = gauge
        let base = store.folder.deletingLastPathComponent(); self.wake = WakeWatch(wake ?? { Wake.read(base) })
    }

    public func answer(_ q: Request) -> Reply {
        var r = Reply()
        do {
            switch q.op {
            case .hello: r.app = Reply.name; r.protocolVersion = Reply.version; r.host = ThisMac.name; r.stage4 = true; r.helper = HelperVersion.current; r.names = HubNames.current; r.rev = try store.rev
            case .sync:
                if let s = Reading.swapNow() { SwapLog(hub.base).note(s.used, at: Date().timeIntervalSince1970) }
                r.rev = try store.rev; r.wake = wake.now().rawValue; r.activity = try store.activity(); r.roster = (try? RosterFile(hub.base).read()).flatMap { $0.bots.isEmpty ? nil : $0 }
                if q.rev != r.rev { r.snapshot = try store.snapshot(for: side, thread: q.thread, limit: q.limit ?? 300); r.rev = r.snapshot!.rev; r.helper = HelperVersion.current; r.names = HubNames.current }
            case .send:
                guard var m = q.message else { throw HubError("There was no message to store.") }
                m.from = side; r.message = try store.add(m)
            case .put: r.attachment = try store.receive(q.id ?? "", name: q.name ?? "", offset: q.offset ?? 0, data: q.data ?? Data(), sha256: q.sha256)
            case .get: r.data = try store.piece(q.id ?? "", offset: q.offset ?? 0, length: q.limit ?? 1 << 19)
            case .read: r.count = try store.markRead(by: side, thread: q.thread, through: q.through)
            case .flag: try store.flag(q.id ?? "", pinned: q.pinned, decision: q.decision)
            case .react: r.message = try store.react(q.id ?? "", q.emoji ?? "", by: side, name: q.name ?? (side == .owner ? ThisMac.person : HubNames.bot), on: q.on)
            case .search: r.found = try store.search(q.text ?? "", kinds: q.kinds ?? []); if q.kinds != nil { r.narrowed = true }
            case .records: let a = try Records.read(hub, store); r.mark = a.mark; if r.mark != q.mark { r.records = a }
            case .history: r.entries = try Entry.find(q.text ?? "", hub, store)
            case .list: r.listing = try hub.list(q.path ?? "")
            case .look: r.look = try hub.look(q.path ?? "")
            case .piece: r.data = try hub.piece(q.path ?? "", offset: q.offset ?? 0, length: q.limit ?? 1 << 19)
            case .find: r.hits = hub.find(q.text ?? "", in: q.path ?? "")
            case .telemetry: r.telemetry = gauge(hub)
            case .library: if let id = q.id { r.data = try store.copyPiece(id, offset: q.offset ?? 0, length: q.limit ?? 1 << 19) } else { r.attachment = try store.makeCopy() }
            case .hub: guard let a = q.ask, side == .owner else { throw HubError("There was no step to take.") }; r.hub = try HubMoveDesk(hub.base).answer(a)
            case .bots: guard let a = q.bot, side == .owner else { throw HubError("There was no step to take.") }; r.bots = try BotDesk(hub.base).answer(a)
            case .board: guard let a = q.board else { throw HubError("There was no step to take.") }; r.board = try BoardFile(hub.base).answer(a, owner: side == .owner, by: side == .owner ? ThisMac.person : HubNames.bot)
            case .reminders: guard let a = q.reminder else { throw HubError("There was no reminder action.") }; r.reminders = try ReminderStore(hub.root).answer(a)
            case .plans, .proposals, .propose, .approve, .reject:
                let store = ProposalStore(hub: hub)
                if q.op == .plans || q.op == .proposals { store.recover() }
                if q.op == .plans { let t = store.targets(); r.targets = t; r.texts = Dictionary(t.compactMap { f in (try? store.read(f.path)).map { (f.path, $0.text) } }, uniquingKeysWith: { a, _ in a }) }
                if q.op == .propose {
                    guard let e = q.edit else { throw HubError("There was no proposal.") }
                    r.proposal = try store.propose(path: e.path, kind: e.kind, before: e.before, after: e.after, why: e.why, from: e.from)
                }
                if q.op == .approve { r.proposal = try store.approve(q.id ?? "") }
                if q.op == .reject { r.proposal = try store.reject(q.id ?? "") }
                r.proposals = store.shown()
            }
        } catch { r = Reply(); r.error = error.localizedDescription }
        return r
    }
    /// One request per line until the app disconnects.
    public func serve(in input: Int32 = 0, out: Int32 = 1) throws {
        ProposalStore(hub: hub).recover()
        let lines = Lines(input)
        while let l = try lines.next(most: 8 << 20) {
            guard !l.isEmpty else { continue }
            var r = Reply()
            if let q = try? JSONDecoder().decode(Request.self, from: l) { r = answer(q) } else { r.error = "\(HubNames.machine) did not understand the request. Update hubvessactl there." }
            try Wire.write(Wire.line(r), to: out)
        }
    }
}
