// 2.0.0: building a hub, what it checks, and moving it to another Mac and back.
import XCTest
@testable import HubvessaCore

/// Keeps the names in use as they were, whatever a check opens.
class NamedScratch: Scratch {
    private var names = HubNames.current
    override func setUpWithError() throws { try super.setUpWithError(); names = HubNames.current }
    override func tearDownWithError() throws { HubNames.current = names; try super.tearDownWithError() }
    func base(_ n: String) -> URL { folder.appending(path: n) }
    func service(_ n: String) throws -> Service { Service(try MessageStore(base(n).appending(path: "store")), wake: { .unknown }) }
    @discardableResult func makeHub(_ n: String, messages: Int = 0) throws -> MessageStore {
        _ = try HubSetup(base(n)).create(HubProfile(machine: "Hub \(n)", bot: "Atlas", key: "atlas")); let s = try MessageStore(base(n).appending(path: "store"))
        for i in 0..<messages { try s.add(Message(thread: "atlas", from: i % 2 == 0 ? .owner : .bot, name: i % 2 == 0 ? "Sam" : "Atlas", body: "Message \(i)")) }; return s
    }
    func bytes(_ n: String) throws -> [String: String] {
        var o: [String: String] = [:]; let r = base(n).resolvingSymlinksInPath().path
        for case let u as URL in FileManager.default.enumerator(at: base(n), includingPropertiesForKeys: nil)! where (try u.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true { let p = String(u.resolvingSymlinksInPath().path.dropFirst(r.count + 1)); if !p.hasPrefix("store/messages") && p != "store/bell" && !p.hasPrefix("backups") && !p.hasPrefix(".") && p != "hub.json" { o[p] = try Checksum.of(file: u) } }; return o
    }
}
final class HubSetupTests: NamedScratch {
    func testANewHubHasWhatItNeedsAndTheShellIsOff() throws {
        let s = try HubSetup(base("a")).create(HubProfile(machine: "Studio", bot: "Atlas", key: "atlas")); XCTAssertTrue(s.allSatisfy(\.ok)); let c = try XCTUnwrap(HubCard.read(base("a")))
        XCTAssertEqual(c.machine, "Studio"); XCTAssertTrue(c.connector); XCTAssertFalse(c.shell); XCTAssertEqual(c.generation, 1); XCTAssertNil(c.refusal())
        for p in ["hub/rules/rules.md", "hub/guides/coordinator.md", "hub/plans/daily", "hub/projects", "store/messages.sqlite"] { XCTAssertTrue(FileManager.default.fileExists(atPath: base("a").appending(path: p).path), p) }
        let r = try RosterFile(base("a")).read(); XCTAssertEqual(r.bots.map(\.name), ["Atlas"]); XCTAssertEqual(r.coordinator?.name, "Atlas")
        XCTAssertTrue(try String(contentsOf: base("a").appending(path: "hub/rules/rules.md"), encoding: .utf8).contains("24-hour soaks"))
        XCTAssertEqual(try MessageStore(base("a").appending(path: "store")).snapshot(for: .owner, thread: nil).threads.first?.title, "Atlas")
    }
    func testAHubFromBeforeKeepsEverythingAndItsShell() throws {
        let s = try MessageStore(base("a").appending(path: "store")); try s.add(message("kept")); let r = base("a").appending(path: "hub/rules/rules.md"); try FileManager.default.createDirectory(at: r.deletingLastPathComponent(), withIntermediateDirectories: true); try Data("mine".utf8).write(to: r)
        _ = try HubSetup(base("a")).create(); XCTAssertEqual(HubCard.read(base("a"))?.shell, true); XCTAssertEqual(try String(contentsOf: r, encoding: .utf8), "mine"); let was = try bytes("a")
        _ = try HubSetup(base("a")).create(); XCTAssertEqual(try bytes("a"), was); XCTAssertEqual(try s.snapshot(for: .owner, thread: HubNames.key).messages.map(\.body), ["kept"])
    }
    func testTheHealthPageMakesARoundTripAndLeavesNothing() throws {
        try makeHub("a", messages: 3); let was = try bytes("a"), c = HubSetup(base("a")).check(); XCTAssertEqual(c.first { $0.name == "Round trip" }?.ok, true); XCTAssertEqual(c.first { $0.name == "Message store" }?.proof, "3 messages, sound"); XCTAssertEqual(try bytes("a"), was)
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: base("a").path).contains { $0.hasPrefix(".check") })
    }
    func testGuardsSayWhatStandsInTheWay() {
        var g = HubGuard(swap: 1 << 30, disk: 50 << 30, builds: 0, models: [], limits: .init()); XCTAssertEqual(g.problems, []); g.swap = 2 << 30; XCTAssertEqual(g.problems.count, 1); g.disk = 1 << 30; g.builds = 1; g.models = ["ollama"]; XCTAssertEqual(g.problems.count, 4)
        XCTAssertEqual(HubGuard.read(folder, programs: ["swift-build", "zsh", "ollama"]).models, ["ollama"])
    }
    func testSoakRulesChangeOnlyWhereTheySaySoak() throws {
        let t = "| 72-hour soaks | Each app soaks for 72 hours |\nBackups are kept 72 hours.\nSoak: 72h\n172 hours of soak", n = HubTemplates.soaks(t); XCTAssertEqual(n, "| 24-hour soaks | Each app soaks for 24 hours |\nBackups are kept 72 hours.\nSoak: 24h\n172 hours of soak"); XCTAssertNil(HubTemplates.soaks(n!))
        try makeHub("a"); let u = base("a").appending(path: "hub/rules/rules.md"); try Data(t.utf8).write(to: u); XCTAssertTrue(HubTemplates.hasOldSoak(base("a"))); try HubTemplates.renewSoak(base("a")); XCTAssertEqual(try String(contentsOf: u, encoding: .utf8), n)
        XCTAssertEqual(try String(contentsOf: base("a").appending(path: "backups/rules-before-24-hour-soaks.md"), encoding: .utf8), t); fails("not say 72") { try HubTemplates.renewSoak(base("a")) }
    }
    func testShellKeysTouchOnlyTheirOwnLines() throws {
        try makeHub("a"); let ssh = folder.appending(path: "ssh"), f = ssh.appending(path: "authorized_keys"), k = "ssh-ed25519 " + (Data([0, 0, 0, 11]) + Data("ssh-ed25519".utf8) + Data([0, 0, 0, 32]) + Data(repeating: 7, count: 32)).base64EncodedString()
        try FileManager.default.createDirectory(at: ssh, withIntermediateDirectories: true); let mine = "# mine\nssh-ed25519 QUFBsomething sam@mac\nfrom=\"192.0.2.11\",command=\"/x\" ssh-rsa AAAA y\n"; try Data(mine.utf8).write(to: f)
        let a = ShellAccess(base("a"), ssh: ssh); try a.add("builder", k + " someone@somewhere"); XCTAssertEqual(try String(contentsOf: f, encoding: .utf8), mine, "off means off"); XCTAssertEqual(a.others, 1)
        var c = HubCard.read(base("a"))!; c.shell = true; try c.write(base("a")); try a.match(); XCTAssertEqual(try String(contentsOf: f, encoding: .utf8), mine + k + " hubvessa-bot:builder\n"); XCTAssertEqual(try String(contentsOf: ssh.appending(path: "authorized_keys.before-hubvessa"), encoding: .utf8), mine)
        c.shell = false; try c.write(base("a")); try a.match(); XCTAssertEqual(try String(contentsOf: f, encoding: .utf8), mine)
        for bad in ["", "command=\"x\" " + k, k + "\n" + k, "-----BEGIN OPENSSH PRIVATE KEY-----", "ssh-ed25519 QUFB"] { fails("not one public SSH key") { try a.add("builder", bad) } }; fails("letters and numbers") { try a.add("a b\nc", k) }
    }
    func testServicesOfAnotherFolderHaveNamesOfTheirOwn() throws {
        try makeHub("a"); let asked = Asked(), s = HubServices(base("a"), agents: folder.appending(path: "agents")) { a in asked.add(a); return (0, "") }; XCTAssertTrue(s.label(.wake).hasPrefix("com.hubvessa.webhook-wake.")); XCTAssertTrue(s.label(.connector).hasPrefix("com.hubvessa.connector."))
        XCTAssertFalse(try s.match().first { $0.name == "Hub connector" }!.ok); XCTAssertTrue(asked.all.isEmpty, "without a helper nothing is started")
        let h = base("a").appending(path: "bin/hubvessactl"); try FileManager.default.createDirectory(at: h.deletingLastPathComponent(), withIntermediateDirectories: true); try Data("#!/bin/sh\n".utf8).write(to: h); try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: h.path)
        try s.match(); let p = folder.appending(path: "agents/\(s.label(.connector)).plist"), d = try PropertyListSerialization.propertyList(from: Data(contentsOf: p), format: nil) as! [String: Any]; XCTAssertEqual(d["ProgramArguments"] as? [String], [h.path, "connector", "serve"]); XCTAssertEqual(d["KeepAlive"] as? Bool, true)
        var c = HubCard.read(base("a"))!; c.connector = false; try c.write(base("a")); try s.match(); XCTAssertFalse(FileManager.default.fileExists(atPath: p.path))
    }
    final class Asked: @unchecked Sendable { private let l = NSLock(); private var a: [[String]] = []; func add(_ x: [String]) { l.withLock { a.append(x) } }; var all: [[String]] { l.withLock { a } } }
}
/// A hub at the other end that can be cut off after some requests.
final class Cut: Hub, @unchecked Sendable {
    let open: () throws -> Service; private let l = NSLock(); private var left: Int?; private(set) var asked: [HubAsk.Step] = []; let losesAnswer: Bool; let alter: ((HubAsk) -> HubAsk)?
    init(after n: Int? = nil, losesAnswer: Bool = false, alter: ((HubAsk) -> HubAsk)? = nil, _ o: @escaping () throws -> Service) { left = n; open = o; self.losesAnswer = losesAnswer; self.alter = alter }
    func call(_ q: Request) async throws -> Reply {
        let gone = l.withLock { () -> Bool in if let n = left { if n <= 0 { return true }; left = n - 1 }; if let a = q.ask { asked.append(a.step) }; return false }; if gone { throw Unreachable("The other Mac is not answering.") }
        var q = q; if let a = q.ask, let alter { q.ask = alter(a) }; let r = try open().answer(q); if losesAnswer, l.withLock({ left == 0 }) { throw Unreachable("The connection closed.") }; if let e = r.error { throw HubError(e) }; return r
    }
}
final class HubMoveTests: NamedScratch {
    var journal: URL { folder.appending(path: "move.json") }
    func mover(_ a: Cut? = nil, _ b: Cut? = nil, back: Bool = false) -> HubMover {
        let (x, y) = back ? ("b", "a") : ("a", "b"), p = Cut { [unowned self] in try service(x) }, q = Cut { [unowned self] in try service(y) }; let from = a ?? p, to = b ?? q; return HubMover(from: { from }, to: { to }, names: ("Hub \(x)", "Hub \(y)"), journal: journal)
    }
    func live() -> [String] { ["a", "b"].filter { HubCard.read(base($0)).map { $0.state == .live && $0.refusal() == nil } ?? false } }
    func fill() throws -> (MessageStore, Message) {
        let s = try makeHub("a", messages: 40), f = folder.appending(path: "big.bin"); try Data((0..<1_300_000).map { UInt8(truncatingIfNeeded: $0 &* 17) }).write(to: f); let m = try s.add(Message(thread: "atlas", from: .owner, name: "Sam", body: "with a file", files: [try s.receive(file: f)])); try s.react(m.id, "👍", by: .bot, name: "Atlas"); try s.markRead(by: .bot, ids: [m.id])
        try Data("# Plan".utf8).write(to: base("a").appending(path: "hub/plans/daily/2026-01-31.md")); try Data().write(to: base("a").appending(path: "hub/projects/empty.md")); _ = try BotLinks(base("a")).make("Atlas"); return (s, m)
    }
    func testAHubMovesAndComesBackWithEveryChecksumMatching() async throws {
        let (s, m) = try fill(), was = try bytes("a"), counts = try HubMoveDesk(base("a")).state().counts, seen = Steps(); _ = try service("b")
        let j = try await mover().move { seen.add($0) }; XCTAssertEqual(j.phase, .done); XCTAssertEqual(live(), ["b"]); XCTAssertEqual(try bytes("b"), was); XCTAssertEqual(try HubMoveDesk(base("b")).state().counts, counts); XCTAssertEqual(Set(seen.all), Set(MoveProgress.Step.allCases))
        let c = try XCTUnwrap(HubCard.read(base("a"))); XCTAssertEqual(c.state, .retired); XCTAssertEqual(c.movedTo, "Hub b"); XCTAssertEqual(try XCTUnwrap(c.keepUntil) - Date().timeIntervalSince1970, 14 * 86_400, accuracy: 60)
        XCTAssertEqual(HubCard.read(base("b"))?.machine, "Hub b"); XCTAssertEqual(HubCard.read(base("b"))?.generation, 2); XCTAssertEqual(HubCard.read(base("b"))?.id, c.id)
        // The old hub refuses every change, also from a connection that was open, and still reads.
        fails("moved") { try s.add(self.message("late")) }; XCTAssertEqual(try s.find(m.id)?.body, "with a file"); fails("moved") { _ = try RosterFile(self.base("a")).confirm() }
        fails("kept until") { try HubMoveDesk(self.base("a")).removeRetired() }
        let n = try MessageStore(base("b").appending(path: "store")); XCTAssertEqual(try Checksum.of(file: n.path(try XCTUnwrap(n.find(m.id)?.files.first))), m.files[0].sha256); try n.add(Message(thread: "atlas", from: .owner, name: "Sam", body: "on the new hub"))
        // Back again: nothing is lost, and the hub is where it was.
        let now = try bytes("b"); let k = try await mover(back: true).move(); XCTAssertEqual(k.phase, .done); XCTAssertEqual(live(), ["a"]); XCTAssertEqual(try bytes("a"), now); XCTAssertEqual(HubCard.read(base("a"))?.generation, 3); XCTAssertEqual(HubCard.read(base("a"))?.machine, "Hub a")
        let e = try MessageStore(base("a").appending(path: "store")); XCTAssertEqual(try e.snapshot(for: .owner, thread: "atlas").messages.count, 42); try e.add(Message(thread: "atlas", from: .owner, name: "Sam", body: "writes again"))
    }
    func testGoingBackAtOnceWorksOnlyWhileNothingIsNew() async throws {
        _ = try fill(); let was = try bytes("a"); _ = try await mover().move(); let ok = try await mover().rollBack(); XCTAssertTrue(ok); XCTAssertEqual(live(), ["a"]); XCTAssertEqual(try bytes("a"), was); XCTAssertEqual(HubCard.read(base("a"))?.generation, 3); try MessageStore(base("a").appending(path: "store")).add(Message(thread: "atlas", from: .owner, name: "Sam", body: "after"))
        _ = try await mover().move(); try MessageStore(base("b").appending(path: "store")).add(Message(thread: "atlas", from: .owner, name: "Sam", body: "new")); let no = try await mover().rollBack(); XCTAssertFalse(no); XCTAssertEqual(live(), ["b"])
    }
    /// Cuts the line to either Mac after every number of requests there is, before and after the answer. One hub is always in use afterwards, with everything in it.
    func testAMoveCutAnywhereEndsWithOneHub() async throws {
        let (_, m) = try fill(); let first = folder.appending(path: "kept"); try FileManager.default.copyItem(at: base("a"), to: first); var ends: [MoveEnd: Int] = [:]
        for lost in [false, true] { for end in [0, 1] { var n = 0; while true {
            for x in ["a", "b"] { try? FileManager.default.removeItem(at: base(x)) }; try? FileManager.default.removeItem(at: journal); try FileManager.default.copyItem(at: first, to: base("a"))
            let c = Cut(after: n, losesAnswer: lost) { [unowned self] in try service(end == 0 ? "a" : "b") }
            do { _ = try await (end == 0 ? mover(c) : mover(nil, c)).move(); XCTAssertEqual(live(), ["b"]); break } catch { XCTAssertLessThanOrEqual(live().count, 1, "\(lost) \(end) \(n)") }
            let r = try await mover().recover(); ends[r == .nothing ? .oldHub : r, default: 0] += 1
            var l = live(); if l.isEmpty { var k = HubCard.read(base("a"))!; XCTAssertNotNil(k.pause?.until, "a pause without an end must not stay"); k.pause = nil; try k.write(base("a")); l = live() }
            XCTAssertEqual(l.count, 1, "\(lost) \(end) \(n) \(r)"); let s = try MessageStore(base(l[0]).appending(path: "store")); XCTAssertEqual(try s.snapshot(for: .owner, thread: "atlas").messages.count, 41); XCTAssertEqual(try Checksum.of(file: s.path(m.files[0])), m.files[0].sha256); try s.add(Message(thread: "atlas", from: .owner, name: "Sam", body: "works")); n += 1; if n > 200 { return XCTFail("never finished") }
        } } }
        XCTAssertGreaterThan(ends[.oldHub] ?? 0, 0); XCTAssertGreaterThan(ends[.newHub] ?? 0, 0)
    }
    func testABrokenByteOrANewMessageStopsTheMove() async throws {
        let (s, _) = try fill()
        let bad = Cut(alter: { a in var a = a; if a.step == .put, a.path?.hasPrefix("store/attachments") == true, var d = a.data, !d.isEmpty { d[d.startIndex] ^= 1; a.data = d }; return a }) { [unowned self] in try service("b") }
        do { _ = try await mover(nil, bad).move(); XCTFail() } catch { XCTAssertTrue(error.localizedDescription.contains("SHA-256"), "\(error)") }; XCTAssertEqual(live(), ["a"]); try s.add(message("still works"))
        let late = Cut(alter: { a in if a.step == .hold { try? Data("changed".utf8).write(to: self.base("a").appending(path: "hub/projects/empty.md")) }; return a }) { [unowned self] in try service("a") }
        do { _ = try await mover(late).move(); XCTFail() } catch { XCTAssertTrue(error.localizedDescription.contains("changed during the copy"), "\(error)") }; XCTAssertEqual(live(), ["a"]); XCTAssertFalse(FileManager.default.fileExists(atPath: journal.path))
    }
    func testWhatAMacWithAHubOfItsOwnSays() async throws {
        _ = try fill(); try makeHub("b", messages: 2); let was = try bytes("b"); do { _ = try await mover().move(); XCTFail() } catch { XCTAssertTrue(error.localizedDescription.contains("another hub"), "\(error)") }; XCTAssertEqual(live(), ["a", "b"]); XCTAssertEqual(try bytes("b"), was)
    }
    func testPathsThatLeaveTheHubAreRefused() throws {
        let c = HubCard(machine: "x"), d = HubMoveDesk(folder.appending(path: "c")); try FileManager.default.createDirectory(at: d.base, withIntermediateDirectories: true)
        for p in ["../x", "hub/../../x", "/etc/hosts", "bin/hubvessactl", "hub//x", ""] { let i = UUID().uuidString; var q = HubAsk(.prepare, i); q.plan = MovePlan(id: i, card: c, files: [MoveFile(path: p, size: 1, sha256: "x", changed: 0)], folders: [], counts: .init(), leftOut: [], made: 0); fails("not one of a hub") { _ = try d.answer(q) } }
        fails("no valid number") { _ = try d.answer(HubAsk(.discard, "../../x")) }
    }
    final class Steps: @unchecked Sendable { private let l = NSLock(); private var a: [MoveProgress.Step] = []; func add(_ p: MoveProgress) { l.withLock { a.append(p.step) } }; var all: [MoveProgress.Step] { l.withLock { a } } }
}
