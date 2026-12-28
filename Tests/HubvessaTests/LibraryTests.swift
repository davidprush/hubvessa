// Exporting the library: what is in it, the sums, tampering, the ZIP, older helpers, and the command. Everything is written to a scratch folder.
import XCTest
@testable import HubvessaCore

/// A hub that notes what was asked of it.
final class Listener: Hub, @unchecked Sendable {
    let inner: any Hub; private let l = NSLock(); private var _asked: [Request.Op] = []
    init(_ h: any Hub) { inner = h }
    var asked: [Request.Op] { l.withLock { _asked } }
    func call(_ q: Request) async throws -> Reply { l.withLock { _asked.append(q.op) }; return try await inner.call(q) }
}
/// What a helper before 1.0.0 answers: it knows no copy of the store and passes over kinds.
struct Before100: Hub {
    let inner: any Hub
    func call(_ q: Request) async throws -> Reply {
        if q.op == .library { throw HubError("\(HubNames.machine) did not understand the request. Update hubvessactl there.") }
        var q = q; q.kinds = nil; return try await inner.call(q)
    }
}
final class LibraryTests: Scratch {
    let fm = FileManager.default
    var out: URL { folder.appending(path: "out/Hubvessa Library") }
    func full() throws -> MessageStore {
        let s = try store(); try Demo.fill(s, day: Demo.day); try Demo.fillHub(folder)
        let pic = try RichDemo.file(0, "herb bed.png", in: s); try s.add(message("Picture and code\n\n```zsh\nls -la\n```", files: [pic])); return s
    }
    func tree(_ f: URL) throws -> [String: Data] { var d: [String: Data] = [:]; for p in try fm.subpathsOfDirectory(atPath: f.path) { if let x = fm.contents(atPath: f.appending(path: p).path) { d[p] = x } }; return d }
    func run(_ exe: String, _ a: [String], in f: URL) throws -> (Int32, String) { let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = a; p.currentDirectoryURL = f; p.standardOutput = o; p.standardError = o; try p.run(); let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return (p.terminationStatus, String(decoding: d, as: UTF8.self)) }
    func ctl(_ s: MessageStore, _ a: String...) throws -> String { try ShellCommands.run(a, store: { s }, input: { Data() }) }

