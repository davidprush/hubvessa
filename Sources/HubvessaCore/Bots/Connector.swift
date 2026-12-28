// The first way in for bots: a small MCP server that can do hub work and nothing else. It listens on this Mac and on its Tailscale address, and every call needs a bot's own key.
import Foundation
@preconcurrency import Dispatch
import Network

public final class Connector: @unchecked Sendable {
    public static let port = 8737
    let base: URL, tools: HubTools
    private let queue = DispatchQueue(label: "hubvessa.connector"), work = DispatchQueue(label: "hubvessa.connector.work", attributes: .concurrent)
    private var listeners: [NWListener] = [], open = 0
    public init(_ base: URL) { self.base = base; tools = HubTools(base) }

    /// This Mac itself, then its Tailscale addresses. No other network is ever listened on.
    public static func places() -> [String] {
        if let p = drawn { return p }
        var out = ["127.0.0.1"], list: UnsafeMutablePointer<ifaddrs>?; guard getifaddrs(&list) == 0 else { return out }; defer { freeifaddrs(list) }; var i = list
        while let x = i { defer { i = x.pointee.ifa_next }; guard let a = x.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET) else { continue }
            let n = a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }; if isTailnet(n) { out.append([24, 16, 8, 0].map { String(n >> UInt32($0) & 255) }.joined(separator: ".")) } }
        return out
    }
    /// Set only while pictures are drawn, so no real address is in them.
    nonisolated(unsafe) static var drawn: [String]?
    /// The shared range of RFC 6598 (ten bits), which Tailscale gives out.
    static func isTailnet(_ n: UInt32) -> Bool { n >> 22 == 0x6440_0000 >> 22 }

    public func start(port p: Int? = nil, on hosts: [String]? = nil, ready: (@Sendable (Int) -> Void)? = nil) throws {
        let n = p ?? HubCard.read(base)?.port ?? Self.port; guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: n)) else { throw HubError("The port \(n) can't be used.") }
        for h in hosts ?? Self.places() {
            let c = NWParameters.tcp; c.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(h), port: port); c.allowLocalEndpointReuse = true; let l = try NWListener(using: c)
            l.newConnectionHandler = { [weak self] in self?.accept($0) }; l.stateUpdateHandler = { [weak l] s in if case .ready = s { ready?(Int(l?.port?.rawValue ?? 0)) }; if case .failed(let e) = s { FileHandle.standardError.write(Data("connector on \(h): \(e)\n".utf8)); if hosts == nil { exit(1) } } }
            l.start(queue: queue); listeners.append(l)
        }
    }
    public func stop() { for l in listeners { l.cancel() }; listeners = [] }
    private func accept(_ c: NWConnection) {
        guard open < 32 else { c.cancel(); return }; open += 1; let over = DispatchWorkItem { c.cancel() }; queue.asyncAfter(deadline: .now() + 30, execute: over)
        c.stateUpdateHandler = { [weak self] s in switch s { case .cancelled: over.cancel(); self?.open -= 1; case .failed: c.cancel(); default: break } }
        c.start(queue: queue); read(c, Data())
    }
    private func read(_ c: NWConnection, _ held: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] d, _, end, e in
            guard let self else { c.cancel(); return }; let all = held + (d ?? Data())
            switch Asked.parse(all) {
            case .whole(let q): work.async { let a = self.answer(q); c.send(content: a.data, completion: .contentProcessed { _ in c.cancel() }) }
            case .bad(let n): c.send(content: Answered(n).data, completion: .contentProcessed { _ in c.cancel() })
            case .more: if end || e != nil { c.cancel() } else { self.read(c, all) }
            }
        }
    }
    struct Asked: Equatable {
        var method: String, path: String, heads: [String: String], body: Data
        enum Got: Equatable { case whole(Asked), bad(Int), more }
        static func parse(_ d: Data) -> Got {
            guard let end = d.range(of: Data("\r\n\r\n".utf8)) else { return d.count > 16_384 ? .bad(431) : .more }
            guard let t = String(data: d[d.startIndex..<end.lowerBound], encoding: .utf8) else { return .bad(400) }; let l = t.components(separatedBy: "\r\n"), f = l[0].split(separator: " "); guard f.count == 3, f[2].hasPrefix("HTTP/1.") else { return .bad(400) }
            var h: [String: String] = [:]; for x in l.dropFirst() { guard let i = x.firstIndex(of: ":") else { return .bad(400) }; let k = x[..<i].lowercased(); guard h[k] == nil else { return .bad(400) }; h[k] = x[x.index(after: i)...].trimmingCharacters(in: .whitespaces) }
            guard h["transfer-encoding"] == nil else { return .bad(411) }; let n = h["content-length"].map { Int($0) ?? -1 } ?? 0; guard n >= 0 else { return .bad(400) }; guard n <= 2 << 20 else { return .bad(413) }
            let b = d[end.upperBound...]; guard b.count >= n else { return .more }; return .whole(Asked(method: String(f[0]), path: String(f[1].split(separator: "?").first ?? ""), heads: h, body: Data(b.prefix(n))))
        }
    }
    struct Answered { var status: Int, body = Data(); init(_ s: Int, _ b: Data = Data()) { status = s; body = b }
        var data: Data { let n = [200: "OK", 202: "Accepted", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found", 405: "Method Not Allowed", 411: "Length Required", 413: "Content Too Large", 431: "Request Header Fields Too Large"][status] ?? "Error"
            return Data("HTTP/1.1 \(status) \(n)\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\n\(status == 401 ? "WWW-Authenticate: Bearer\r\n" : "")\(status == 405 ? "Allow: POST\r\n" : "")Connection: close\r\n\r\n".utf8) + body }
    }
    /// The key is looked at before anything else, and a page in a browser is never answered.
    func answer(_ q: Asked) -> Answered {
        guard HubCard.read(base)?.connector == true else { return Answered(403) }; guard q.heads["origin"] == nil else { return Answered(403) }
        guard let a = q.heads["authorization"], a.lowercased().hasPrefix("bearer "), let who = BotLinks(base).holder(a.dropFirst(7).trimmingCharacters(in: .whitespaces)) else { return Answered(401) }
        guard q.path == "/mcp" else { return Answered(404) }; guard q.method == "POST" else { return Answered(405) }
        guard let j = try? JSONSerialization.jsonObject(with: q.body) else { return Answered(200, Self.out(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "That is not JSON."]])) }
        guard let r = j as? [String: Any], let m = r["method"] as? String else { return Answered(200, Self.out(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32600, "message": "That is not a request."]])) }
        guard let id = r["id"] else { return Answered(202) }
        func good(_ x: [String: Any]) -> Answered { Answered(200, Self.out(["jsonrpc": "2.0", "id": id, "result": x])) }
        let p = r["params"] as? [String: Any] ?? [:]
        switch m {
        case "initialize": let v = p["protocolVersion"] as? String ?? "", known = ["2025-06-18", "2025-03-26", "2024-11-05"]; return good(["protocolVersion": known.contains(v) ? v : known[0], "capabilities": ["tools": [String: Any]()], "serverInfo": ["name": "hubvessa", "version": HelperVersion.current], "instructions": "Work with the owner's Hubvessa hub: messages, bots, projects and checks. There is no shell here."])
        case "ping": return good([:])
        case "tools/list": return good(["tools": HubTools.list])
        case "tools/call":
            guard let n = p["name"] as? String, HubTools.names.contains(n) else { return Answered(200, Self.out(["jsonrpc": "2.0", "id": id, "error": ["code": -32602, "message": "There is no such tool."]])) }
            do { return good(["content": [["type": "text", "text": try tools.call(n, p["arguments"] as? [String: Any] ?? [:], as: who)]], "isError": false]) } catch { return good(["content": [["type": "text", "text": error.localizedDescription]], "isError": true]) }
        default: return Answered(200, Self.out(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "\(m) is not known here."]]))
        }
    }
    static func out(_ x: [String: Any]) -> Data { (try? JSONSerialization.data(withJSONObject: x, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data() }
}
