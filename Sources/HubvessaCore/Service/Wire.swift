// What the app and HubMachine say to each other: one JSON object per line, each way.
import Foundation

public struct Request: Codable, Sendable {
    public enum Op: String, Codable, Sendable, CaseIterable { case hello, sync, send, put, get, read, flag, search, react
        /// The hub's read-only requests. None of them changes anything on HubMachine.
        case records, history, list, look, piece, find, telemetry
        /// Stage 4 planning. Listing and proposing never change the hub; only an approval writes, and only the roadmap or a plan.
        case plans, proposals, propose, approve, reject
        /// A whole copy of the message store for an export: without an id it is made, with one it is read. Helpers before 1.0.0 do not know it.
        case library
        /// From 2.0.0: moving the hub to another Mac and back, one checked step at a time.
        case hub
        /// From 2.0.0: the bot list with both ways in, and the projects with their checks and habits.
        case bots, board
        /// From 2.2.0: reminders stored in hub/reminders/.
        case reminders }
    public var op: Op
    public var rev: Int?, thread: String?, limit: Int?, through: Int?, text: String?
    public var edit: PlanProposal?, message: Message?, id: String?, name: String?, offset: Int?, data: Data?, sha256: String?, pinned: Bool?, decision: Bool?, path: String?, mark: String?
    /// For react: which one, and whether it should be there afterwards. Without `on` it is toggled.
    public var emoji: String?, on: Bool?
    /// For search: only messages of all these kinds. Helpers before 1.0.0 pass over it.
    public var kinds: [SearchKind]?
    /// For hub: which step, and what it needs.
    public var ask: HubAsk?, bot: BotAsk?, board: BoardAsk?
    public var reminder: ReminderAction?
    public init(_ op: Op) { self.op = op }
}
public struct Reply: Codable, Sendable {
    public var error: String?, app: String?, protocolVersion: Int?, host: String?
    public var rev: Int?, snapshot: Snapshot?, message: Message?, found: [Message]?, attachment: Attachment?, data: Data?, count: Int?
    public var proposals: [PlanProposal]?, targets: [HubFile]?, texts: [String: String]?, proposal: PlanProposal?, stage4: Bool?
    public var mark: String?, records: Records?, entries: [Entry]?, listing: Listing?, look: FileLook?, hits: FileHits?, telemetry: Telemetry?
    /// Whether the Coordinator is woken by new messages. Helpers before 0.6.0 leave it out, and one that is newer may say something else.
    public var wake: String?
    /// What the Coordinator is doing, by conversation, in every answer to sync. Helpers before 0.7.0 leave it out.
    public var activity: [String: Activity]?
    /// True when a search was narrowed to the kinds that were asked for. Helpers before 1.0.0 leave it out.
    public var narrowed: Bool?
    /// From 2.0.0: the helper's version and what the hub, its Coordinator and its first conversation are called.
    public var helper: String?, names: HubProfile?, hub: HubAnswer?, bots: BotAnswer?, board: Board?
    public var reminders: [Reminder]?
    /// The bots that work with this hub, in every answer to sync once there are some.
    public var roster: Roster?
    public init() {}
    public static let name = "hubvessa", version = 1
}
enum Wire {
    static func line<T: Encodable>(_ v: T) throws -> Data { let e = JSONEncoder(); e.outputFormatting = [.withoutEscapingSlashes]; return try e.encode(v) + Data([10]) }
    /// Writes everything, or says the other end is gone. Never raises SIGPIPE.
    static func write(_ d: Data, to fd: Int32) throws {
        _ = fcntl(fd, F_SETNOSIGPIPE, 1)
        try d.withUnsafeBytes { b in
            var at = 0
            while at < b.count { let n = Darwin.write(fd, b.baseAddress! + at, b.count - at); if n < 0 { if errno == EINTR { continue }; throw HubError("The connection closed.") }; at += n }
        }
    }
}
/// Reads whole lines from a pipe.
final class Lines {
    private let fd: Int32; private var held = Data()
    init(_ fd: Int32) { self.fd = fd }
    func next(most: Int = 256 << 20) throws -> Data? {
        var from = held.startIndex
        while true {
            if let i = held[from...].firstIndex(of: 10) { let l = Data(held[held.startIndex..<i]); held = Data(held[(i + 1)...]); return l }
            from = held.endIndex
            guard held.count < most else { throw HubError("The answer was too long.") }
            var b = [UInt8](repeating: 0, count: 1 << 16)
            let n = Darwin.read(fd, &b, b.count)
            if n < 0 { if errno == EINTR { continue }; return nil }
            if n == 0 { return nil }
            held.append(contentsOf: b[0..<n])
        }
    }
}