    func testAnExportHoldsEverythingAndEveryFileIsListed() async throws {
        let s = try full(), before = try tree(folder.appending(path: "hub")), l = Listener(LocalHub(Service(s))), r = try await Library.export(LibraryOrder(to: out), over: l)
        XCTAssertTrue(r.check.ok); XCTAssertEqual(r.leftOut, []); XCTAssertEqual(r.folder, out.resolvingSymlinksInPath().path); XCTAssertNil(r.zip); XCTAssertNil(r.kept)
        let all = try tree(out), sums = try LibrarySums.read(String(decoding: XCTUnwrap(all[LibrarySums.name]), as: UTF8.self)); XCTAssertEqual(Set(sums.map(\.path)), Set(all.keys).subtracting([LibrarySums.name]), "every file but the list itself is listed"); XCTAssertEqual(r.check.files, sums.count); XCTAssertEqual(r.check.bytes, all.filter { $0.key != LibrarySums.name }.values.reduce(0) { $0 + $1.count })
        for x in sums { XCTAssertEqual(Checksum.of(try XCTUnwrap(all[x.path])), x.sha256, x.path) }
        let (code, said) = try run("/usr/bin/shasum", ["-a", "256", "-c", LibrarySums.name], in: out); XCTAssertEqual(code, 0, said)
        for p in ["INDEX.md", "index.html", "manifest.json", "messages/\(HubNames.key).md", "messages/decisions.md", "messages/daily-plan.md", "messages/messages.json", "messages/messages.sqlite"] { XCTAssertNotNil(all[p], p) }
        for d in ["attachments/", "plans/", "roadmap/", "skills/"] { XCTAssertTrue(all.keys.contains { $0.hasPrefix(d) }, d) }
        let page = String(decoding: all["messages/\(HubNames.key).md"]!, as: UTF8.self); XCTAssertTrue(page.contains("ls -la")); XCTAssertTrue(page.contains("../attachments/"), "attachments are linked beside it")
        let html = String(decoding: all["index.html"]!, as: UTF8.self); XCTAssertFalse(html.contains("<script")); XCTAssertFalse(html.contains("http://")); XCTAssertFalse(html.contains("https://"), "nothing is fetched from anywhere")
        let kept = try JSONDecoder().decode([Message].self, from: all["messages/messages.json"]!); XCTAssertEqual(kept.count, r.messages); XCTAssertEqual(r.messages, try s.snapshot(for: .owner, thread: nil).threads.reduce(0) { $0 + $1.total })
        let copy = folder.appending(path: "copy"); try fm.createDirectory(at: copy, withIntermediateDirectories: true); try all["messages/messages.sqlite"]!.write(to: copy.appending(path: "messages.sqlite")); XCTAssertEqual(try MessageStore(copy).snapshot(for: .owner, thread: HubNames.key).messages.map(\.body), try s.snapshot(for: .owner, thread: HubNames.key).messages.map(\.body), "the copy opens by itself")
        XCTAssertEqual(try tree(folder.appending(path: "hub")), before, "the hub is only read"); XCTAssertTrue(Set(l.asked).isSubset(of: [.sync, .list, .look, .get, .piece, .library]), "\(Set(l.asked))"); XCTAssertEqual(try fm.contentsOfDirectory(atPath: s.folder.appending(path: "incoming").path), [], "the copy is gone once read")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: out.deletingLastPathComponent().path), ["Hubvessa Library"], "nothing unfinished stays")
    }
    func testOnlyTheChosenPartsAreThere() async throws {
        let s = try full(), h = LocalHub(Service(s))
        for (parts, has, not) in [([.messages], ["messages/\(HubNames.key).md"], ["messages/messages.json", "attachments", "plans"]), ([.metadata], ["messages/messages.json", "messages/messages.sqlite"], ["messages/\(HubNames.key).md"]), ([.plans], ["plans"], ["messages", "roadmap"]), ([.attachments], ["attachments"], ["messages"]), ([.skills, .roadmap], ["skills", "roadmap"], ["plans", "attachments"])] as [(Set<LibraryPart>, [String], [String])] {
            let r = try await Library.export(LibraryOrder(to: out, parts: parts), over: h); XCTAssertTrue(r.check.ok)
            for p in has { XCTAssertTrue(fm.fileExists(atPath: out.appending(path: p).path), "\(parts) \(p)") }; for p in not { XCTAssertFalse(fm.fileExists(atPath: out.appending(path: p).path), "\(parts) \(p)") }
        }
        do { _ = try await Library.export(LibraryOrder(to: out, parts: []), over: h); XCTFail() } catch { XCTAssertTrue(error.localizedDescription.contains("at least one")) }
        XCTAssertEqual(try LibraryPart.list("messages, Plans"), [.messages, .plans]); fails("no part called") { _ = try LibraryPart.list("messages,secrets") }
    }
    func testTamperingIsFoundByName() async throws {
        _ = try await Library.export(LibraryOrder(to: out), over: LocalHub(Service(try full()))); XCTAssertTrue(try LibrarySums.check(out).ok)
        let f = out.appending(path: "messages/\(HubNames.key).md"), was = try Data(contentsOf: f); var d = was; d[d.count / 2] ^= 1; try d.write(to: f)
        var c = try LibrarySums.check(out); XCTAssertEqual(c.changed, ["messages/\(HubNames.key).md"]); XCTAssertFalse(c.ok); XCTAssertTrue(c.line.contains("1 changed")); XCTAssertEqual(c.groups.first { $0.name == "messages/\(HubNames.key).md" }?.ok, false)
        try was.write(to: f); try fm.removeItem(at: out.appending(path: "INDEX.md")); try Data("x".utf8).write(to: out.appending(path: "plans/new.md")); c = try LibrarySums.check(out); XCTAssertEqual(c.missing, ["INDEX.md"]); XCTAssertEqual(c.extra, ["plans/new.md"]); XCTAssertEqual(c.changed, [])
        // A link with the right content is still a change.
        try fm.moveItem(at: f, to: folder.appending(path: "elsewhere.md")); try fm.createSymbolicLink(at: f, withDestinationURL: folder.appending(path: "elsewhere.md")); XCTAssertEqual(try LibrarySums.check(out).changed, ["messages/\(HubNames.key).md"])
        fails("not a file and its SHA-256") { _ = try LibrarySums.read(String(repeating: "a", count: 64) + "  ../../etc/hosts") }; fails("no export to check") { _ = try LibrarySums.check(self.folder) }
    }
    func testAnEarlierExportIsReplacedOnlyWhenItIsUntouched() async throws {
        let s = try full(), h = LocalHub(Service(s)); _ = try await Library.export(LibraryOrder(to: out), over: h)
        try s.add(message("One more")); let r = try await Library.export(LibraryOrder(to: out), over: h); XCTAssertNil(r.kept); XCTAssertTrue(try String(contentsOf: out.appending(path: "messages/\(HubNames.key).md"), encoding: .utf8).contains("One more")); XCTAssertEqual(try fm.contentsOfDirectory(atPath: out.deletingLastPathComponent().path).count, 1)
        try Data("my note".utf8).write(to: out.appending(path: "note.md")); let k = try await Library.export(LibraryOrder(to: out), over: h), aside = try XCTUnwrap(k.kept); XCTAssertEqual(try String(contentsOf: URL(fileURLWithPath: aside).appending(path: "note.md"), encoding: .utf8), "my note"); XCTAssertTrue(try LibrarySums.check(out).ok)
        let mine = folder.appending(path: "mine"); try fm.createDirectory(at: mine, withIntermediateDirectories: true); try Data("mine".utf8).write(to: mine.appending(path: "a.txt"))
        do { _ = try await Library.export(LibraryOrder(to: mine), over: h); XCTFail() } catch { XCTAssertTrue(error.localizedDescription.contains("holds other files")) }; XCTAssertEqual(try fm.contentsOfDirectory(atPath: mine.path), ["a.txt"])
    }
    func testAFailedOrStoppedExportLeavesTheEarlierOne() async throws {
        struct Dies: Hub { let inner: any Hub; func call(_ q: Request) async throws -> Reply { if q.op == .piece { throw Unreachable("gone") }; return try await inner.call(q) } }
        let s = try full(); _ = try await Library.export(LibraryOrder(to: out), over: LocalHub(Service(s))); let was = try tree(out)
        do { _ = try await Library.export(LibraryOrder(to: out), over: Dies(inner: LocalHub(Service(s)))); XCTFail() } catch { XCTAssertTrue(error is Unreachable) }
        let o = out, t = Task { try await Library.export(LibraryOrder(to: o), over: LocalHub(Service(s))) }; t.cancel(); do { _ = try await t.value; XCTFail() } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        XCTAssertEqual(try tree(out), was); XCTAssertEqual(try fm.contentsOfDirectory(atPath: out.deletingLastPathComponent().path), ["Hubvessa Library"])
    }
    func testTheZipOpensToTheSameFiles() async throws {
        let s = try full(), r = try await Library.export(LibraryOrder(to: out, zip: true), over: LocalHub(Service(s))), z = URL(fileURLWithPath: try XCTUnwrap(r.zip)); XCTAssertEqual(z.lastPathComponent, "Hubvessa Library.zip"); XCTAssertEqual(try Checksum.of(file: z), r.zipSHA256)
        XCTAssertEqual(try run("/usr/bin/shasum", ["-a", "256", "-c", "Hubvessa Library.zip.sha256"], in: z.deletingLastPathComponent()).0, 0)
        let o = folder.appending(path: "opened"); XCTAssertEqual(try run("/usr/bin/unzip", ["-q", z.path, "-d", o.path], in: folder).0, 0); XCTAssertEqual(try tree(o.appending(path: "Hubvessa Library")), try tree(out))
        try Data("someone else's".utf8).write(to: z); _ = try await Library.export(LibraryOrder(to: out, zip: true), over: LocalHub(Service(s))); XCTAssertEqual(try fm.contentsOfDirectory(atPath: z.deletingLastPathComponent().path).filter { $0.contains("kept") && $0.hasSuffix(".zip") }.count, 1, "a ZIP that is not ours is put aside")
    }
    func testAPrivateKeyIsLeftOutAndSaid() async throws {
        let s = try full(), key = "-----BEGIN " + "OPENSSH PRIVATE KEY-----\n" + String(repeating: "Ab3/", count: 20) + "\n-----END"; try Data("notes\n\(key)".utf8).write(to: folder.appending(path: "hub/plans/pasted.md"))
        let r = try await Library.export(LibraryOrder(to: out), over: LocalHub(Service(s))); XCTAssertTrue(r.check.ok); XCTAssertEqual(r.leftOut.count, 1); XCTAssertTrue(r.leftOut[0].contains("pasted.md")); XCTAssertFalse(fm.fileExists(atPath: out.appending(path: "plans/pasted.md").path)); XCTAssertTrue(try String(contentsOf: out.appending(path: "INDEX.md"), encoding: .utf8).contains("pasted.md"))
    }
    func testAnOlderHelperStillGivesALibrary() async throws { let r = try await Library.export(LibraryOrder(to: out), over: Before100(inner: LocalHub(Service(try full())))); XCTAssertTrue(r.check.ok); XCTAssertEqual(r.leftOut.count, 1); XCTAssertTrue(r.leftOut[0].hasPrefix("messages.sqlite: ")); XCTAssertTrue(fm.fileExists(atPath: out.appending(path: "messages/messages.json").path)) }
    func testNamesThatWouldClashOrBreakOut() async throws {
        let s = try store(); func a(_ n: String) throws -> Attachment { let d = Data(n.utf8); return try s.receive(UUID().uuidString, name: n, offset: 0, data: d, sha256: Checksum.of(d))! }
        try s.add(message("Fence\n```\nnever closed", files: [try a("Same.txt"), try a("same.txt")])); try s.add(message("# After")); let r = try await Library.export(LibraryOrder(to: out, parts: [.messages, .attachments]), over: LocalHub(Service(s))); XCTAssertTrue(r.check.ok); XCTAssertEqual(try fm.contentsOfDirectory(atPath: out.appending(path: "attachments").path).count, 2)
        let t = try String(contentsOf: out.appending(path: "messages/\(HubNames.key).md"), encoding: .utf8); XCTAssertEqual(t.components(separatedBy: "```").count - 1, 2, "an open fence is closed before the next message")
    }

    // MARK: The command

    func testExportFromTheShell() throws {
        let s = try full(), o = out.path; let said = try ctl(s, "export", "--out", o, "--zip", "--verify"); XCTAssertTrue(said.contains("exported ")); XCTAssertTrue(said.contains("All ")); XCTAssertTrue(said.contains("sha256 ")); XCTAssertTrue(fm.fileExists(atPath: o + ".zip"))
        let none: () throws -> MessageStore = { XCTFail("checking needs no store"); throw HubError("no") }
        XCTAssertTrue(try ShellCommands.run(["export", "--verify", o], store: none, input: { Data() }).hasPrefix("All ")); let j = try JSONDecoder().decode(LibraryCheck.self, from: Data(try ctl(s, "export", "--verify", o, "--json").utf8)); XCTAssertTrue(j.ok)
        try Data("changed".utf8).write(to: URL(fileURLWithPath: o + "/INDEX.md")); fails("changed  INDEX.md") { _ = try ShellCommands.run(["export", "--verify", o], store: none, input: { Data() }) }
        let r = try JSONDecoder().decode(LibraryResult.self, from: Data(try ctl(s, "export", "--out", folder.appending(path: "two").path, "--include", "messages", "--json").utf8)); XCTAssertTrue(r.check.ok); XCTAssertFalse(fm.fileExists(atPath: folder.appending(path: "two/plans").path))
        fails("--out FOLDER") { _ = try self.ctl(s, "export") }; fails("no part called") { _ = try self.ctl(s, "export", "--out", o, "--include", "x") }
    }

    // MARK: Stores from before

    /// Every kind of older store, opened by this version: same rows, and exported whole.
    func testStoresFromBeforeAreKeptWholeAndExported() async throws {
        let s = try store(); for i in 0..<5 { try s.add(message("Old \(i)?", i % 2 == 0 ? .owner : .bot)) }; let was = try s.snapshot(for: .owner, thread: HubNames.key).messages.map(\.body)
        try s.sql.run("DROP TABLE reactions"); try s.sql.run("DROP TABLE activity"); try s.sql.run("DELETE FROM meta WHERE key='schema'")
        let again = try store(); XCTAssertEqual(try again.snapshot(for: .owner, thread: HubNames.key).messages.map(\.body), was); let r = try await Library.export(LibraryOrder(to: out), over: LocalHub(Service(again))); XCTAssertEqual(r.messages, 5); XCTAssertTrue(r.check.ok); XCTAssertEqual(try again.search("", kinds: [.questions]).count, 5)
    }
}
