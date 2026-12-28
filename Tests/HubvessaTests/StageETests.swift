// 2.0.0: the self-check, and a newcomer's first day with the real helper, real LaunchAgents under names of their own, and real HTTP.
import XCTest
@testable import HubvessaCore
@testable import HubvessaUI

final class FirstDayTests: NamedScratch {
    func testTheSelfCheckPassesAndLeavesNothing() async throws {
        let t = FileManager.default.temporaryDirectory, had = Set(try FileManager.default.contentsOfDirectory(atPath: t.path).filter { $0.hasPrefix("hubvessa-self-check") }), names = HubNames.current
        let s = await SelfCheck.hub(); XCTAssertEqual(s.filter { !$0.ok }.map { "\($0.name): \($0.proof)" }, []); XCTAssertEqual(s.count, 11); XCTAssertEqual(HubNames.current, names)
        XCTAssertTrue(Set(try FileManager.default.contentsOfDirectory(atPath: t.path).filter { $0.hasPrefix("hubvessa-self-check") }).isSubset(of: had)); XCTAssertTrue(SelfCheck.report([SetupStep("x", "y", false)]).hasSuffix("FAIL  1 of 1 checks"))
    }
    func testABuildThatRunsIsNoFault() { var g = HubGuard(swap: 0, disk: 100 << 30, builds: 1, models: [], limits: .init()); XCTAssertFalse(g.problems.isEmpty); XCTAssertTrue(g.isWell); g.swap = 3 << 30; XCTAssertFalse(g.isWell) }
    func testANewCopyKnowsNoPrivateNames() { let p = HubProfile(machine: "HubMachine", bot: "Strategist", key: "strategist"); if ProcessInfo.processInfo.environment["HUBVESSA_PROFILE"] == nil { XCTAssertEqual(HubProfile.packaged(), p) } }
    /// Set HUBVESSA_FIRST_DAY to a helper, such as the one inside a built app.
    func testTheFirstDayWithRealProcesses() async throws { do { try await firstDay() } catch let e as XCTSkip { throw e } catch { let t = "\(error)"; XCTFail(t) } }
    func firstDay() async throws {
        guard let h = ProcessInfo.processInfo.environment["HUBVESSA_FIRST_DAY"] else { throw XCTSkip("Set HUBVESSA_FIRST_DAY to a helper to run this.") }
        let agents = folder.appending(path: "agents"), ssh = folder.appending(path: "ssh"); var links: [HubLink] = []
        func helper(_ n: String) -> URL { base(n).appending(path: "bin/hubvessactl") }
        func env(_ n: String) -> [String] { ["/usr/bin/env", "HUBVESSA_STORE=\(base(n).path)/store", "HUBVESSA_AGENTS=\(agents.path)", "HUBVESSA_SSH=\(ssh.path)", helper(n).path] }
        func run(_ n: String, _ a: [String]) throws -> String { let r = try HubShell.start(now: env(n) + a, Data(), 60); guard r.code == 0 else { throw HubError(r.out + r.err) }; return r.out }
        func open(_ n: String) -> HubLink { let l = HubLink(commands: [env(n) + ["serve"]], place: n); links.append(l); return l }
        defer { for l in links { l.close() }; setenv("HUBVESSA_AGENTS", agents.path, 1); for n in ["a", "b"] { let s = HubServices(base(n)); s.stop(.connector); s.stop(.wake); XCTAssertFalse(s.isLoaded(.connector)); XCTAssertFalse(s.isLoaded(.wake)) }; unsetenv("HUBVESSA_AGENTS") }
        for n in ["a", "b"] { try FileManager.default.createDirectory(at: helper(n).deletingLastPathComponent(), withIntermediateDirectories: true); try FileManager.default.copyItem(at: URL(fileURLWithPath: h), to: helper(n)) }
        // The hub, on a port of its own, so one in use on this Mac is not in the way.
        _ = try run("a", ["setup", "--machine", "Hub One", "--coordinator", "Atlas", "--no-connector"]); var c = try XCTUnwrap(HubCard.read(base("a"))); c.port = 8791; try c.write(base("a")); XCTAssertFalse(c.shell)
        let a = open("a"); var on = BotAsk(.access); on.connector = true; var q = Request(.bots); q.bot = on; _ = try await a.call(q); q.bot = BotAsk(.list); let bots = try await a.call(q).bots; let atlas = try XCTUnwrap(bots?.roster?.coordinator); q.bot = BotAsk(.link, atlas.id); let text = try await a.call(q).bots?.text ?? ""
        let key = try XCTUnwrap(text.firstMatch(of: /hv_[A-Za-z0-9_-]+/)).output
        func tool(_ n: String, _ x: [String: Any]) async throws -> String {
            var r = URLRequest(url: URL(string: "http://127.0.0.1:8791/mcp")!); r.httpMethod = "POST"; r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization"); r.httpBody = Connector.out(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": n, "arguments": x] as [String: Any]]); var last: any Error = HubError("no answer")
            for _ in 0..<40 { do { let (d, u) = try await URLSession(configuration: .ephemeral).data(for: r); XCTAssertEqual((u as? HTTPURLResponse)?.statusCode, 200); return String(decoding: d, as: UTF8.self) } catch { last = error; try await Task.sleep(for: .milliseconds(250)) } }; throw last
        }
        // A message to the Coordinator and its answer, over the network interface that bots use.
        var m = Request(.send); m.message = Message(thread: "atlas", from: .owner, name: "Sam", body: "Hello Atlas"); let sent = try await a.call(m).message; let id = try XCTUnwrap(sent?.id); let box = try await tool("inbox", [:]); XCTAssertTrue(box.contains(id)); let ans = try await tool("send_message", ["text": "Hello Sam", "reply_to": id]); XCTAssertTrue(ans.contains("Stored"), ans)
        let rep = try await tool("report_bots", ["bots": [["name": "Atlas", "role": "coordinator"], ["name": "Forge", "role": "builder"]]]); XCTAssertTrue(rep.contains("2 bots reported"), rep); q.bot = BotAsk(.confirm); let r = try await a.call(q).bots?.roster; XCTAssertEqual(r?.waiting.count, 0); XCTAssertEqual(r?.bots.count, 2)
        let pr = try await tool("propose_project", ["name": "Site", "goal": "A page", "done": "It opens", "bot": "Forge"]); XCTAssertFalse(pr.contains("\"isError\":true"), pr); var b = Request(.board); b.board = BoardAsk(.agree, "Site"); _ = try await a.call(b); _ = try await tool("record_check", ["project": "Site", "check": "Opens", "proof": "HTTP 200", "passed": true]); b.board = BoardAsk(.finish, "Site"); let done = try await a.call(b).board; XCTAssertNotNil(done?.works.first?.finished)
        // To another hub and back. The helper of each runs as a process of its own.
        _ = try run("b", ["init"])
        for (x, y) in [("a", "b"), ("b", "a")] {
            // What a bot asked in between is part of the hub too, so each move is compared with the hub as it was right before.
            let was = try bytes(x), counts = try HubMoveDesk(base(x)).state().counts, p = open(x), o = open(y), j = try await HubMover(from: { p }, to: { o }, names: ("Hub \(x)", "Hub \(y)"), journal: folder.appending(path: "move.json")).move(); XCTAssertEqual(j.phase, .done); XCTAssertEqual(try bytes(y), was); XCTAssertEqual(try HubMoveDesk(base(y)).state().counts, counts)
            q.bot = BotAsk(.settle); _ = try? await p.call(q); _ = try await o.call(q); setenv("HUBVESSA_AGENTS", agents.path, 1); XCTAssertFalse(HubServices(base(x)).isLoaded(.connector), "nothing runs for the hub that moved"); XCTAssertTrue(HubServices(base(y)).isLoaded(.connector)); unsetenv("HUBVESSA_AGENTS")
            let again = try await tool("inbox", [:]); XCTAssertTrue(again.contains("Nothing new"), again); XCTAssertEqual(HubCard.read(base(x))?.state, .retired); XCTAssertThrowsError(try run(x, ["send", "atlas", "late"]))
        }
        setenv("HUBVESSA_AGENTS", agents.path, 1); let health = HubSetup(base("a")).check().filter { !$0.ok }.map { "\($0.name): \($0.proof)" }; XCTAssertEqual(health, []); print("FIRST DAY\n" + SelfCheck.report(HubSetup(base("a")).check()))
    }
}
