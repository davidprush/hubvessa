// 0.5.3: a stopped helper leaves nothing behind, a last-instant swap is undone, and the file and the proposal's state change together.
import XCTest
@testable import HubvessaCore

final class Stage4CaveatTests: Scratch {
    let fm = FileManager.default
    func hub() throws -> (Service, ProposalStore) {
        let s = try store(); try Demo.fill(s, day: Demo.day); try Demo.fillHub(folder)
        return (Service(s, hub: HubFolder(folder)), ProposalStore(folder))
    }
    func file(_ p: String) -> URL { folder.appending(path: "hub/\(p)") }
    func data(_ p: String) throws -> Data { try Data(contentsOf: file(p)) }
    func names(_ p: String) throws -> [String] { try fm.contentsOfDirectory(atPath: folder.appending(path: p).path).sorted() }
    func isLink(_ p: String) -> Bool { (try? fm.destinationOfSymbolicLink(atPath: file(p).path)) != nil }
    func inode(_ p: String) throws -> UInt64? { try fm.attributesOfItem(atPath: file(p).path)[.systemFileNumber] as? UInt64 }
    func road(_ s: ProposalStore) throws -> String { try XCTUnwrap(s.targets().first { $0.path.hasPrefix("roadmap/") }).path }
    func note(_ s: ProposalStore, _ p: String) throws -> PlanProposal { try s.propose(path: p, kind: .add, before: "", after: "- A new note", why: "", from: "Sam") }
    func state(_ s: ProposalStore, _ p: PlanProposal) -> ProposalState? { s.all().first { $0.id == p.id }?.state }
    func approve(_ v: Service, _ p: PlanProposal) -> Reply { var q = Request(.approve); q.id = p.id; return v.answer(q) }
    /// A temporary file as a helper that is stopped while writing leaves it.
    @discardableResult func leftover(_ at: String, _ d: Data = Data("half a fi".utf8)) throws -> String { let dir = try SafeFiles.folder(folder, at.split(separator: "/").map(String.init)); defer { close(dir) }; let f = try NewFile(in: dir); try f.write(d); f.abandon(); return f.temp }
    func added(_ d: Data) -> Data { d + Data("- A new note\n".utf8) }

    // MARK: Temporary files left by a stopped helper

    func testTemporaryFilesLeftByAStoppedHelperAreRemoved() throws {
        let (v, s) = try hub(), p = try note(s, try road(s)), all = ["hub/roadmap", "hub/plans/daily", "proposals"], before = try all.map(names)
        func leave() throws { for f in all { try leftover(f) }; XCTAssertNotEqual(try all.map(names), before) }
        try leave(); XCTAssertNil(v.answer(Request(.plans)).error); XCTAssertEqual(try all.map(names), before, "looking at the plans")
        try leave(); _ = try ShellCommands.run(["status"], store: { try store() }); XCTAssertEqual(try all.map(names), before, "any helper command")
        try leave(); XCTAssertNil(approve(v, p).error); XCTAssertEqual(try all.map(names), before, "before a write")
        // A hub that never had a proposal is cleared up too, without making a proposals folder.
        try fm.removeItem(at: folder.appending(path: "proposals"))
        try leftover("hub/roadmap"); s.recover()
        XCTAssertEqual(try names("hub/roadmap"), before[0]); XCTAssertFalse(fm.fileExists(atPath: folder.appending(path: "proposals").path))
    }

    func testALinkUnderATemporaryNameIsNeitherFollowedNorRemoved() throws {
        let (v, _) = try hub(), rules = try data("rules/rules.md")
        let soft = "roadmap/\(SafeFiles.temp())", hard = "roadmap/\(SafeFiles.temp())", dir = "roadmap/\(SafeFiles.temp())"
        try fm.createSymbolicLink(atPath: file(soft).path, withDestinationPath: "../rules/rules.md")
        try fm.linkItem(at: file("rules/rules.md"), to: file(hard)); try fm.createDirectory(at: file(dir), withIntermediateDirectories: false)
        let others = ["roadmap/.hubvessa-notes.tmp", "roadmap/.other.tmp", "roadmap/x\(SafeFiles.temp())", "roadmap/\(SafeFiles.temp()).md"]
        for o in others { try Data("mine".utf8).write(to: file(o)) }
        XCTAssertNil(v.answer(Request(.plans)).error)
        XCTAssertTrue(isLink(soft)); XCTAssertEqual(try data("rules/rules.md"), rules); XCTAssertEqual(try inode(hard), try inode("rules/rules.md"))
        for o in others + [dir] { XCTAssertTrue(fm.fileExists(atPath: file(o).path), o) }
    }

