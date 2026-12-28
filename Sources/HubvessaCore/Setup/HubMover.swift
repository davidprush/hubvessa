// The app's side of a move. It carries the files from one hub to the other, and a journal on this Mac lets it finish or undo what was cut off.
import Foundation

public struct MoveJournal: Codable, Equatable, Sendable {
    public enum Phase: String, Codable, Sendable { case copying, switching, undoing, done }
    public var id: String, phase = Phase.copying, days: Int, from: String, to: String, generation: Int, rev = 0, seal = "", started: Double, files = 0, bytes = 0, missing: [String] = [], keepUntil: Double?
    init(id: String, days: Int, from: String, to: String, generation: Int, started: Double) { self.id = id; self.days = days; self.from = from; self.to = to; self.generation = generation; self.started = started }
}
public struct MoveProgress: Equatable, Sendable {
    public enum Step: Int, Sendable, CaseIterable { case copy, compare, change, keep }
    public var step: Step, done: Int, total: Int, doing: String
}
public enum MoveEnd: Equatable, Sendable { case nothing, oldHub, newHub }

public actor HubMover {
    private let from: @Sendable () -> any Hub, to: @Sendable () -> any Hub, journal: URL, names: (String, String), now: @Sendable () -> Double
    /// Each end is a way to connect, because the helper on a Mac has to open its store again after a switch.
    public init(from: @escaping @Sendable () -> any Hub, to: @escaping @Sendable () -> any Hub, names: (from: String, to: String), journal: URL, now: @escaping @Sendable () -> Double = { Date().timeIntervalSince1970 }) { self.from = from; self.to = to; self.names = (names.from, names.to); self.journal = journal; self.now = now }

    public static func journal(_ u: URL) -> MoveJournal? { (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode(MoveJournal.self, from: $0) } }
    private func keep(_ j: MoveJournal) throws { do { try FileManager.default.createDirectory(at: journal.deletingLastPathComponent(), withIntermediateDirectories: true); try JSONEncoder().encode(j).write(to: journal, options: .atomic) } catch { throw HubError("This Mac could not keep the record of the move, so it was not started. \(error.localizedDescription)") } }
    private func ask(_ h: any Hub, _ a: HubAsk) async throws -> HubAnswer { var q = Request(.hub); q.ask = a; guard let r = try await h.call(q).hub else { throw HubError("That Mac needs the 2.0.0 helper first.") }; return r }
    private func state(_ h: any Hub) async throws -> HubState { guard let s = try await ask(h, HubAsk(.state)).state else { throw HubError("That Mac did not say what it holds.") }; return s }
    private func end(_ h: any Hub) { (h as? HubLink)?.close() }

    // MARK: Moving

    @discardableResult public func move(keepFor days: Int = 14, folders: [String] = [], progress: @escaping @Sendable (MoveProgress) -> Void = { _ in }) async throws -> MoveJournal {
        if let j = Self.journal(journal), j.phase != .done { throw HubError("An earlier move is not finished. Finish or undo it first.") }
        let a = from(), b = to(), id = UUID().uuidString; defer { end(a); end(b) }
        progress(.init(step: .copy, done: 0, total: 1, doing: "Looking at both Macs"))
        let s = try await state(a), t = try await state(b); guard s.isLive, let card = s.card else { throw HubError("\(names.0) is not the hub in use.") }
        guard t.card?.id != card.id || t.card?.state != .live else { throw HubError("Both names lead to the same hub.") }
        var j = MoveJournal(id: id, days: days, from: names.0, to: names.1, generation: card.generation, started: now()); try keep(j)
        do {
            var q = HubAsk(.begin, id); q.names = folders; guard let plan = try await ask(a, q).plan else { throw HubError("\(names.0) did not send its list of files.") }
            j.rev = plan.counts.rev; j.seal = plan.seal; j.files = plan.files.count; j.bytes = plan.bytes; try keep(j)
            q = HubAsk(.prepare, id); q.plan = plan; let have = Set(try await ask(b, q).have ?? []); var renewed = now(), done = have.count
            for f in plan.files where !have.contains(f.path) {
                try Task.checkCancellation(); progress(.init(step: .copy, done: done, total: plan.files.count, doing: f.path)); var at = 0
                repeat {
                    if now() - renewed > 60 { _ = try await ask(a, HubAsk(.renew, id)); renewed = now() }
                    var g = HubAsk(.piece, id); g.path = f.path; g.offset = at; let d = f.size == 0 ? Data() : try await ask(a, g).data ?? Data(); guard f.size == 0 || !d.isEmpty else { throw HubError("\(f.path) became shorter during the copy.") }
                    var p = HubAsk(.put, id); p.path = f.path; p.offset = at; p.data = d; _ = try await ask(b, p); at += d.count
                } while at < f.size
                done += 1
            }
            progress(.init(step: .compare, done: 0, total: 1, doing: "Every file is read again on \(names.1)"))
            let c = try await ask(b, HubAsk(.compare, id)); guard c.counts == plan.counts, c.sum == plan.seal else { throw HubError("The copy does not match. Nothing was switched.") }
            try Task.checkCancellation(); j.phase = .switching; try keep(j); progress(.init(step: .change, done: 0, total: 1, doing: "Switching"))
            _ = try await ask(a, HubAsk(.hold, id))
        } catch {
            // Nothing was switched yet. The old hub goes on; if it can't be told now, its pause runs out by itself or recover() ends it.
            if (try? await ask(a, HubAsk(.resume, id))) != nil { try? FileManager.default.removeItem(at: journal) }
            _ = try? await ask(b, HubAsk(.discard, id)); throw error
        }
        do { return try await finish(j, a, b, progress) }
        // The new Mac answered that it can't go on, so what was begun there is finished or undone at once.
        catch let e as HubError { if (try? await recover()) == .newHub, let k = Self.journal(journal) { return k }; throw e }
    }
    /// From the switch on. Each step can be asked for again, so this also finishes a move that was cut.
    private func finish(_ was: MoveJournal, _ a: any Hub, _ b: any Hub, _ progress: @Sendable (MoveProgress) -> Void) async throws -> MoveJournal {
        var j = was, act = HubAsk(.activate, j.id); act.to = names.1; j.missing = try await ask(b, act).missing ?? []
        var r = HubAsk(.retire, j.id); r.to = names.1; r.days = j.days; progress(.init(step: .keep, done: 0, total: 1, doing: "The old hub becomes read-only")); j.keepUntil = try await ask(a, r).state?.card?.keepUntil
        end(b); let n = to(); defer { end(n) }; let s = try await state(n); guard s.isLive, s.card?.generation == j.generation + 1 else { throw HubError("\(names.1) is not in use yet.") }
        guard try await ask(n, HubAsk(.prove)).sum != nil else { throw HubError("The test on \(names.1) gave no answer.") }
        j.phase = .done; try keep(j); progress(.init(step: .keep, done: 1, total: 1, doing: "Done")); return j
    }

    // MARK: After a cut, and back again

    /// Brings a move that was cut to one hub in use. Without an answer from the new Mac nothing is decided, and the old hub stays readable.
    public func recover() async throws -> MoveEnd {
        guard var j = Self.journal(journal) else { return .nothing }; if j.phase == .done { return .newHub }
        let a = from(), b = to(); defer { end(a); end(b) }
        func old() async throws -> MoveEnd { var q = HubAsk(.resume, j.id); q.above = j.phase == .undoing ? j.generation + 1 : 0; let s = try await state(a); if s.card?.state != .live || s.card?.pause != nil { _ = try await ask(a, q) }; _ = try? await ask(b, HubAsk(.discard, j.id)); try FileManager.default.removeItem(at: journal); return .oldHub }
        switch j.phase {
        case .copying: return try await old()
        case .undoing: var r = HubAsk(.retire, j.id); r.to = names.0; r.days = j.days; _ = try await ask(b, r); return try await old()
        default:
            let s = try await state(b); if s.isLive, s.card?.generation == j.generation + 1 { j = try await finish(j, a, b) { _ in }; return .newHub }
            do { _ = try await ask(a, HubAsk(.hold, j.id)) } catch let e as Unreachable { throw e } catch { return try await old() }
            // A switch that had begun on the new Mac is finished there; one that had not is undone.
            var act = HubAsk(.activate, j.id); act.to = names.1; if (try? await ask(b, act)) != nil { _ = try await finish(j, a, b) { _ in }; return .newHub }
            return try await old()
        }
    }
    /// Goes back to the old hub at once while the new one has taken nothing new. Otherwise a move in the other direction is needed, so nothing is lost.
    public func rollBack() async throws -> Bool {
        guard var j = Self.journal(journal), j.phase == .done else { throw HubError("There is no finished move to undo.") }
        let a = from(), b = to(); defer { end(a); end(b) }
        let s = try await state(b), o = try await state(a); guard s.isLive, s.card?.generation == j.generation + 1, o.card?.state == .retired else { return false }
        guard s.counts.rev == j.rev, s.counts.messages == o.counts.messages else { return false }
        j.phase = .undoing; try keep(j); return try await recover() == .oldHub
    }
}
