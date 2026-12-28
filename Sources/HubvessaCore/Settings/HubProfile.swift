// The names a hub goes by: its Mac, its Coordinator, and the word that marks the Coordinator's messages in the store.
import Foundation

public struct HubProfile: Codable, Equatable, Sendable {
    public var machine: String, bot: String, key: String
    public init(machine: String, bot: String, key: String) { self.machine = machine; self.bot = bot; self.key = key }
    /// What a copy says before it knows its own hub. No person's Mac or bot is named here.
    public static let usual = HubProfile(machine: "HubMachine", bot: "Strategist", key: "strategist")
    /// Names come from files and other Macs, so they are kept short, on one line and never empty.
    public var isUsable: Bool {
        func fine(_ s: String, _ most: Int) -> Bool { let t = s.trimmingCharacters(in: .whitespaces); return !t.isEmpty && s.count <= most && !s.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } }
        return fine(machine, 40) && fine(bot, 40) && Self.isKey(key)
    }
    public static func isKey(_ k: String) -> Bool { k != "owner" && k.wholeMatch(of: /[a-z0-9][a-z0-9-]{0,39}/) != nil }
    static func read(_ u: URL) -> HubProfile? { (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode(HubProfile.self, from: $0) }.flatMap { $0.isUsable ? $0 : nil } }
    /// An edition may carry its own names in profile.json. Checks can name another file.
    static func packaged(_ env: [String: String] = ProcessInfo.processInfo.environment) -> HubProfile {
        if let p = env["HUBVESSA_PROFILE"], let r = read(URL(fileURLWithPath: p)) { return r }
        let own = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources/profile.json")
        return own.flatMap(read) ?? .usual
    }
}
/// The names in use. They follow the hub that is open, so one app speaks of any hub correctly.
public enum HubNames {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var now = HubProfile.packaged()
    public static var current: HubProfile { get { lock.withLock { now } } set { if newValue.isUsable { lock.withLock { now = newValue } } } }
    public static var machine: String { current.machine }
    public static var bot: String { current.bot }
    public static var key: String { current.key }
}
