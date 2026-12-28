// Where new messages are announced, so the Coordinator wakes. Kept in wake.json on the hub, readable by its owner only.
import Foundation

public struct WakeConfig: Codable, Equatable, Sendable {
    /// hmac signs each delivery; bearer sends the key itself, which some webhooks ask for.
    public enum Style: String, Codable, Sendable, CaseIterable { case hmac, bearer }
    public var url: String, secret: String, style = Style.hmac, source = "hubvessa"
    /// Fewer than the 200 an hour a routine may run, so its own runs still fit.
    public var perHour = 150
    public static let file = "wake.json"
    public init(url: String, secret: String, style: Style = .hmac) throws {
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines), s = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let p = URLComponents(string: u), let h = p.host, !h.isEmpty, p.user == nil, p.scheme == "https" || p.scheme == "http" && ["127.0.0.1", "localhost"].contains(h) else { throw HubError("The webhook address must start with https://.") }
        guard s.count >= 16, s.count <= 500, !s.contains(where: \.isWhitespace) else { throw HubError("The webhook key is not complete.") }
        self.url = u; self.secret = s; self.style = style
    }
    public static func read(_ base: URL) -> WakeConfig? { (try? Data(contentsOf: base.appending(path: file))).flatMap { try? JSONDecoder().decode(WakeConfig.self, from: $0) } }
    public func write(_ base: URL) throws { try HubCard.mayChange(base); let u = base.appending(path: Self.file), t = base.appending(path: ".wake-\(UUID().uuidString)"); guard FileManager.default.createFile(atPath: t.path, contents: try JSONEncoder().encode(self), attributes: [.posixPermissions: 0o600]), rename(t.path, u.path) == 0 else { try? FileManager.default.removeItem(at: t); throw HubError("\(u.path) could not be written.") } }
}
