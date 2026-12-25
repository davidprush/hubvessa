// Keeps what was already read, up to a fixed size, so scrolling and typing never read a message twice.
import Foundation

/// Forgets what was used longest ago first. Safe to use from any thread.
public final class BoundedCache<Key: Hashable & Sendable, Value: Sendable>: @unchecked Sendable {
    public let limit: Int
    private struct Kept { var value: Value, cost: Int, used: Int }
    private var kept: [Key: Kept] = [:], total = 0, clock = 0
    private let lock = NSLock()
    public init(limit: Int) { self.limit = limit }
    public var cost: Int { lock.withLock { total } }
    public var count: Int { lock.withLock { kept.count } }
    public func value(_ k: Key, cost: (Value) -> Int, make: () -> Value) -> Value {
        lock.lock(); clock += 1
        if let v = kept[k]?.value { kept[k]!.used = clock; lock.unlock(); return v }
        lock.unlock()
        let v = make(), c = cost(v)
        guard c <= limit else { return v }
        lock.withLock {
            if let old = kept[k] { total -= old.cost }
            kept[k] = Kept(value: v, cost: c, used: clock); total += c
            while total > limit, let old = kept.min(by: { $0.value.used < $1.value.used }) { total -= old.value.cost; kept[old.key] = nil }
        }
        return v
    }
    public func clear() { lock.withLock { kept = [:]; total = 0 } }
}
/// One entry for each message and what it said.
public struct BodyKey: Hashable, Sendable {
    let id: String, hash: Int, length: Int
    public init(id: String, body: String) { self.id = id; hash = body.hashValue; length = body.utf8.count }
}
public enum MarkdownCache {
    /// Together with HighlightCache this stays within 8 MB.
    public static let limit = 5 << 20
    public static let shared = BoundedCache<BodyKey, MarkdownDocument>(limit: limit)
    public static func document(id: String, body: String) -> MarkdownDocument { shared.value(BodyKey(id: id, body: body), cost: \.cost) { Markdown.parse(body) } }
}
