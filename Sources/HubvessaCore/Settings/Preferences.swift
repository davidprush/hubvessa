// Settings, kept on this Mac only.
import Foundation

public struct Preferences: Codable, Equatable, Sendable {
    public enum Look: String, Codable, Sendable, CaseIterable { case system, dark, light, huddy, slate
        public var title: String { switch self { case .system: "System (default)"; case .dark: "Dark"; case .light: "Light"; case .huddy: "HUDdy"; case .slate: "HUDdy Slate" } }
    }
    public enum Way: String, Codable, Sendable, CaseIterable { case local, ssh, mac }
    public var look = Look.system, way = Way.local
    /// The Mac picked on the local network, and the name or ssh alias used elsewhere.
    public var localHost = "", sshHost = "", account = "", helper = Address.usualHelper
    public var fallbacks: [String] = [], identity = "", hostKeyAlias = ""
    /// The profile whose default connection was applied. Later choices in Settings are kept.
    public var profileConnection = ""
    public var notify = true, downloads = "", name = ""
    /// Where the library is exported to, which parts, and whether a ZIP is made too.
    public var library = "", libraryParts = LibraryPart.allCases, libraryZip = false
    /// Saved height of the bottom Terminal Drawer in points.
    public var drawerHeight: Double = 280
    public init() {}
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self), n = Preferences()
        func get<T: Decodable>(_ k: CodingKeys, _ v: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? v }
        look = get(.look, n.look); way = get(.way, n.way); localHost = get(.localHost, ""); sshHost = get(.sshHost, ""); account = get(.account, ""); helper = get(.helper, n.helper); fallbacks = get(.fallbacks, []); identity = get(.identity, ""); hostKeyAlias = get(.hostKeyAlias, ""); profileConnection = get(.profileConnection, ""); notify = get(.notify, true); downloads = get(.downloads, ""); name = get(.name, "")
        library = get(.library, ""); libraryParts = get(.libraryParts, n.libraryParts); libraryZip = get(.libraryZip, false)
        drawerHeight = get(.drawerHeight, 280)
    }
    public var address: Address { way == .mac ? .onThisMac(helper) : Address(host: way == .local ? localHost : sshHost, account: account, helper: helper, fallbacks: fallbacks, identity: identity, hostKeyAlias: hostKeyAlias) }
    public func applying(_ profile: HubProfile, thisMac: String = ThisMac.name) -> Preferences {
        guard let target = profile.hubConnection, profileConnection != profile.machine else { return self }
        var p = self
        p.profileConnection = profile.machine
        let saved = HubProfile.normalHost(way == .local ? localHost : way == .ssh ? sshHost : "")
        let current = way != .mac && !saved.isEmpty && target.hosts.contains(where: { HubProfile.normalHost($0) == saved })
        let previous = way == .mac
            ? profile.previousHubs.contains(where: { HubProfile.normalHost($0) == HubProfile.normalHost(thisMac) })
            : !saved.isEmpty && profile.previousHubAddresses.contains(where: { HubProfile.normalHost($0) == saved })
        let empty = way != .mac && saved.isEmpty
        if current {
            let h = way == .local ? localHost : sshHost
            if p.fallbacks.isEmpty { p.fallbacks = target.hosts.filter { HubProfile.normalHost($0) != HubProfile.normalHost(h) } }
            if p.account.isEmpty { p.account = target.account }
            if p.identity.isEmpty { p.identity = target.identity }
            if p.hostKeyAlias.isEmpty { p.hostKeyAlias = target.hostKeyAlias }
        } else if previous || empty {
            p.way = target.host.lowercased().hasSuffix(".local") ? .local : .ssh
            p.localHost = p.way == .local ? target.host : ""
            p.sshHost = p.way == .ssh ? target.host : ""
            p.fallbacks = target.fallbacks
            p.account = target.account
            p.identity = target.identity
            p.hostKeyAlias = target.hostKeyAlias
            p.helper = Address.usualHelper
        }
        return p
    }
    public var folder: URL { downloads.isEmpty ? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads/Hubvessa") : URL(fileURLWithPath: downloads) }
    public var libraryFolder: URL { library.isEmpty ? LibraryOrder.usual : URL(fileURLWithPath: library) }
}

/// The app's own folder on this Mac.
public struct LocalFiles: Sendable {
    public let folder: URL
    public init(_ folder: URL) { self.folder = folder }
    public static func standard(_ env: [String: String] = ProcessInfo.processInfo.environment) -> LocalFiles {
        LocalFiles(env["HUBVESSA_HOME"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Hubvessa"))
    }
    /// Pictures that can be fetched again. macOS may clear its Caches folder when the disk is full.
    public var pictures: URL { self.folder == LocalFiles.standard([:]).folder ? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Caches/app.hubvessa.Hubvessa/pictures") : folder.appending(path: "pictures") }
    public func load<T: Decodable>(_ name: String, _ none: T) -> T { (try? Data(contentsOf: folder.appending(path: name))).flatMap { try? JSONDecoder().decode(T.self, from: $0) } ?? none }
    public func save<T: Encodable>(_ name: String, _ v: T) throws {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let f = folder.appending(path: name)
            try JSONEncoder().encode(v).write(to: f, options: .atomic); try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: f.path)
        } catch { throw HubError("Hubvessa could not save to (folder.path). (error.localizedDescription)") }
    }
}
