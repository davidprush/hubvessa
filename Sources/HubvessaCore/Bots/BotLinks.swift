// One key per bot for the hub connector. The hub keeps only the SHA-256 of a key; the key itself is shown once.
import Foundation
import Security

public struct BotLink: Codable, Equatable, Sendable { public var bot: String, name: String, hash: String, made: Double }
public struct BotLinks: Sendable {
    let base: URL
    public init(_ base: URL) { self.base = base }
    private var file: URL { base.appending(path: "bots/links.json") }
    public var all: [BotLink] { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([BotLink].self, from: $0) } ?? [] }
    private func keep(_ l: [BotLink]) throws { try HubCard.mayChange(base); try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true); try JSONEncoder().encode(l).write(to: file, options: .atomic); try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path) }
    /// A new key for this bot. Any earlier one stops working at once.
    public func make(_ name: String) throws -> String {
        let n = try RosterFile.name(name); var b = [UInt8](repeating: 0, count: 32); guard SecRandomCopyBytes(kSecRandomDefault, b.count, &b) == errSecSuccess else { throw HubError("macOS gave no random numbers for a key.") }
        let key = "hv_" + Data(b).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        try keep(all.filter { $0.bot != Bot.id(n) } + [BotLink(bot: Bot.id(n), name: n, hash: Checksum.of(Data(key.utf8)), made: Date().timeIntervalSince1970)]); return key
    }
    public func remove(_ bot: String) throws { try keep(all.filter { $0.bot != Bot.id(bot) }) }
    /// Which bot holds this key. Every stored hash is compared in full, so the time taken says nothing.
    public func holder(_ key: String) -> BotLink? {
        let h = Array(Checksum.of(Data(key.utf8)).utf8); var found: BotLink?
        for l in all { let k = Array(l.hash.utf8); if k.count == h.count, zip(k, h).reduce(UInt8(0), { $0 | ($1.0 ^ $1.1) }) == 0 { found = l } }; return found
    }
}
