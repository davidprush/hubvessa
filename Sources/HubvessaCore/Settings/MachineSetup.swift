// The Macs a person adds during setup or in Settings. Nothing is added for them.
import Foundation

public enum MachineRole: String, Codable, CaseIterable, Sendable {
    case hub = "hub"
    case buildHost = "build host"
    case deskClient = "desk client"
    case readOnlyMonitor = "read-only monitor"

    public var title: String {
        switch self {
        case .hub: "Hub"
        case .buildHost: "Build host"
        case .deskClient: "Desk client"
        case .readOnlyMonitor: "Read-only monitor"
        }
    }
}

public struct MachineSetup: Codable, Equatable, Sendable {
    public static let file = "machines.json"
    public var machines: [MachineConfig] = []
    /// Machines that are this Mac. A hub among them is reached directly, without SSH.
    public var thisMac: [String] = []
    public var activeHub = ""
    public var removed: [String] = []
    public init() {}

    public static func same(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }
    public func machine(_ name: String) -> MachineConfig? { machines.first { Self.same($0.name, name) } }
    public func isThisMac(_ m: MachineConfig, mac: String) -> Bool {
        thisMac.contains { Self.same($0, m.name) } || (!mac.isEmpty && Self.same(m.name, mac))
    }
    public func monitorsOnly(mac: String) -> Bool {
        machines.contains { $0.role == MachineRole.readOnlyMonitor.rawValue && isThisMac($0, mac: mac) }
    }
    public func local(_ m: MachineConfig) -> Bool { thisMac.contains { Self.same($0, m.name) } }

    public func address(of m: MachineConfig, helper: String = Address.usualHelper) -> Address {
        if local(m) { return .onThisMac(helper) }
        let list = m.addresses
        return Address(host: list.first ?? "", account: m.account, helper: helper, fallbacks: Array(list.dropFirst()), identity: m.identity, hostKeyAlias: m.hostKeyAlias)
    }

    /// Adds or replaces one machine after checking everything the person entered.
    public mutating func put(_ draft: MachineConfig, replacing old: String? = nil, here: Bool = false) throws {
        var m = draft
        m.name = m.name.trimmingCharacters(in: .whitespacesAndNewlines)
        m.account = m.account.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !m.name.isEmpty else { throw HubError("Give this Mac a name or an address.") }
        guard m.name.count <= 40, !m.name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw HubError("Use a name of at most 40 characters, on one line.")
        }
        guard let role = MachineRole(rawValue: m.role) else { throw HubError("Choose a role for this Mac.") }
        if let old, machine(old) == nil { throw HubError("That Mac is no longer in the list.") }
        if machines.contains(where: { candidate in Self.same(candidate.name, m.name) && !(old.map { Self.same($0, candidate.name) } ?? false) }) {
            throw HubError("A Mac named \(m.name) is already in the list.")
        }
        var list: [String] = []
        for raw in m.addresses {
            let a = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !a.isEmpty, !list.contains(where: { $0.lowercased() == a.lowercased() }) { list.append(a) }
        }
        if list.isEmpty && !here {
            guard Address(host: m.name).problem == nil else {
                throw HubError("Add an address, such as a Tailscale name or a local network name. The first address is tried first.")
            }
            list = [m.name]
        }
        m.addresses = list
        let check = Address(host: list.first ?? "localhost", account: m.account, fallbacks: Array(list.dropFirst()), identity: m.identity, hostKeyAlias: m.hostKeyAlias)
        if let p = check.problem { throw HubError(p) }

        var others = machines
        if let old { others.removeAll { Self.same($0.name, old) } }
        if role == .buildHost {
            let previous = old.flatMap { machine($0) }
            if previous?.role == MachineRole.buildHost.rawValue { m.builder = previous!.builder }
            else { m.builder = others.contains { $0.role == MachineRole.buildHost.rawValue && $0.builder == "primary" } ? "fallback" : "primary" }
        } else { m.builder = "" }

