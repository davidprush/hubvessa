// The second way in for bots: a full ssh shell on the hub's account. Only lines that Hubvessa added are ever changed.
import Foundation

public struct ShellAccess: Sendable {
    let base: URL, ssh: URL
    public init(_ base: URL, ssh: URL? = nil) { self.base = base; self.ssh = ssh ?? ProcessInfo.processInfo.environment["HUBVESSA_SSH"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".ssh") }
    public struct Key: Codable, Equatable, Identifiable, Sendable { public var bot: String, line: String; public var id: String { bot } }
    static let mark = "hubvessa-bot:"
    private var file: URL { ssh.appending(path: "authorized_keys") }
    private var kept: URL { base.appending(path: "access.json") }
    public var keys: [Key] { (try? Data(contentsOf: kept)).flatMap { try? JSONDecoder().decode([Key].self, from: $0) } ?? [] }
    private func lines() throws -> [String] { guard FileManager.default.fileExists(atPath: file.path) else { return [] }; guard let t = try? String(contentsOf: file, encoding: .utf8) else { throw HubError("\(file.path) can't be read, so it was not changed.") }; var l = t.components(separatedBy: "\n"); if l.last == "" { l.removeLast() }; return l }
    private func isOurs(_ l: String) -> Bool { l.split(separator: " ").last?.hasPrefix(Self.mark) == true }
    /// Keys that open a shell and were not added here. Turning the shell off does not touch them, and the app says so.
    public var others: Int { ((try? lines()) ?? []).filter { let t = $0.trimmingCharacters(in: .whitespaces); return !t.isEmpty && !t.hasPrefix("#") && !isOurs(t) && !t.contains("command=") }.count }

    /// One public key in its usual form. Options, more lines and private keys are refused.
    static func clean(_ s: String) throws -> String {
        let p = s.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: \.isWhitespace).map(String.init), no = HubError("That is not one public SSH key. It starts with ssh-ed25519, ecdsa-sha2 or ssh-rsa.")
        guard p.count >= 2, ["ssh-ed25519", "ecdsa-sha2-nistp256", "ecdsa-sha2-nistp384", "ecdsa-sha2-nistp521", "ssh-rsa", "sk-ssh-ed25519@openssh.com"].contains(p[0]), !s.trimmingCharacters(in: .newlines).contains("\n"), let d = Data(base64Encoded: p[1]), d.count > 30, d.dropFirst(4).starts(with: Data(p[0].utf8)) else { throw no }
        return p[0] + " " + p[1]
    }
    public func add(_ bot: String, _ key: String) throws {
        try HubCard.mayChange(base); let n = bot.trimmingCharacters(in: .whitespaces); guard n.wholeMatch(of: /[A-Za-z0-9._-]{1,40}/) != nil else { throw HubError("Give the bot's name in letters and numbers.") }
        var k = keys.filter { $0.bot != n }; k.append(Key(bot: n, line: try Self.clean(key))); try keep(k); try match()
    }
    public func remove(_ bot: String) throws { try HubCard.mayChange(base); try keep(keys.filter { $0.bot != bot }); try match() }
    private func keep(_ k: [Key]) throws { try JSONEncoder().encode(k).write(to: kept, options: .atomic); try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: kept.path) }
    /// Makes authorized_keys agree with the switch. The earlier file is kept once, and every other line stays as it is.
    public func match() throws {
        let was = try lines(), c = HubCard.read(base), on = c?.shell == true && c?.state == .live, new = was.filter { !isOurs($0) } + (on ? keys.map { "\($0.line) \(Self.mark)\($0.bot)" } : []); guard new != was else { return }
        let fm = FileManager.default; try fm.createDirectory(at: ssh, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let copy = ssh.appending(path: "authorized_keys.before-hubvessa"); if fm.fileExists(atPath: file.path), !fm.fileExists(atPath: copy.path) { try fm.copyItem(at: file, to: copy) }
        try Data((new.joined(separator: "\n") + (new.isEmpty ? "" : "\n")).utf8).write(to: file, options: .atomic); try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
