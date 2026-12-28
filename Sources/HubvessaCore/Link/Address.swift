// Where HubMachine is, and the ssh commands that reach it.
import Foundation

public struct Address: Codable, Equatable, Sendable {
    public static let usualHelper = "~/Hubvessa/bin/hubvessactl"
    public var host = "", account = "", helper = Address.usualHelper, port: Int?
    /// The hub is on this Mac, so its helper is started directly and no ssh is used.
    public var here = false
    public static func onThisMac(_ helper: String = Address.usualHelper) -> Address { var a = Address(helper: helper); a.here = true; return a }
    public init(host: String = "", account: String = "", helper: String = Address.usualHelper, port: Int? = nil) { self.host = host; self.account = account; self.helper = helper; self.port = port }

    /// What is wrong with the address, in words, or nil.
    public var problem: String? {
        if here { return nil }
        let h = host.trimmingCharacters(in: .whitespaces), a = account.trimmingCharacters(in: .whitespaces)
        if h.isEmpty { return "\(HubNames.machine)'s address is not set. Open Settings, then Connection." }
        let ok = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_:%")
        if h.hasPrefix("-") || h.unicodeScalars.contains(where: { !ok.contains($0) }) { return "The address \(h) is not a Mac's name or number. Put the account in its own field." }
        if a.hasPrefix("-") || a.unicodeScalars.contains(where: { !ok.contains($0) }) { return "The account \(a) is not a valid account name." }
        return nil
    }
    var remote: String {
        let h = helper.trimmingCharacters(in: .whitespaces), q = { (s: String) in "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        return (h.hasPrefix("~/") ? "\"$HOME\"/" + q(String(h.dropFirst(2))) : q(h.isEmpty ? Address.usualHelper : h)) + " serve"
    }
    /// Each command is tried in turn until one reaches the store: first ssh's own settings, then each key by itself.
    /// A key can be set up on HubMachine for another purpose only, so a login that works is not enough.
    public func commands(keys: [URL], extra: [String] = []) -> [[String]] {
        if here { let h = helper.trimmingCharacters(in: .whitespaces); return [[((h.isEmpty ? Address.usualHelper : h) as NSString).expandingTildeInPath, "serve"]] }
        var base = ["/usr/bin/ssh", "-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=6", "-o", "ServerAliveInterval=10", "-o", "ServerAliveCountMax=2", "-o", "ClearAllForwardings=yes", "-o", "ForwardAgent=no", "-o", "ControlMaster=no", "-o", "ControlPath=none", "-o", "LogLevel=ERROR"] + extra
        if let port { base += ["-p", String(port)] }
        let a = account.trimmingCharacters(in: .whitespaces); if !a.isEmpty { base += ["-l", a] }
        let end = ["--", host.trimmingCharacters(in: .whitespaces), remote]
        return [base + end] + keys.map { base + ["-o", "IdentitiesOnly=yes", "-i", $0.path] + end }
    }
}