        if let old, let i = machines.firstIndex(where: { Self.same($0.name, old) }) { machines[i] = m }
        else { machines.append(m) }
        thisMac.removeAll { Self.same($0, old ?? m.name) || Self.same($0, m.name) }
        if here { thisMac.append(m.name) }
        removed.removeAll { Self.same($0, m.name) }
        if let old, !Self.same(old, m.name), !removed.contains(where: { Self.same($0, old) }) { removed.append(old) }
        if let old, Self.same(activeHub, old) { activeHub = role == .hub ? m.name : "" }
        promoteBuilder()
    }

    public mutating func remove(_ name: String) {
        machines.removeAll { Self.same($0.name, name) }
        thisMac.removeAll { Self.same($0, name) }
        if !removed.contains(where: { Self.same($0, name) }) { removed.append(name) }
        if Self.same(activeHub, name) { activeHub = "" }
        promoteBuilder()
    }

    public mutating func promoteBuilder() {
        let builds = machines.indices.filter { machines[$0].role == MachineRole.buildHost.rawValue }
        if let first = builds.first, !builds.contains(where: { machines[$0].builder == "primary" }) { machines[first].builder = "primary" }
    }

    public var configured: Bool { !machines.isEmpty || !removed.isEmpty }

    /// The person's own entries come first and replace the same machine from the edition or the hub.
    public func apply(to profile: HubProfile) -> HubProfile {
        guard configured else { return profile }
        var n = profile
        func replaced(_ name: String) -> Bool {
            machines.contains { Self.same($0.name, name) } || removed.contains { Self.same($0, name) }
        }
        n.machines = machines + profile.machines.filter { !replaced($0.name) }
        if !n.primaryBuilder.isEmpty && replaced(n.primaryBuilder) && !machines.contains(where: { Self.same($0.name, n.primaryBuilder) && $0.role == MachineRole.buildHost.rawValue }) { n.primaryBuilder = "" }
        if !n.fallbackBuilder.isEmpty && replaced(n.fallbackBuilder) && !machines.contains(where: { Self.same($0.name, n.fallbackBuilder) && $0.role == MachineRole.buildHost.rawValue }) { n.fallbackBuilder = "" }
        for m in machines where m.role == MachineRole.buildHost.rawValue {
            if Self.same(n.primaryBuilder, m.name) || Self.same(n.fallbackBuilder, m.name) { continue }
            if n.primaryBuilder.isEmpty { n.primaryBuilder = m.name }
            else if n.fallbackBuilder.isEmpty { n.fallbackBuilder = m.name }
        }
        n.ownMachines = machines
        n.removedMachines = removed.isEmpty ? nil : removed
        return n
    }
}

/// Only the list a person configured on this Mac decides whether this app writes to a hub.
public final class MachineAccess: @unchecked Sendable {
    private let lock = NSLock()
    private var readOnly = false
    public init() {}
    public var monitoring: Bool {
        get { lock.withLock { readOnly } }
        set { lock.withLock { readOnly = newValue } }
    }
}

public final class MonitoredHub: Hub, @unchecked Sendable {
    public let base: any Hub
    private let access: MachineAccess
    public init(_ base: any Hub, access: MachineAccess) { self.base = base; self.access = access }
    public func call(_ q: Request) async throws -> Reply {
        if access.monitoring && !Self.reads(q) {
            throw HubError("This Mac is a read-only monitor. It can read the hub but cannot change it.")
        }
        return try await base.call(q)
    }
    public static func reads(_ q: Request) -> Bool {
        switch q.op {
        case .hello, .sync, .get, .search, .records, .history, .list, .look, .piece, .find, .telemetry, .plans, .proposals:
            return true
        case .library: return q.id != nil
        case .hub: return q.ask?.step == .state
        case .bots: return q.bot?.step == .list
        case .board: return q.board?.step == .list
        case .reminders: return q.reminder == nil
        default: return false
        }
    }
    public static func link(_ h: any Hub) -> HubLink? {
        (h as? HubLink) ?? ((h as? MonitoredHub)?.base as? HubLink)
    }
}
