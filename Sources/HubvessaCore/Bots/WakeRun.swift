// The wake bridge: tells the Coordinator's webhook about new messages from the owner. macOS starts it when a message comes in, and it ends when it is done.
import Foundation
import CryptoKit

public struct WakeRun: Sendable {
    let base: URL
    var now: @Sendable () -> Double = { Date().timeIntervalSince1970 }
    /// Sends one request and gives the answer's status. Checks give their own.
    var post: @Sendable (URLRequest) -> Result<Int, HubError> = WakeRun.send
    /// Waits between tries within one run.
    var waits: [Double] = [2, 10, 30]
    public init(_ base: URL) { self.base = base }
    public struct Payload: Codable, Sendable { public var source: String, id: String, thread: String, from: String, name: String, body: String, sent: Double, seq: Int, attachments: [Attachment], mentions: [String], reply_to: String? }
    public struct Outcome: Equatable, Sendable { public var sent = 0, failed = 0, waiting = 0, problem: String? }

    /// From now on. Messages that were there before the bridge was set up are left to the inbox.
    public func begin() throws {
        let s = try MessageStore(base.appending(path: "store"))
        try s.locked { try s.sql.together { for m in try s.unread(for: .bot) { try s.sql.run("INSERT OR IGNORE INTO wakes(message,delivery,done) VALUES(?,?,?)", [.text(m.id), .text("before"), .real(now())]) } } }
    }
    /// One run at a time. A second one that starts meanwhile leaves at once; the first looks again before it ends.
    public func run() throws -> Outcome {
        guard let c = WakeConfig.read(base) else { throw HubError("The wake bridge is not set up. Use Settings, Hub & Bots.") }; try HubCard.mayChange(base)
        let d = open(base.appending(path: ".wake-lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600); guard d >= 0 else { throw HubError("\(base.path) can't be written to.") }; defer { close(d) }
        guard flock(d, LOCK_EX | LOCK_NB) == 0 else { return Outcome() }
        let s = try MessageStore(base.appending(path: "store")); var all = Outcome(), tries = 0
        while true {
            let o = try once(s, c); all.sent += o.sent; all.failed = o.failed; all.waiting = o.waiting; all.problem = o.problem
            if o.sent > 0 { tries = 0; continue }; guard o.failed > 0, tries < waits.count else { return all }
            Thread.sleep(forTimeInterval: waits[tries]); tries += 1
        }
    }
    private func once(_ s: MessageStore, _ c: WakeConfig) throws -> Outcome {
        var o = Outcome(); let roster = (try? RosterFile(base).read())?.bots ?? []
        let hour = try s.locked { try s.sql.query("SELECT COUNT(*) FROM wakes WHERE delivery!='before' AND done>?", [.real(now() - 3600)]) { $0.int(0) }.first ?? 0 }; var left = max(0, c.perHour - hour)
        let done = Set(try s.locked { try s.sql.query("SELECT message FROM wakes WHERE done IS NOT NULL", []) { $0.text(0) } })
        for m in try s.unread(for: .bot) where !done.contains(m.id) {
            guard left > 0 else { o.waiting += 1; continue }
            // The number of a delivery stays the same when it is sent again, so the other end can tell a repeat.
            let id = try s.locked { try s.sql.query("SELECT delivery FROM wakes WHERE message=?", [.text(m.id)]) { $0.text(0) }.first } ?? UUID().uuidString
            let r = post(try Self.request(c, m, id, roster, at: now()))
            var bad: String?; switch r { case .success(let n): if !(200..<300).contains(n) { bad = "The webhook answered \(n)." }; case .failure(let e): bad = e.localizedDescription }
            try s.locked { try s.sql.run("INSERT INTO wakes(message,delivery,tries,done,problem) VALUES(?,?,1,?,?) ON CONFLICT(message) DO UPDATE SET tries=tries+1,done=excluded.done,problem=excluded.problem", [.text(m.id), .text(id), bad == nil ? .real(now()) : .null, .opt(bad)]) }
            if let bad { o.failed += 1; o.problem = bad; return o }; o.sent += 1; left -= 1
        }
        return o
    }
    /// A message with only files has a body too, so no receiver has to treat it specially.
    static func request(_ c: WakeConfig, _ m: Message, _ delivery: String, _ bots: [Bot], at t: Double) throws -> URLRequest {
        guard let u = URL(string: c.url) else { throw HubError("The webhook address can't be used.") }
        let text = m.body.trimmingCharacters(in: .whitespacesAndNewlines), body = text.isEmpty ? "(\(m.files.count) attachment\(m.files.count == 1 ? "" : "s"): \(m.files.map(\.name).joined(separator: ", ")))" : m.body
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let raw = try e.encode(Payload(source: c.source, id: m.id, thread: m.thread, from: m.from.rawValue, name: m.name, body: body, sent: m.sent, seq: m.seq, attachments: m.files, mentions: Mentions.of(m.body, bots).map(\.name), reply_to: m.replyTo)), at = String(Int(t))
        var q = URLRequest(url: u, timeoutInterval: 15); q.httpMethod = "POST"; q.httpBody = raw; q.setValue("application/json", forHTTPHeaderField: "Content-Type"); q.setValue(delivery, forHTTPHeaderField: "X-Hubvessa-Delivery")
        switch c.style {
        case .bearer: q.setValue("Bearer \(c.secret)", forHTTPHeaderField: "Authorization")
        case .hmac: q.setValue("t=\(at),v1=" + HMAC<SHA256>.authenticationCode(for: Data((at + ".").utf8) + raw, using: SymmetricKey(data: Data(c.secret.utf8))).map { String(format: "%02x", $0) }.joined(), forHTTPHeaderField: "X-Hubvessa-Signature")
        }
        return q
    }
    /// Redirects are not followed, so the key goes only to the address that was given.
    private final class Straight: NSObject, URLSessionTaskDelegate { func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest q: URLRequest, completionHandler h: @escaping (URLRequest?) -> Void) { h(nil) } }
    @Sendable static func send(_ q: URLRequest) -> Result<Int, HubError> {
        final class Got: @unchecked Sendable { var r: Result<Int, HubError> = .failure(HubError("The webhook gave no answer.")) }
        let g = Got(), done = DispatchSemaphore(value: 0), s = URLSession(configuration: .ephemeral, delegate: Straight(), delegateQueue: nil)
        s.dataTask(with: q) { _, a, e in if let h = a as? HTTPURLResponse { g.r = .success(h.statusCode) } else { g.r = .failure(HubError("The webhook can't be reached. \(e?.localizedDescription ?? "")")) }; done.signal() }.resume()
        done.wait(); s.finishTasksAndInvalidate(); return g.r
    }
}