    func testATemporaryFileStillInUseIsNotRemoved() throws {
        let (_, s) = try hub(), dir = try SafeFiles.folder(folder, ["hub", "roadmap"]); defer { close(dir) }
        var f: NewFile? = try NewFile(in: dir); let name = try XCTUnwrap(f).temp
        s.recover(); XCTAssertTrue(try names("hub/roadmap").contains(name))
        f = nil; XCTAssertFalse(try names("hub/roadmap").contains(name))
    }

    // MARK: The last check and the swap

    func testAFolderSwappedForALinkWhileApprovingIsRefused() throws {
        let (_, s) = try hub(), rules = try data("rules/rules.md")
        for p in [try road(s), try XCTUnwrap(s.targets().first { $0.path.hasPrefix("plans/") }).path] {
            let top = String(p.split(separator: "/")[0]), was = try data(p), away = folder.appending(path: "away"), list = try names("hub/\((p as NSString).deletingLastPathComponent)")
            for early in [true, false] {
                // The folder, or for a plan the one above it, now leads to a copy elsewhere.
                func swap() throws { try fm.moveItem(at: file(top), to: away); try fm.createSymbolicLink(at: file(top), withDestinationURL: away) }
                XCTAssertThrowsError(try s.replace(p, with: Data("changed".utf8), base: Checksum.of(was), beforeOpen: { if early { try swap() } }, beforeSwap: { if !early { try swap() } })) { XCTAssertTrue($0.localizedDescription.contains("was not written"), $0.localizedDescription) }
                XCTAssertTrue(isLink(top)); try fm.removeItem(at: file(top)); try fm.moveItem(at: away, to: file(top))
                XCTAssertEqual(try data(p), was); XCTAssertEqual(try names("hub/\((p as NSString).deletingLastPathComponent)"), list)
            }
        }
        XCTAssertEqual(try data("rules/rules.md"), rules)
    }

    func testAFileSwappedInTheLastInstantIsPutBack() throws {
        let (_, s) = try hub(), p = try road(s), was = try data(p), rules = try data("rules/rules.md"), list = try names("hub/roadmap")
        // Each change is made after the last check and before the exchange, where a check alone cannot see it.
        func swap(_ change: () throws -> Void) { fails("replaced or linked while it was being approved") { try s.replace(p, with: Data("changed\n".utf8), base: Checksum.of(was), inWindow: change) }; XCTAssertEqual(try data("rules/rules.md"), rules); XCTAssertEqual(try names("hub/roadmap"), list) }
        func putBack() throws { try fm.removeItem(at: file(p)); try was.write(to: file(p)) }
        swap { try fm.removeItem(at: file(p)); try fm.createSymbolicLink(atPath: file(p).path, withDestinationPath: "../rules/rules.md") }
        XCTAssertTrue(isLink(p)); try putBack()
        swap { try fm.removeItem(at: file(p)); try fm.linkItem(at: file("rules/rules.md"), to: file(p)) }
        XCTAssertEqual(try inode(p), try inode("rules/rules.md")); try putBack()
        swap { try fm.linkItem(at: file(p), to: folder.appending(path: "second-name")) }
        XCTAssertEqual(try data(p), was); try putBack()
        swap { try Data("a later edit\n".utf8).write(to: file(p), options: .atomic) }
        XCTAssertEqual(try data(p), Data("a later edit\n".utf8), "an edit saved in that instant is kept"); try putBack()
        try s.replace(p, with: Data("changed\n".utf8), base: Checksum.of(was)); XCTAssertEqual(try data(p), Data("changed\n".utf8)); XCTAssertEqual(try names("hub/roadmap"), list)
    }

    // MARK: The file and the proposal's state change together

