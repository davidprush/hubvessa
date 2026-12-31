// The names a hub goes by: its Mac, its Coordinator, and the word that marks the Coordinator's messages in the store.
import Foundation

public struct MachineConfig: Codable, Equatable, Identifiable, Sendable {
    public var name: String
    public var role: String = ""
    public var addresses: [String] = []
    public var account: String = ""
    public var identity: String = ""
    public var hostKeyAlias: String = ""
    public var builder: String = ""
    public var id: String { name }

    public init(name: String, role: String = "", addresses: [String] = [], account: String = "", identity: String = "", hostKeyAlias: String = "", builder: String = "") {
        self.name = name; self.role = role; self.addresses = addresses; self.account = account; self.identity = identity; self.hostKeyAlias = hostKeyAlias; self.builder = builder
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        role = (try? c.decodeIfPresent(String.self, forKey: .role)) ?? ""
        addresses = (try? c.decodeIfPresent([String].self, forKey: .addresses)) ?? []
        account = (try? c.decodeIfPresent(String.self, forKey: .account)) ?? ""
        identity = (try? c.decodeIfPresent(String.self, forKey: .identity)) ?? ""
        hostKeyAlias = (try? c.decodeIfPresent(String.self, forKey: .hostKeyAlias)) ?? ""
        builder = (try? c.decodeIfPresent(String.self, forKey: .builder)) ?? ""
    }
}

public struct HubProfile: Codable, Equatable, Sendable {
    public var machine: String, bot: String, key: String
    public var role: String = ""
    public var addresses: [String] = []
    public var account: String = ""
    public var identity: String = ""
    public var hostKeyAlias: String = ""
    public var primaryBuilder: String = ""
    public var fallbackBuilder: String = ""
    public var machines: [MachineConfig] = []
    /// Earlier hub addresses, and the earlier hub Mac, for a one-time move of saved connections.
    public var previousHubAddresses: [String] = [], previousHubs: [String] = []
    /// Macs the person configured in this app. They stay when the hub reports its own list.
    public var ownMachines: [MachineConfig]? = nil
    public var removedMachines: [String]? = nil

