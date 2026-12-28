// What the store keeps, in the form both ends exchange.
import Foundation

/// The two people in every conversation.
public enum Side: Codable, Hashable, Sendable { case owner, bot
    public var other: Side { self == .owner ? .bot : .owner }
    /// How the store and the wire write it: owner, or the word this hub uses for its Coordinator.
    public var rawValue: String { self == .owner ? "owner" : HubNames.key }
    public init?(rawValue: String) { switch rawValue { case "owner": self = .owner; case HubNames.key: self = .bot; default: return nil } }
    /// Every message that is not the owner's is the bots' side, whatever word an earlier or another hub used for it.
    init(stored: String) { self = stored == "owner" ? .owner : .bot }
    public init(from d: Decoder) throws { self.init(stored: try d.singleValueContainer().decode(String.self)) }
    public func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(rawValue) }
}
/// How far a message has come.
public enum Delivery: String, Codable, Sendable, CaseIterable { case sent, stored, read, replied }

public struct Attachment: Codable, Equatable, Identifiable, Sendable {
    public var id, name: String, size: Int, sha256: String
    public init(id: String, name: String, size: Int, sha256: String) { self.id = id; self.name = name; self.size = size; self.sha256 = sha256 }
    public var kind: String { let e = (name as NSString).pathExtension.uppercased(); return e.isEmpty ? "FILE" : String(e.prefix(4)) }
}
public struct Message: Codable, Equatable, Identifiable, Sendable {
    public var id: String, seq = 0, thread: String, from: Side, name: String, body: String
    public var sent: Double, stored: Double?, read: Double?, replied: Double?
    public var replyTo: String?, decision = false, pinned = false, cites: [String] = [], files: [Attachment] = []
    /// Left out when there are none, and by helpers before 0.7.0.
    public var reactions: [Reaction]?
    /// What `replyTo` points at, in one line. The store fills it in.
    public var quote: Quote?
    /// From 2.0.0: which bot wrote it, when it was not the Coordinator, and what it asks.
    public var bot: String?, questions: [Question]?
    public init(id: String = UUID().uuidString, thread: String, from: Side, name: String, body: String, sent: Double = Date().timeIntervalSince1970, replyTo: String? = nil, decision: Bool = false, cites: [String] = [], files: [Attachment] = []) {
        self.id = id; self.thread = thread; self.from = from; self.name = name; self.body = body; self.sent = sent; self.replyTo = replyTo; self.decision = decision; self.cites = cites; self.files = files
    }
    public var delivery: Delivery { replied != nil ? .replied : read != nil ? .read : stored != nil ? .stored : .sent }
    public var preview: String { let t = body.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""; return t.isEmpty ? files.first?.name ?? "" : t }
}
public struct Conversation: Codable, Equatable, Identifiable, Sendable {
    public var id, title: String, total = 0, unread = 0
    /// The newest message from the other side, used to announce a reply once.
    public var newest: Message?
    public init(id: String, title: String, total: Int = 0, unread: Int = 0) { self.id = id; self.title = title; self.total = total; self.unread = unread }
}
public struct Snapshot: Codable, Equatable, Sendable {
    public var rev = 0, threads: [Conversation] = [], messages: [Message] = [], pinned: [Message] = []
    public init() {}
}
