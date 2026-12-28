// 2.0.0: the bots of a hub, their keys, the connector, and the wake bridge.
import XCTest
import CryptoKit
@testable import HubvessaCore

/// A webhook secret for these tests only. It opens nothing.
private let madeUp = Array(repeating: "test", count: 5).joined()

final class RosterTests: NamedScratch {
    func testTheCoordinatorReportsAndTheOwnerDecides() throws {
        try makeHub("a"); let f = RosterFile(base("a")); var r = try f.report([Bot("Atlas", suggested: .coordinator, about: "Leads"), Bot("Forge", suggested: .builder, about: "Builds  apps\nand more"), Bot("Lens", suggested: .reviewer)], by: "Atlas")
        XCTAssertEqual(r.waiting.map(\.name), ["Forge", "Lens"]); XCTAssertEqual(r.bots[1].about, "Builds apps and more"); r = try f.setRole("forge", .ops); XCTAssertEqual(r.bots[1].role, .ops); r = try f.confirm(); XCTAssertEqual(r.bots.map(\.role), [.coordinator, .ops, .reviewer])
        // A later report never undoes what the owner chose, and says which bots are gone.
        r = try f.report([Bot("Atlas", suggested: .coordinator), Bot("Forge", suggested: .builder)], by: "Atlas"); XCTAssertEqual(r.bots[1].role, .ops); XCTAssertEqual(r.bots[2].missing, true); XCTAssertEqual(r.others.map(\.name), ["Forge"])
    }
    func testThereIsAlwaysOneCoordinator() throws {
        try makeHub("a"); let f = RosterFile(base("a")); fails("more than one") { _ = try f.report([Bot("Atlas", suggested: .coordinator), Bot("Two", suggested: .coordinator)], by: "x") }; fails("Atlas is the Coordinator") { _ = try f.report([Bot("Two", suggested: .coordinator)], by: "x") }; fails("same name") { _ = try f.report([Bot("Two"), Bot("two")], by: "x") }
        _ = try f.add("Forge", .builder); fails("A hub has one") { _ = try f.setRole("forge", .coordinator) }; fails("another Coordinator first") { _ = try f.setRole("atlas", .ops) }; fails("another Coordinator first") { _ = try f.forget("atlas") }; fails("on the list already") { _ = try f.add("forge", .ops) }
        var q = BotAsk(.role, "forge"); q.role = .coordinator; q.replace = true; let a = try BotDesk(base("a")).answer(q); XCTAssertEqual(a.roster?.coordinator?.name, "Forge"); XCTAssertEqual(a.roster?.bots.filter { $0.role == .coordinator }.count, 1)
        let t = try MessageStore(base("a").appending(path: "store")).snapshot(for: .owner, thread: nil).threads[0]; XCTAssertEqual(t.id, "atlas"); XCTAssertEqual(t.title, "Forge", "the first conversation goes to the new Coordinator")
    }
    func testPresenceNeverSaysMoreThanWasHeard() throws {
        var b = Bot("Forge"); XCTAssertEqual(b.presence(at: 1000), "not reported"); b.heard = 1000; XCTAssertEqual(b.presence(at: 1010), "now"); XCTAssertEqual(b.presence(at: 1600), "10 min ago"); XCTAssertEqual(b.presence(at: 1000 + 7200), "2 h ago"); b.doing = "tests"; b.until = 2000; XCTAssertEqual(b.presence(at: 1900), "working"); XCTAssertEqual(b.presence(at: 2100), "18 min ago")
    }
    func testABotListThatCannotBeReadIsNotReplaced() throws { try makeHub("a"); let u = base("a").appending(path: "bots/registry.json"); try Data("{broken".utf8).write(to: u); fails("can't be read") { _ = try RosterFile(self.base("a")).add("x", .ops) }; XCTAssertEqual(try String(contentsOf: u, encoding: .utf8), "{broken") }
    func testMentionsTakeTheLongestName() {
        let b = [Bot("Builder"), Bot("Builder Two"), Bot("Ann")]; XCTAssertEqual(Mentions.of("@builder two and @Ann, not sam@builder or @Annie", b).map(\.name), ["Builder Two", "Ann"]); XCTAssertEqual(Mentions.of("@Builder: go", b).map(\.name), ["Builder"]); XCTAssertEqual(Mentions.of("@", b), [])
    }
}
final class ConnectorTests: NamedScratch {
    func ask(_ c: Connector, _ key: String?, _ method: String, _ params: [String: Any] = [:], heads: [String: String] = [:], path: String = "/mcp", verb: String = "POST") -> (Int, [String: Any]) {
        var h = heads; if let key { h["authorization"] = "Bearer " + key }; let a = c.answer(.init(method: verb, path: path, heads: h, body: Connector.out(["jsonrpc": "2.0", "id": 1, "method": method, "params": params]))); return (a.status, (try? JSONSerialization.jsonObject(with: a.body)) as? [String: Any] ?? [:])
    }
    func tool(_ c: Connector, _ key: String, _ n: String, _ a: [String: Any] = [:]) -> (Bool, String) { let r = ask(c, key, "tools/call", ["name": n, "arguments": a]).1["result"] as? [String: Any] ?? [:]; return (r["isError"] as? Bool == false, ((r["content"] as? [[String: Any]])?.first?["text"] as? String) ?? "") }
    func testNothingIsAnsweredWithoutAKey() throws {
        try makeHub("a"); let c = Connector(base("a")), k = try BotLinks(base("a")).make("Atlas"); XCTAssertEqual(ask(c, nil, "initialize").0, 401); XCTAssertEqual(ask(c, "hv_wrong", "tools/list").0, 401); XCTAssertEqual(ask(c, k, "initialize").0, 200); XCTAssertEqual(ask(c, k, "initialize", heads: ["origin": "https://example.com"]).0, 403); XCTAssertEqual(ask(c, k, "x", path: "/").0, 404); XCTAssertEqual(ask(c, k, "x", verb: "GET").0, 405)
        XCTAssertFalse(try String(contentsOf: base("a").appending(path: "bots/links.json"), encoding: .utf8).contains(k), "the hub keeps no key"); let n = try BotLinks(base("a")).make("Atlas"); XCTAssertEqual(ask(c, k, "ping").0, 401); XCTAssertEqual(ask(c, n, "ping").0, 200); try BotLinks(base("a")).remove("Atlas"); XCTAssertEqual(ask(c, n, "ping").0, 401)
        let l = try BotLinks(base("a")).make("Atlas"); var h = HubCard.read(base("a"))!; h.connector = false; try h.write(base("a")); XCTAssertEqual(ask(c, l, "ping").0, 403)
    }
    func testAFirstDayWithTheCoordinator() throws {
        let s = try makeHub("a"), c = Connector(base("a")), k = try BotLinks(base("a")).make("Atlas"), init0 = ask(c, k, "initialize", ["protocolVersion": "2025-03-26"]).1["result"] as? [String: Any]; XCTAssertEqual(init0?["protocolVersion"] as? String, "2025-03-26")
        let all = (ask(c, k, "tools/list").1["result"] as? [String: Any])?["tools"] as? [[String: Any]] ?? []; XCTAssertEqual(all.count, 18); XCTAssertFalse(all.contains { ["shell", "run", "exec", "command", "write_file"].contains($0["name"] as! String) }); XCTAssertEqual(ask(c, k, "tools/call", ["name": "run_command"]).1["error"] != nil, true)
        XCTAssertTrue(tool(c, k, "report_bots", ["bots": [["name": "Atlas", "role": "coordinator", "about": "Leads"], ["name": "Forge", "role": "builder"]]]).1.contains("1 roles wait")); XCTAssertEqual(tool(c, k, "report_bots", ["bots": [["name": "x", "role": "king"]]]).0, false)
        let m = try s.add(Message(thread: "atlas", from: .owner, name: "Sam", body: "Hello @Forge")); XCTAssertTrue(tool(c, k, "inbox").1.contains(m.id)); XCTAssertNil(try s.find(m.id)?.read); XCTAssertTrue(tool(c, k, "send_message", ["text": "Hi", "reply_to": m.id, "questions": [["text": "Which one?", "options": [["label": "A"], ["label": "B", "detail": "better"]]]]]).0)
        let a = try XCTUnwrap(s.snapshot(for: .owner, thread: "atlas").messages.last); XCTAssertEqual(a.name, "Atlas"); XCTAssertNil(a.bot); XCTAssertEqual(a.questions?.first?.options.map(\.label), ["A", "B"]); XCTAssertNotNil(try s.find(m.id)?.replied); XCTAssertEqual(tool(c, k, "inbox").1, "Nothing new.")
        // A second bot speaks as itself, sees only what names it, and can't lead.
        let f = try BotLinks(base("a")).make("Forge"); XCTAssertTrue(tool(c, f, "inbox").1.contains("Hello @Forge")); XCTAssertFalse(tool(c, f, "mark_read", ["ids": [m.id]]).0); XCTAssertFalse(tool(c, f, "report_bots", ["bots": [["name": "Forge", "role": "coordinator"]]]).0); XCTAssertTrue(tool(c, f, "send_message", ["text": "Built"]).0)
        let b = try XCTUnwrap(s.snapshot(for: .owner, thread: "atlas").messages.last); XCTAssertEqual(b.bot, "forge"); XCTAssertEqual(b.name, "Forge"); XCTAssertTrue(tool(c, f, "set_activity", ["text": "testing", "minutes": 5]).0); XCTAssertEqual(try RosterFile(base("a")).read().bots.first { $0.id == "forge" }?.doing, "testing")
        let g = tool(c, k, "read_hub", ["path": "hub/guides/coordinator.md"]).1; XCTAssertTrue(g.contains("Guide for the Coordinator"), g); for p in ["../wake.json", "/etc/passwd", "guides/../../bots/links.json", "../bots/links.json"] { XCTAssertFalse(tool(c, k, "read_hub", ["path": p]).0, p) }
        XCTAssertTrue(tool(c, k, "hub_status").1.contains("Forge, role not confirmed"))
    }
    func testOverTheWireOnThisMacOnly() async throws {
        try makeHub("a"); let c = Connector(base("a")), k = try BotLinks(base("a")).make("Atlas"), up = expectation(description: "ready"), got = Port(); try c.start(port: 0, on: ["127.0.0.1"]) { got.n = $0; up.fulfill() }; defer { c.stop() }; await fulfillment(of: [up], timeout: 5)
        func post(_ key: String?, _ b: String) async throws -> (Int, String) { var q = URLRequest(url: URL(string: "http://127.0.0.1:\(got.n)/mcp")!); q.httpMethod = "POST"; q.httpBody = Data(b.utf8); q.setValue("application/json", forHTTPHeaderField: "Content-Type"); if let key { q.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }; let (d, r) = try await URLSession(configuration: .ephemeral).data(for: q); return ((r as! HTTPURLResponse).statusCode, String(decoding: d, as: UTF8.self)) }
        let a = try await post(k, #"{"jsonrpc":"2.0","id":7,"method":"tools/list"}"#); XCTAssertEqual(a.0, 200); XCTAssertTrue(a.1.contains("report_bots")); let b = try await post(nil, "{}"); XCTAssertEqual(b.0, 401); let n = try await post(k, #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#); XCTAssertEqual(n.0, 202); let j = try await post(k, "nonsense"); XCTAssertTrue(j.1.contains("-32700"))
        try await withThrowingTaskGroup(of: (Int, String).self) { g in for i in 0..<20 { g.addTask { try await post(k, #"{"jsonrpc":"2.0","id":\#(i),"method":"tools/call","params":{"name":"send_message","arguments":{"text":"m\#(i)"}}}"#) } }; for try await x in g { XCTAssertEqual(x.0, 200); XCTAssertTrue(x.1.contains("Stored"), x.1) } }; XCTAssertEqual(try MessageStore(base("a").appending(path: "store")).snapshot(for: .owner, thread: "atlas").messages.count, 20)
    }
    final class Port: @unchecked Sendable { var n = 0 }
    func testRequestsThatAreNotWhole() {
        func p(_ s: String) -> Connector.Asked.Got { Connector.Asked.parse(Data(s.utf8)) }; XCTAssertEqual(p("POST /mcp HTTP/1.1\r\nContent-Le"), .more); XCTAssertEqual(p("POST /mcp HTTP/1.1\r\nContent-Length: 5\r\n\r\nab"), .more); XCTAssertEqual(p("nonsense\r\n\r\n"), .bad(400)); XCTAssertEqual(p("POST / HTTP/1.1\r\nContent-Length: -1\r\n\r\n"), .bad(400)); XCTAssertEqual(p("POST / HTTP/1.1\r\nContent-Length: 99999999\r\n\r\n"), .bad(413)); XCTAssertEqual(p("POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n"), .bad(411)); XCTAssertEqual(p("POST / HTTP/1.1\r\nA: 1\r\na: 2\r\n\r\n"), .bad(400)); XCTAssertEqual(p(String(repeating: "x", count: 20_000)), .bad(431))
        XCTAssertTrue(Connector.isTailnet(0x6440_0001)); XCTAssertTrue(Connector.isTailnet(0x647F_FFFF)); XCTAssertFalse(Connector.isTailnet(0x6480_0000)); XCTAssertFalse(Connector.isTailnet(0xC0A8_0101)); XCTAssertEqual(Connector.places().first, "127.0.0.1")
    }
}
final class WakeRunTests: NamedScratch {
    final class Post: @unchecked Sendable { private let l = NSLock(); private var a: [URLRequest] = [], answers: [Int]; init(_ x: [Int] = []) { answers = x }; func take(_ q: URLRequest) -> Result<Int, HubError> { l.withLock { a.append(q); return .success(answers.isEmpty ? 200 : answers.removeFirst()) } }; var all: [URLRequest] { l.withLock { a } } }
    func run(_ p: Post, at t: Double? = nil) -> WakeRun { var r = WakeRun(base("a")); r.post = { p.take($0) }; r.waits = [0, 0]; if let t { r.now = { t } }; return r }
    func testEachMessageIsToldOnceAlsoWhenItHasOnlyFiles() throws {
        let s = try makeHub("a"); try s.add(Message(thread: "atlas", from: .owner, name: "Sam", body: "before")); try WakeConfig(url: "https://hooks.example/x", secret: madeUp).write(base("a")); try run(Post()).begin(); let p = Post(); XCTAssertEqual(try run(p).run(), .init()); XCTAssertEqual(p.all.count, 0)
        _ = try RosterFile(base("a")).add("Forge", .builder); let f = folder.appending(path: "a.png"); try Data("x".utf8).write(to: f); try s.add(Message(thread: "atlas", from: .owner, name: "Sam", body: "", files: [try s.receive(file: f)])); try s.add(Message(thread: "atlas", from: .owner, name: "Sam", body: "@Forge go")); try s.add(Message(thread: "atlas", from: .bot, name: "Atlas", body: "mine"))
        XCTAssertEqual(try run(p).run().sent, 2); XCTAssertEqual(try run(p).run().sent, 0); let a = try JSONDecoder().decode(WakeRun.Payload.self, from: p.all[0].httpBody!); XCTAssertEqual(a.body, "(1 attachment: a.png)"); XCTAssertEqual(a.attachments.first?.name, "a.png"); XCTAssertEqual(try JSONDecoder().decode(WakeRun.Payload.self, from: p.all[1].httpBody!).mentions, ["Forge"])
        let h = p.all[0].value(forHTTPHeaderField: "X-Hubvessa-Signature")!, t = h.split(separator: ",")[0].dropFirst(2), v = h.split(separator: "v1=")[1]; XCTAssertEqual(String(v), HMAC<SHA256>.authenticationCode(for: Data("\(t).".utf8) + p.all[0].httpBody!, using: SymmetricKey(data: Data(madeUp.utf8))).map { String(format: "%02x", $0) }.joined())
        XCTAssertTrue(FileManager.default.fileExists(atPath: base("a").appending(path: "store/bell").path)); XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: base("a").appending(path: "wake.json").path)[.posixPermissions] as? Int, 0o600)
    }
    func testAFailureIsTriedAgainWithTheSameNumberAndTheHourHasALimit() throws {
        let s = try makeHub("a"); var c = try WakeConfig(url: "https://hooks.example/x", secret: madeUp, style: .bearer); c.perHour = 3; try c.write(base("a")); try s.add(Message(thread: "atlas", from: .owner, name: "Sam", body: "one")); let p = Post([500, 500, 500, 200]); let r = try run(p, at: 1000).run(); XCTAssertEqual(r.failed, 1); XCTAssertEqual(r.problem, "The webhook answered 500."); XCTAssertEqual(try run(p, at: 1001).run().sent, 1)
        XCTAssertEqual(Set(p.all.map { $0.value(forHTTPHeaderField: "X-Hubvessa-Delivery") }).count, 1); XCTAssertEqual(p.all[0].value(forHTTPHeaderField: "Authorization"), "Bearer \(madeUp)"); XCTAssertNil(p.all[0].value(forHTTPHeaderField: "X-Hubvessa-Signature"))
        for i in 0..<4 { try s.add(Message(thread: "atlas", from: .owner, name: "Sam", body: "m\(i)")) }; let o = try run(p, at: 1100).run(); XCTAssertEqual(o.sent, 2); XCTAssertEqual(o.waiting, 2); XCTAssertEqual(try run(p, at: 5000).run().sent, 2)
    }
    func testOnlySafeAddressesAreKept() { for u in ["http://example.com/x", "ftp://x", "https://", "https://u:p@x.example", ""] { fails("https") { _ = try WakeConfig(url: u, secret: madeUp) } }; XCTAssertNoThrow(try WakeConfig(url: "http://127.0.0.1:9/x", secret: madeUp)); fails("not complete") { _ = try WakeConfig(url: "https://x.example", secret: "short") } }
    func testTheEarlierScriptIsTakenOver() throws {
        let s = try makeHub("a"), told = try s.add(Message(thread: "atlas", from: .owner, name: "Sam", body: "told")), f = folder.appending(path: "b.txt"); try Data("x".utf8).write(to: f); try s.add(Message(thread: "atlas", from: .owner, name: "Sam", body: "", files: [try s.receive(file: f)])); try FileManager.default.createDirectory(at: base("a").appending(path: "bin"), withIntermediateDirectories: true)
        try Data("WEBHOOK_URL = \"https://hooks.example/y\"\n  \"source\": \"old-name\",\n".utf8).write(to: base("a").appending(path: Wake.script)); try Data("\(madeUp)\n".utf8).write(to: base("a").appending(path: ".webhook-secret")); try JSONEncoder().encode([told.id]).write(to: base("a").appending(path: ".webhook-sent.json"))
        try WakeAdopt.take(base("a")); let c = try XCTUnwrap(WakeConfig.read(base("a"))); XCTAssertEqual(c.url, "https://hooks.example/y"); XCTAssertEqual(c.source, "old-name"); let p = Post(); XCTAssertEqual(try run(p).run().sent, 1, "the message with only a file, which the earlier script passed over"); XCTAssertTrue(FileManager.default.fileExists(atPath: base("a").appending(path: Wake.script).path))
    }
}
