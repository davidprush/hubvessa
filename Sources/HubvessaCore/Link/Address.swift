// Where HubMachine is, and the ssh commands that reach it.
import Foundation

public struct Address: Codable, Equatable, Sendable {
    public static let usualHelper = "~/Hubvessa/bin/hubvessactl"
    public var host = "", account = "", helper = Address.usualHelper, port: Int?
    /// Ordered fallback addresses tried when the primary host cannot be reached.
    public var fallbacks: [String] = []
    /// Optional explicit SSH identity file and HostKeyAlias; empty values defer to ~/.ssh/config.
    public var identity = "", hostKeyAlias = ""
    /// The hub is on this Mac, so its helper is started directly and no ssh is used.
    public var here = false

    public static func onThisMac(_ helper: String = Address.usualHelper) -> Address { var a = Address(helper: helper); a.here = true; return a }
    public init(host: String = "", account: String = "", helper: String = Address.usualHelper, port: Int? = nil, fallbacks: [String] = [], identity: String = "", hostKeyAlias: String = "") {
        self.host = host; self.account = account; self.helper = helper; self.port = port; self.fallbacks = fallbacks; self.identity = identity; self.hostKeyAlias = hostKeyAlias
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        host = (try? c.decodeIfPresent(String.self, forKey: .host)) ?? ""
        account = (try? c.decodeIfPresent(String.self, forKey: .account)) ?? ""
        helper = (try? c.decodeIfPresent(String.self, forKey: .helper)) ?? Address.usualHelper
        port = try? c.decodeIfPresent(Int.self, forKey: .port)
        fallbacks = (try? c.decodeIfPresent([String].self, forKey: .fallbacks)) ?? []
        identity = (try? c.decodeIfPresent(String.self, forKey: .identity)) ?? ""
        hostKeyAlias = (try? c.decodeIfPresent(String.self, forKey: .hostKeyAlias)) ?? ""
        here = (try? c.decodeIfPresent(Bool.self, forKey: .here)) ?? false
    }

    /// Ordered, deduplicated non-empty hosts to try in turn.
    public var hosts: [String] {
        var out: [String] = [], seen = Set<String>()
        for raw in [host] + fallbacks {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty, seen.insert(t.lowercased()).inserted { out.append(t) }
        }
        return out
    }

    /// What is wrong with the address, in words, or nil.
    public var problem: String? {
        if here { return nil }
        let list = hosts, a = account.trimmingCharacters(in: .whitespaces), alias = hostKeyAlias.trimmingCharacters(in: .whitespaces), id = identity.trimmingCharacters(in: .whitespaces)
        if list.isEmpty { return "\(HubNames.machine)'s address is not set. Open Settings, then Connection." }
        let ok = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_:%")
        for h in list {
            if h.hasPrefix("-") || h.unicodeScalars.contains(where: { !ok.contains($0) }) { return "The address \(h) is not a Mac's name or number. Put the account in its own field." }
        }
        if a.hasPrefix("-") || a.unicodeScalars.contains(where: { !ok.contains($0) }) { return "The account \(a) is not a valid account name." }
        if !alias.isEmpty && (alias.hasPrefix("-") || alias.unicodeScalars.contains(where: { !ok.contains($0) })) { return "The host key alias \(alias) is not valid." }
        if !id.isEmpty && (id.hasPrefix("-") || id.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })) { return "The identity file path is not valid." }
        return nil
    }
    var remote: String {
        let h = helper.trimmingCharacters(in: .whitespaces), q = { (s: String) in "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        return (h.hasPrefix("~/") ? "\"$HOME\"/" + q(String(h.dropFirst(2))) : q(h.isEmpty ? Address.usualHelper : h)) + " serve"
    }
    /// Extracts the target host argument from an ssh command built by commands(...).
    public static func host(of command: [String]) -> String? {
        guard let i = command.firstIndex(of: "--"), i + 1 < command.count else { return nil }
        return command[i + 1]
    }
    /// Each command is tried in turn until one reaches the store: for each host in order, first ssh's own settings (~/.ssh/config), then each key by itself (or the explicit identity file).
    public func commands(keys: [URL], extra: [String] = []) -> [[String]] {
        if here { let h = helper.trimmingCharacters(in: .whitespaces); return [[((h.isEmpty ? Address.usualHelper : h) as NSString).expandingTildeInPath, "serve"]] }
        var base = ["/usr/bin/ssh", "-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=6", "-o", "ServerAliveInterval=10", "-o", "ServerAliveCountMax=2", "-o", "ClearAllForwardings=yes", "-o", "ForwardAgent=no", "-o", "ControlMaster=no", "-o", "ControlPath=none", "-o", "LogLevel=ERROR"] + extra
        if let port { base += ["-p", String(port)] }
        let a = account.trimmingCharacters(in: .whitespaces); if !a.isEmpty { base += ["-l", a] }
        let alias = hostKeyAlias.trimmingCharacters(in: .whitespaces); if !alias.isEmpty { base += ["-o", "HostKeyAlias=" + alias] }
        let id = identity.trimmingCharacters(in: .whitespaces)
        var out: [[String]] = []
        for h in hosts {
            let end = ["--", h, remote]
            if !id.isEmpty {
                let expanded = (id as NSString).expandingTildeInPath
                out.append(base + ["-o", "IdentitiesOnly=yes", "-i", expanded] + end)
            } else {
                out.append(base + end)
                out += keys.map { base + ["-o", "IdentitiesOnly=yes", "-i", $0.path] + end }
            }
        }
        return out
    }
}
