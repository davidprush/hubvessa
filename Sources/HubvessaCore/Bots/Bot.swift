// The bots that work with this hub. The Coordinator reports them; the owner confirms who does what. Kept in bots/registry.json.
import Foundation

public enum BotRole: String, Codable, Sendable, CaseIterable { case coordinator, builder, researcher, reviewer, ops, specialist
    public var title: String { rawValue.capitalized }
}
/// How much a bot does on its own. It goes up only when the owner says so.
public enum BotTrust: String, Codable, Sendable, CaseIterable { case correct, save, letGo
    public var title: String { switch self { case .correct: "Correct"; case .save: "Save"; case .letGo: "Let go" } }
    public var meaning: String { switch self { case .correct: "You check each result and correct it."; case .save: "What worked is saved as a skill."; case .letGo: "It works by itself and brings proof." } }
}
public struct Bot: Codable, Equatable, Identifiable, Sendable {
    public var id: String, name: String, role: BotRole?, suggested: BotRole?, about = "", trust = BotTrust.correct
    /// What it last said it is doing, until when that counts, and when it was last heard.
    public var doing: String?, until: Double?, heard: Double?
    /// The Coordinator's newest report did not name it any more.
    public var missing: Bool?
    public init(_ name: String, role: BotRole? = nil, suggested: BotRole? = nil, about: String = "") { id = Bot.id(name); self.name = name; self.role = role; self.suggested = suggested; self.about = about }
    public static func id(_ n: String) -> String { n.lowercased().unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "-" }.joined() }
    public func isWorking(at t: Double) -> Bool { doing != nil && (until ?? 0) > t }
    /// Never claims more than was heard.
    public func presence(at t: Double) -> String { isWorking(at: t) ? "working" : heard.map { h in let s = max(0, t - h); return s < 90 ? "now" : s < 3600 ? "\(Int(s / 60)) min ago" : s < 86_400 ? "\(Int(s / 3600)) h ago" : s < 172_800 ? "yesterday" : "\(Int(s / 86_400)) days ago" } ?? "not reported" }
}
public struct Roster: Codable, Equatable, Sendable {
    public var schema = 1, bots: [Bot] = [], reported: Double?, reportedBy: String?
    public init() {}
    public var coordinator: Bot? { bots.first { $0.role == .coordinator } }
    public var others: [Bot] { bots.filter { $0.role != .coordinator && $0.missing != true } }
    /// Bots whose suggested role waits for the owner.
    public var waiting: [Bot] { bots.filter { $0.role == nil && $0.missing != true } }
}
/// What the owner changes, one thing at a time.
public struct BotAsk: Codable, Sendable {
    public enum Step: String, Codable, Sendable, CaseIterable { case list, role, trust, confirm, add, forget, link, unlink, access, addKey, dropKey, wake, setup, settle, check, soak, guide }
    public var step: Step, bot = "", role: BotRole?, trust: BotTrust?, replace: Bool?, text: String?, connector: Bool?, shell: Bool?, url: String?, style: WakeConfig.Style?
    public init(_ s: Step, _ bot: String = "") { step = s; self.bot = bot }
}
public struct BotAnswer: Codable, Sendable { public var roster: Roster?, card: HubCard?, key: String?, links: [String]?, shellKeys: [String]?, otherKeys: Int?, address: String?, steps: [SetupStep]?, text: String?, wakes: String?, oldSoak: Bool?; public init() {} }

