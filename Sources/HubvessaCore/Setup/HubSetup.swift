// Makes a hub in a folder: only what is missing is added, and nothing that is there is replaced.
import Foundation

public struct SetupStep: Codable, Equatable, Identifiable, Sendable { public var name: String, proof: String, ok: Bool; public var id: String { name }; public init(_ n: String, _ p: String, _ ok: Bool = true) { name = n; proof = p; self.ok = ok } }
public struct HubSetup: Sendable {
    public let base: URL
    public init(_ base: URL) { self.base = base }
    static let folders = ["hub/plans/daily", "hub/roadmap", "hub/history", "hub/rules", "hub/skills", "hub/projects", "hub/guides", "bots"]

    /// A hub from before 2.0.0 keeps the shell its bots already use. A new one starts with the connector alone.
    public func create(_ names: HubProfile = HubNames.current, connector: Bool = true, shell: Bool? = nil) throws -> [SetupStep] {
        guard names.isUsable else { throw HubError("The hub needs a short name for the Mac and for its Coordinator.") }
        let fm = FileManager.default; var made: [String] = []; try HubCard.mayChange(base)
        let was = fm.fileExists(atPath: base.appending(path: "store/messages.sqlite").path)
        try fm.createDirectory(at: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if !was { HubNames.current = names }
        let store = try MessageStore(base.appending(path: "store"))
        for f in Self.folders where !fm.fileExists(atPath: base.appending(path: f).path) { try fm.createDirectory(at: base.appending(path: f), withIntermediateDirectories: true); made.append(f) }
        let old = HubCard.read(base) != nil, messages = try store.snapshot(for: .owner, thread: nil).threads.reduce(0) { $0 + $1.total }
        if !old { var c = HubCard(machine: was ? HubNames.machine : names.machine); if was { c.machine = names.machine }; c.connector = connector; c.shell = shell ?? (messages > 0); try c.write(base); made.append(HubCard.file) }
        for (p, t) in [("hub/rules/rules.md", HubTemplates.rules)] + HubGuides.files() { let u = base.appending(path: p); if !fm.fileExists(atPath: u.path) { try Data(t.utf8).write(to: u, options: .withoutOverwriting); made.append(p) } }
        if !fm.fileExists(atPath: base.appending(path: "bots/registry.json").path) { _ = try RosterFile(base).add(HubNames.bot, .coordinator); made.append("bots/registry.json") }
        let c = HubCard.read(base)!; var n = HubNames.current; n.machine = c.machine; HubNames.current = n
        return [SetupStep("Create the hub", made.isEmpty ? "everything was there already" : "added \(made.count): \(made.prefix(4).joined(separator: ", "))\(made.count > 4 ? "…" : "")"), SetupStep("Message store", "schema \(try store.schema), \(messages) messages"), SetupStep("Ways in", "connector \(c.connector ? "on" : "off"), shell \(c.shell ? "on" : "off")")]
    }
    /// The checks of the health page. Each says what it saw.
    public func check() -> [SetupStep] {
        var s: [SetupStep] = []; let c = HubCard.read(base), g = HubGuard.read(base)
        var u = utsname(); uname(&u); let arch = withUnsafeBytes(of: &u.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }, v = ProcessInfo.processInfo.operatingSystemVersion
        s.append(SetupStep("Mac", "\(arch == "arm64" ? "Apple Silicon" : arch), macOS \(v.majorVersion).\(v.minorVersion)", arch == "arm64" && v.majorVersion >= 15)); s.append(SetupStep("Helper", HelperVersion.current))
        s.append(SetupStep("Hub", c.map { "\($0.state.rawValue), number \($0.generation)" } ?? "not set up", c?.refusal() == nil && c != nil))
        do { let m = try MessageStore(base.appending(path: "store")); let ok = try m.sql.query("PRAGMA quick_check") { $0.text(0) } == ["ok"]; s.append(SetupStep("Message store", "\(try HubMoveDesk.counts(m.sql).messages) messages, \(ok ? "sound" : "damaged")", ok)) } catch { s.append(SetupStep("Message store", error.localizedDescription, false)) }
        do { let sum = try HubMoveDesk(base).prove(); s.append(SetupStep("Round trip", "message and file, SHA-256 \(sum.prefix(8))…")) } catch { s.append(SetupStep("Round trip", error.localizedDescription, false)) }
        s += HubServices(base).check()
        s.append(SetupStep("Guards", g.line, g.isWell)); return s
    }
}
/// Files a new hub starts with. A hub that has its own keeps them.
public enum HubTemplates {
    public static var rules: String { """
        # Standing rules

        ## Hard rule
        Rule: No local models run on the hub.
        Why: The hub keeps messages and records and builds software. It stays free for that.

        ## Standing rules
        | Rule | What it means | Set |
        | --- | --- | --- |
        | 24-hour soaks | Each app soaks for 24 hours on its own clock; a new build restarts that app's 24 hours | default |
        | No proof, not done | Work is done when its checks passed or what was not checked is written down | default |
        | Ask first | Sending, publishing, deleting and spending wait for a yes | default |

        """ }
    /// Lines about soaks that still say 72 hours, as hubs from before 2.0.0 may have, with 24 in their place. Nil when there are none.
    static func soaks(_ t: String) -> String? {
        let n = t.components(separatedBy: "\n").map { l in l.localizedCaseInsensitiveContains("soak") ? l.replacing(/\b72([ -]?)(hour|h\b)/.ignoresCase()) { "24\($0.1)\($0.2)" } : l }.joined(separator: "\n"); return n == t ? nil : n
    }
    static func hasOldSoak(_ base: URL) -> Bool { (try? String(contentsOf: base.appending(path: "hub/rules/rules.md"), encoding: .utf8)).flatMap(soaks) != nil }
    /// The owner asked for it. The earlier file is kept beside the store's copies.
    static func renewSoak(_ base: URL) throws {
        try HubCard.mayChange(base); let u = base.appending(path: "hub/rules/rules.md"), d = base.appending(path: "backups"); guard let t = try? String(contentsOf: u, encoding: .utf8), let n = soaks(t) else { throw HubError("The rules do not say 72 hours any more.") }
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); let k = d.appending(path: "rules-before-24-hour-soaks.md"); if !FileManager.default.fileExists(atPath: k.path) { try Data(t.utf8).write(to: k) }
        try Data(n.utf8).write(to: u, options: .atomic)
    }
}