    public init(machine: String, bot: String, key: String, role: String = "", addresses: [String] = [], account: String = "", identity: String = "", hostKeyAlias: String = "", primaryBuilder: String = "", fallbackBuilder: String = "", machines: [MachineConfig] = []) {
        self.machine = machine; self.bot = bot; self.key = key; self.role = role; self.addresses = addresses; self.account = account; self.identity = identity; self.hostKeyAlias = hostKeyAlias; self.primaryBuilder = primaryBuilder; self.fallbackBuilder = fallbackBuilder; self.machines = machines
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        machine = try c.decode(String.self, forKey: .machine)
        bot = try c.decode(String.self, forKey: .bot)
        key = try c.decode(String.self, forKey: .key)
        role = (try? c.decodeIfPresent(String.self, forKey: .role)) ?? ""
        addresses = (try? c.decodeIfPresent([String].self, forKey: .addresses)) ?? []
        account = (try? c.decodeIfPresent(String.self, forKey: .account)) ?? ""
        identity = (try? c.decodeIfPresent(String.self, forKey: .identity)) ?? ""
        hostKeyAlias = (try? c.decodeIfPresent(String.self, forKey: .hostKeyAlias)) ?? ""
        primaryBuilder = (try? c.decodeIfPresent(String.self, forKey: .primaryBuilder)) ?? ""
        fallbackBuilder = (try? c.decodeIfPresent(String.self, forKey: .fallbackBuilder)) ?? ""
        machines = (try? c.decodeIfPresent([MachineConfig].self, forKey: .machines)) ?? []
        previousHubAddresses = (try? c.decodeIfPresent([String].self, forKey: .previousHubAddresses)) ?? []
        previousHubs = (try? c.decodeIfPresent([String].self, forKey: .previousHubs)) ?? []
        ownMachines = try? c.decodeIfPresent([MachineConfig].self, forKey: .ownMachines)
        removedMachines = try? c.decodeIfPresent([String].self, forKey: .removedMachines)
    }
    /// What a copy says before it knows its own hub. No person's Mac or bot is named here.
    public static let usual = HubProfile(machine: "HubMachine", bot: "Strategist", key: "strategist")
    /// Names come from files and other Macs, so they are kept short, on one line and never empty.
    public var isUsable: Bool {
        func fine(_ s: String, _ most: Int) -> Bool { let t = s.trimmingCharacters(in: .whitespaces); return !t.isEmpty && s.count <= most && !s.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } }
        return fine(machine, 40) && fine(bot, 40) && Self.isKey(key)
    }
    public static func isKey(_ k: String) -> Bool { k != "owner" && k.wholeMatch(of: /[a-z0-9][a-z0-9-]{0,39}/) != nil }
    public static func normalHost(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while t.hasSuffix(".") { t.removeLast() }
        return t
    }
    public func machineConfig(at host: String) -> MachineConfig? {
        let h = Self.normalHost(host)
        guard !h.isEmpty else { return nil }
        if let m = machines.first(where: { Self.normalHost($0.name) == h || $0.addresses.contains(where: { Self.normalHost($0) == h }) }) {
            var found = m
            if Self.normalHost(m.name) == Self.normalHost(machine) {
                if found.addresses.isEmpty { found.addresses = addresses }
                if !account.isEmpty { found.account = account }
                if !identity.isEmpty { found.identity = identity }
                if !hostKeyAlias.isEmpty { found.hostKeyAlias = hostKeyAlias }
            }
            return found
        }
        if Self.normalHost(machine) == h || addresses.contains(where: { Self.normalHost($0) == h }) {
            return MachineConfig(name: machine, role: role, addresses: addresses, account: account, identity: identity, hostKeyAlias: hostKeyAlias)
        }
        return nil
    }
    var hubConnection: Address? {
        let m = machineConfig(at: machine)
        let list = Address(fallbacks: addresses.isEmpty ? (m?.addresses ?? []) : addresses).hosts
        guard let first = list.first else { return nil }
        func pick(_ a: String, _ b: String?) -> String { a.isEmpty ? (b ?? "") : a }
        return Address(host: first, account: pick(account, m?.account), fallbacks: Array(list.dropFirst()), identity: pick(identity, m?.identity), hostKeyAlias: pick(hostKeyAlias, m?.hostKeyAlias))
    }
    /// Older helpers only report names. Keep the fleet that this edition carries.
    public func retainingFleet(from base: HubProfile) -> HubProfile {
        var n = self
        if Self.normalHost(machine) == Self.normalHost(base.machine) {
            if n.role.isEmpty { n.role = base.role }
            if n.addresses.isEmpty { n.addresses = base.addresses }
            if n.account.isEmpty { n.account = base.account }
            if n.identity.isEmpty { n.identity = base.identity }
            if n.hostKeyAlias.isEmpty { n.hostKeyAlias = base.hostKeyAlias }
        }
        if n.machines.isEmpty { n.machines = base.machines }
        if n.primaryBuilder.isEmpty { n.primaryBuilder = base.primaryBuilder }
        if n.fallbackBuilder.isEmpty { n.fallbackBuilder = base.fallbackBuilder }
        return n
    }
    /// Combines the machines a hub reports with those the person added in this app.
    public func displayedMachines(_ reported: [MachineConfig]) -> [MachineConfig] {
        let base = reported.isEmpty ? machines : reported
        guard ownMachines != nil || removedMachines != nil else { return base }
        let own = ownMachines ?? [], removed = removedMachines ?? []
        return own + base.filter { b in
            !own.contains { MachineSetup.same($0.name, b.name) } && !removed.contains { MachineSetup.same($0, b.name) }
        }
    }
    public func roleText(for name: String, isHub: Bool, machines extra: [MachineConfig] = [], primaryBuilder extraPrimary: String = "", fallbackBuilder extraFallback: String = "") -> String {
        let all = extra.isEmpty ? machines : extra
        let primary = extraPrimary.isEmpty ? primaryBuilder : extraPrimary
        let fallback = extraFallback.isEmpty ? fallbackBuilder : extraFallback
        if let m = all.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }), !m.role.isEmpty {
            if isHub && !m.role.lowercased().contains("hub") { return "hub · " + m.role }
            return m.role
        }
        if isHub {
            if !role.isEmpty { return role }
            if !primary.isEmpty && primary.caseInsensitiveCompare(name) != .orderedSame { return "hub · message store" }
            return "hub · message store · build host"
        }
        if !primary.isEmpty && primary.caseInsensitiveCompare(name) == .orderedSame { return "primary builder" }
        if !fallback.isEmpty && fallback.caseInsensitiveCompare(name) == .orderedSame { return "fallback builder" }
        return "desk"
    }
    public func builderTarget(preferPrimary: Bool = true, machines extra: [MachineConfig] = [], primaryBuilder extraPrimary: String = "", fallbackBuilder extraFallback: String = "") -> MachineConfig? {
        let all = extra.isEmpty ? machines : extra
        let primary = extraPrimary.isEmpty ? primaryBuilder : extraPrimary
        let fallback = extraFallback.isEmpty ? fallbackBuilder : extraFallback
        let first = preferPrimary ? primary : fallback
        let second = preferPrimary ? fallback : primary
        if !first.isEmpty, let m = all.first(where: { $0.name.caseInsensitiveCompare(first) == .orderedSame }) { return m }
        if !first.isEmpty { return MachineConfig(name: first, role: preferPrimary ? "primary builder" : "fallback builder", builder: preferPrimary ? "primary" : "fallback") }
        let tag = preferPrimary ? "primary" : "fallback"
        if let m = all.first(where: { $0.builder.caseInsensitiveCompare(tag) == .orderedSame }) { return m }
        if !second.isEmpty, let m = all.first(where: { $0.name.caseInsensitiveCompare(second) == .orderedSame }) { return m }
        if !second.isEmpty { return MachineConfig(name: second, role: preferPrimary ? "fallback builder" : "primary builder", builder: preferPrimary ? "fallback" : "primary") }
        return nil
    }
    public static func edition() -> HubProfile { packaged() }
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