    func testProposalsThatCannotBeWrittenStopTheApprovalBeforeTheFileChanges() throws {
        let (v, s) = try hub(), p = try road(s), was = try data(p), id = try inode(p), made = try note(s, p), list = try names("hub/roadmap"), dir = folder.appending(path: "proposals").path, kept = try names("proposals")
        try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir); defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir) }
        let e = approve(v, made).error; XCTAssertTrue(e?.contains("was not written and is unchanged") ?? false, e ?? "no error")
        XCTAssertEqual(try data(p), was); XCTAssertEqual(try inode(p), id, "not even swapped and put back"); XCTAssertEqual(state(s, made), .waiting)
        XCTAssertEqual(try names("hub/roadmap"), list); XCTAssertEqual(try names("proposals"), kept)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir)
        XCTAssertNil(approve(v, made).error); XCTAssertEqual(try data(p), added(was)); XCTAssertEqual(state(s, made), .approved)
    }

    func testAStateThatCannotBeSavedPutsTheFileBack() throws {
        let (v, s) = try hub(), p = try road(s), was = try data(p), list = try names("hub/roadmap"), json = folder.appending(path: "proposals/plan-proposals.json")
        try fm.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file(p).path); XCTAssertEqual(setxattr(file(p).path, "test.tag", "blue", 4, 0, 0), 0)
        let made = try note(s, p), id = try inode(p), kept = try names("proposals"), record = try Data(contentsOf: json)
        func same(_ e: String?) throws {
            XCTAssertTrue(e?.contains("was put back as it was") ?? false, e ?? "no error")
            XCTAssertEqual(Checksum.of(try data(p)), Checksum.of(was)); XCTAssertEqual(try inode(p), id, "the old file itself is back"); XCTAssertEqual(getxattr(file(p).path, "test.tag", nil, 0, 0, 0), 4)
            XCTAssertEqual(try fm.attributesOfItem(atPath: file(p).path)[.posixPermissions] as? Int, 0o640)
            XCTAssertEqual(try Data(contentsOf: json), record); XCTAssertEqual(state(s, made), .waiting)
            XCTAssertEqual(try names("hub/roadmap"), list); XCTAssertEqual(try names("proposals"), kept)
        }
        var written: Data?, said: String?
        do { try s.approving(made.id, at: 1) { written = try data(p); throw HubError("the test stops here") } } catch { said = error.localizedDescription }
        XCTAssertEqual(written, added(was), "the file had been written when the state failed"); try same(said)
        // And a real failure: the proposals file is locked, which only the last rename runs into.
        XCTAssertEqual(chflags(json.path, UInt32(UF_IMMUTABLE)), 0); defer { chflags(json.path, 0) }
        try same(approve(v, made).error)
        XCTAssertEqual(chflags(json.path, 0), 0); XCTAssertNil(approve(v, made).error); XCTAssertEqual(try data(p), added(was)); XCTAssertEqual(state(s, made), .approved)
    }

    func testPuttingBackNeverOverwritesALaterEdit() throws {
        let (_, s) = try hub(), p = try road(s), made = try note(s, p), later = Data("a later edit\n".utf8)
        fails("Not approved cleanly") { try s.approving(made.id, at: 1) { try later.write(to: file(p), options: .atomic); throw HubError("the test stops here") } }
        XCTAssertEqual(try data(p), later); XCTAssertEqual(state(s, made), .rejected)
    }

    func testAnApprovalStoppedPartWayIsSettledByTheNextRun() throws {
        let (v, s) = try hub(), p = try road(s), was = try data(p), made = try note(s, p), list = try names("hub/roadmap"), kept = try names("proposals")
        func stop(written: Bool) throws {
            let dir = try SafeFiles.folder(folder, ["proposals"]), road = try SafeFiles.folder(folder, ["hub", "roadmap"]); defer { close(dir); close(road) }
            let new = try NewFile(in: road), name = (p as NSString).lastPathComponent; try new.write(written ? added(was) : Data("half".utf8)); new.abandon()
            var n = ProposalStore.Approving(id: made.id, path: p, base: made.base, after: Checksum.of(added(was)), at: 7, temp: new.temp)
            if written { n.new = .init(try new.mark()); n.old = .init(try s.checkReal(p)); XCTAssertEqual(SafeFiles.swap(road, new.temp, name), 0) }
            try s.write(n, in: dir)
        }
        try stop(written: false); XCTAssertEqual(v.answer(Request(.plans)).proposals?.first { $0.id == made.id }?.state, .waiting)
        XCTAssertEqual(try data(p), was); XCTAssertEqual(try names("hub/roadmap"), list); XCTAssertEqual(try names("proposals"), kept)
        try stop(written: true); let q = v.answer(Request(.plans)).proposals?.first { $0.id == made.id }
        XCTAssertEqual(q?.state, .approved); XCTAssertEqual(q?.decided, 7); XCTAssertEqual(try data(p), added(was))
        XCTAssertEqual(try names("hub/roadmap"), list); XCTAssertEqual(try names("proposals"), kept)
    }

    func testHelpersWritingAtOnceKeepEveryProposal() throws {
        let (_, s) = try hub(), p = try road(s), n = s.all().count
        DispatchQueue.concurrentPerform(iterations: 12) { i in _ = try? ProposalStore(s.base).propose(path: p, kind: .add, before: "", after: "- note \(i)", why: "", from: "Sam") }
        XCTAssertEqual(s.all().count, n + 12)
    }
}