public struct RosterFile: Sendable {
    let base: URL
    var now: @Sendable () -> Double = { Date().timeIntervalSince1970 }
    public init(_ base: URL) { self.base = base }
    private var file: URL { base.appending(path: "bots/registry.json") }
    public func read() throws -> Roster {
        guard FileManager.default.fileExists(atPath: file.path) else { return Roster() }
        guard let d = try? Data(contentsOf: file), let r = try? JSONDecoder().decode(Roster.self, from: d) else { throw HubError("The bot list can't be read, so it was not changed.") }; return r
    }
    /// One change at a time, also when several bots and the app are at it.
    @discardableResult func change<T>(_ f: (inout Roster) throws -> T) throws -> T {
        try HubCard.mayChange(base); let fm = FileManager.default; try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let d = open(base.appending(path: "bots/.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600); guard d >= 0 else { throw HubError("The bot list can't be changed.") }; defer { close(d) }; guard flock(d, LOCK_EX) == 0 else { throw HubError("The bot list is busy.") }
        var r = try read(); let was = r, out = try f(&r); if r != was { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; try e.encode(r).write(to: file, options: .atomic); try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path) }; return out
    }
    static func name(_ s: String) throws -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty, t.count <= 40, !t.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }), t.contains(where: \.isLetter) else { throw HubError("A bot needs a name of up to 40 letters.") }; return t
    }

    // MARK: What bots say

    /// Takes the Coordinator's list. Roles in it are suggestions; the ones the owner confirmed stay. Two Coordinators are refused whole.
    public func report(_ list: [Bot], by who: String) throws -> Roster {
        let clean = try list.map { b in var c = Bot(try Self.name(b.name), suggested: b.suggested ?? b.role, about: String(b.about.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(200))); c.role = nil; return c }
        guard !clean.isEmpty, clean.count <= 60 else { throw HubError("Report from 1 to 60 bots.") }; guard Set(clean.map(\.id)).count == clean.count else { throw HubError("Two bots in the report have the same name.") }
        guard clean.filter({ $0.suggested == .coordinator }).count <= 1 else { throw HubError("A hub has one Coordinator. The report names more than one, so nothing was changed.") }
        return try change { r in
            if let c = r.coordinator, let s = clean.first(where: { $0.suggested == .coordinator }), s.id != c.id { throw HubError("\(c.name) is the Coordinator. Only the owner can choose another, in the app.") }
            for i in r.bots.indices { r.bots[i].missing = clean.contains { $0.id == r.bots[i].id } || r.bots[i].role == .coordinator ? nil : true }
            for c in clean { if let i = r.bots.firstIndex(where: { $0.id == c.id }) { r.bots[i].name = c.name; r.bots[i].suggested = c.suggested; if !c.about.isEmpty { r.bots[i].about = c.about } } else { r.bots.append(c) } }
            r.reported = now(); r.reportedBy = who; return r
        }
    }
    /// A sign of life. Bots that are not on the list are not added by it.
    public func heard(_ bot: String, doing: String? = nil, for seconds: Double = 0) throws {
        try change { r in guard let i = r.bots.firstIndex(where: { $0.id == Bot.id(bot) }) else { return }; r.bots[i].heard = now(); if let doing { let t = String(doing.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(200)); r.bots[i].doing = t.isEmpty ? nil : t; r.bots[i].until = t.isEmpty ? nil : now() + min(max(seconds, 1), Activity.longest) } }
    }

    // MARK: What the owner decides

    private func at(_ id: String, _ r: Roster) throws -> Int { guard let i = r.bots.firstIndex(where: { $0.id == id }) else { throw HubError("That bot is not on the list.") }; return i }
    public func setRole(_ id: String, _ role: BotRole, replace: Bool = false) throws -> Roster {
        try change { r in
            let i = try at(id, r)
            if role == .coordinator, let c = r.coordinator, c.id != id { guard replace else { throw HubError("\(c.name) is the Coordinator. A hub has one. Say that \(r.bots[i].name) takes its place first.") }; for k in r.bots.indices where r.bots[k].role == .coordinator { r.bots[k].role = .specialist } }
            if r.bots[i].role == .coordinator, role != .coordinator { throw HubError("Choose another Coordinator first. A hub always has one.") }
            r.bots[i].role = role; r.bots[i].missing = nil; return r
        }
    }
    public func setTrust(_ id: String, _ t: BotTrust) throws -> Roster { try change { r in r.bots[try at(id, r)].trust = t; return r } }
    /// Takes every suggestion as it stands. The Coordinator's place is never filled this way when it is taken.
    public func confirm() throws -> Roster { try change { r in for i in r.bots.indices where r.bots[i].role == nil { let s = r.bots[i].suggested ?? .specialist; r.bots[i].role = s == .coordinator && r.coordinator != nil ? .specialist : s }; return r } }
    public func add(_ name: String, _ role: BotRole) throws -> Roster { let n = try Self.name(name); return try change { r in guard !r.bots.contains(where: { $0.id == Bot.id(n) }) else { throw HubError("\(n) is on the list already.") }; if role == .coordinator, let c = r.coordinator { throw HubError("\(c.name) is the Coordinator. A hub has one.") }; r.bots.append(Bot(n, role: role)); return r } }
    public func forget(_ id: String) throws -> Roster { try change { r in let i = try at(id, r); guard r.bots[i].role != .coordinator else { throw HubError("Choose another Coordinator first. A hub always has one.") }; r.bots.remove(at: i); return r } }
}
