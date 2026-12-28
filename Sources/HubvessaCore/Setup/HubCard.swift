// hub.json: which hub this is, what it is called, and whether it is the live one. It sits beside the store.
import Foundation

public struct HubCard: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable { case live, staged, retired }
    /// What a build or a check has to leave free on this Mac.
    public struct Guards: Codable, Equatable, Sendable { public var swap = 2 << 30, disk = 10 << 30, builds = 1, jobs = 4; public init() {} }
    public var schema = 1, id: String, machine: String, made: Double
    /// Goes up at every move, so an old copy can never be taken for the hub in use.
    public var generation = 1, state = State.live
    public var movedTo: String?, keepUntil: Double?
    /// Set while a move copies this hub. A pause without an end lasts until the move is finished or undone.
    public struct Pause: Codable, Equatable, Sendable { public var move: String, until: Double? }
    public var pause: Pause?
    public var guards = Guards()
    /// The two ways in for bots. A new hub starts with the connector only.
    public var connector = true, shell = false
    /// Where the connector listens, when it is not the usual port.
    public var port: Int?
    public init(machine: String, id: String = UUID().uuidString, made: Double = Date().timeIntervalSince1970) { self.machine = machine; self.id = id; self.made = made }
    public static let file = "hub.json"
    public var usable: Bool { schema == 1 && !id.isEmpty }
    /// Why this hub takes no changes now, or nil.
    public func refusal(at t: Double = Date().timeIntervalSince1970) -> String? {
        switch state {
        case .staged: return "This hub is not in use yet."
        case .retired: return "This hub has moved\(movedTo.map { " to \($0)" } ?? ""). This copy is read-only."
        case .live: if let pause, pause.until.map({ t < $0 }) ?? true { return "The hub is being moved to another Mac. Try again in a moment." }; return nil
        }
    }
    /// Everything that changes the hub asks this first. A hub.json that can't be read stops changes instead of being ignored.
    public static func mayChange(_ base: URL) throws {
        let u = base.appending(path: file); guard FileManager.default.fileExists(atPath: u.path) else { return }
        guard let c = read(base) else { throw HubError("\(u.path) can't be read, so nothing was changed.") }
        if let no = c.refusal() { throw HubError(no) }
    }
    public static func read(_ base: URL) -> HubCard? { (try? Data(contentsOf: base.appending(path: file))).flatMap { try? JSONDecoder().decode(HubCard.self, from: $0) } }
    public func write(_ base: URL) throws {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; let u = base.appending(path: Self.file)
        do { try e.encode(self).write(to: u, options: .atomic); try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: u.path) } catch { throw HubError("\(u.path) could not be written. \(error.localizedDescription)") }
    }
}
