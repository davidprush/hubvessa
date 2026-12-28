// 0.5.4: only the helper's own temporary files are ever removed, an edit from elsewhere during an approval ends in a clear state,
// a disk that cannot exchange files is refused, and another version of the helper is noticed.
import XCTest
@testable import HubvessaCore

final class Stage4RecoveryTests: Scratch {
    let fm = FileManager.default, later = Data("a later edit\n".utf8)
    func hub() throws -> (Service, ProposalStore, String, PlanProposal, Data) {
        let s = try store(); try Demo.fill(s, day: Demo.day); try Demo.fillHub(folder)
        let p = ProposalStore(folder), road = try XCTUnwrap(p.targets().first { $0.path.hasPrefix("roadmap/") }).path
        return (Service(s, hub: HubFolder(folder)), p, road, try note(p, road), try data(road))
    }
    func file(_ p: String) -> URL { folder.appending(path: "hub/\(p)") }
    func beside(_ p: String) -> URL { folder.appending(path: "proposals/\(p)") }
    var json: URL { beside("plan-proposals.json") }
    func data(_ p: String) throws -> Data { try Data(contentsOf: file(p)) }
    func names(_ p: String) throws -> [String] { try fm.contentsOfDirectory(atPath: folder.appending(path: p).path).sorted() }
    func note(_ s: ProposalStore, _ p: String) throws -> PlanProposal { try s.propose(path: p, kind: .add, before: "", after: "- A new note", why: "", from: "Sam") }
    func now(_ s: ProposalStore, _ p: PlanProposal) -> PlanProposal? { s.all().first { $0.id == p.id } }
    func answer(_ v: Service, _ op: Request.Op, _ p: PlanProposal) -> Reply { var q = Request(op); q.id = p.id; return v.answer(q) }
    func added(_ d: Data) -> Data { d + Data("- A new note\n".utf8) }
    func open(_ parts: String..., do f: (Int32) throws -> Void) throws { let d = try SafeFiles.folder(folder, parts); defer { close(d) }; try f(d) }

    /// The state on disk when a helper is killed right after its exchange. `before` runs in the instant before the exchange, and `undone` exchanges back.
    func killed(_ s: ProposalStore, _ made: PlanProposal, before: () throws -> Void = {}, undone: (() throws -> Void)? = nil) throws -> String {
        let was = try data(made.path), name = made.file; var temp = ""
        try open("hub", "roadmap") { road in
            let new = try NewFile(in: road); temp = new.temp; try new.write(added(was)); new.abandon()
            var n = ProposalStore.Approving(id: made.id, path: made.path, base: made.base, after: Checksum.of(added(was)), at: 7, temp: temp)
            n.new = .init(try new.mark()); n.old = .init(try s.checkReal(made.path))
            try open("proposals") { try s.write(n, in: $0) }
            try before(); XCTAssertEqual(SafeFiles.swap(road, temp, name), 0)
            if let undone { try undone(); XCTAssertEqual(SafeFiles.swap(road, temp, name), 0) }
        }
        return "roadmap/\(temp)"
    }

    // MARK: Only the helper's own files are removed

    func testAFileTheHelperDidNotMakeIsNeverSwept() throws {
        let (v, s, _, _, _) = try hub(); var keep: [String] = []
        try open("hub", "roadmap") { d in
            func other(_ tag: String?) throws { let n = SafeFiles.temp(), u = file("roadmap/\(n)"); try later.write(to: u); if let tag { XCTAssertEqual(setxattr(u.path, SafeFiles.tag, tag, tag.utf8.count, 0, 0), 0) }; keep.append(n) }
            try other(nil); try other("true"); try other(SafeFiles.temp() + " 1")
            // A copy that took the tag along, put under the very name the tag gives.
            let own = try NewFile(in: d); try own.write(later); own.abandon()
            let copy = file("roadmap/copy"); try fm.copyItem(at: file("roadmap/\(own.temp)"), to: copy); XCTAssertEqual(getxattr(copy.path, SafeFiles.tag, nil, 0, 0, 0) > 0, true)
            XCTAssertEqual(rename(copy.path, file("roadmap/\(own.temp)").path), 0); keep.append(own.temp)
            let gone = try NewFile(in: d); try gone.write(later); gone.abandon()
            for _ in 0..<2 { XCTAssertNil(v.answer(Request(.plans)).error); s.recover() }
            XCTAssertFalse(fm.fileExists(atPath: file("roadmap/\(gone.temp)").path), "the helper's own file is removed")
        }
        for k in keep { XCTAssertEqual(try data("roadmap/\(k)"), later) }
        XCTAssertEqual(s.notices().count, keep.count); XCTAssertTrue(try ShellCommands.run(["status"], store: { try store() }).contains("roadmap/\(keep[0]) was not made by this helper"))
    }

    func testAHelperKilledRightAfterAMismatchedSwapLosesNothing() throws {
        let (v, s, p, made, was) = try hub(), list = try names("hub/roadmap"), rules = try data("rules/rules.md")
        // A plain file, a symlink and a hard link, each put there in the instant before the exchange.
        for put in [{ [self] in try later.write(to: file(p), options: .atomic) },
                    { [self] in try fm.removeItem(at: file(p)); try fm.createSymbolicLink(atPath: file(p).path, withDestinationPath: "../rules/rules.md") },
                    { [self] in try fm.removeItem(at: file(p)); try fm.linkItem(at: file("rules/rules.md"), to: file(p)) }] {
            var other = stat(); let temp = try killed(s, made) { try put(); XCTAssertEqual(lstat(self.file(p).path, &other), 0) }
            var there = stat(); XCTAssertEqual(lstat(file(temp).path, &there), 0); XCTAssertEqual(there.st_ino, other.st_ino, "the other file is under the temporary name")
            XCTAssertNil(v.answer(Request(.plans)).error)
            XCTAssertEqual(lstat(file(p).path, &there), 0); XCTAssertEqual(there.st_ino, other.st_ino, "it is back in its place")
            XCTAssertEqual(try names("hub/roadmap"), list); XCTAssertEqual(now(s, made)?.state, .waiting); XCTAssertFalse(fm.fileExists(atPath: beside(ProposalStore.note).path))
            XCTAssertNotNil(answer(v, .approve, made).error); XCTAssertEqual(try data("rules/rules.md"), rules)
            try fm.removeItem(at: file(p)); try was.write(to: file(p))
        }
        XCTAssertNil(answer(v, .approve, made).error); XCTAssertEqual(try data(p), added(was))
    }

    func testAMismatchedFileIsKeptWhenTheTargetWasWrittenAgain() throws {
        let (_, s, p, made, _) = try hub(), last = Data("a third edit\n".utf8)
        let temp = try killed(s, made) { try self.later.write(to: self.file(p), options: .atomic) }; try last.write(to: file(p), options: .atomic)
        for _ in 0..<3 { s.recover() }
        XCTAssertEqual(try data(p), last); XCTAssertEqual(try data(temp), later, "never deleted"); XCTAssertEqual(now(s, made)?.state, .rejected)
        XCTAssertTrue(s.notices().contains { $0.contains(temp) })
    }

    func testAHelperKilledWhilePuttingBackKeepsTheLaterEdit() throws {
        let (_, s, p, made, _) = try hub(), list = try names("hub/roadmap")
        _ = try killed(s, made, undone: { try self.later.write(to: self.file(p), options: .atomic) })
        s.recover(); XCTAssertEqual(try data(p), later); XCTAssertEqual(try names("hub/roadmap"), list); XCTAssertEqual(now(s, made)?.state, .rejected)
    }

    func testAMismatchThatCannotBePutBackAtOnceIsPutBackByTheNextRun() throws {
        let (_, s, p, made, _) = try hub(), list = try names("hub/roadmap"); var calls = 0
        fails("the next run puts it back") { try s.approving(made.id, at: 1, swap: { d, a, b in
            calls += 1; if calls > 1 { return EIO }
            try? self.later.write(to: self.file(p), options: .atomic); return SafeFiles.swap(d, a, b)
        }) }
        XCTAssertEqual(try data(p), later, "already settled as the approval ended"); XCTAssertEqual(try names("hub/roadmap"), list); XCTAssertEqual(now(s, made)?.state, .waiting)
    }

    func testAHelperKilledBeforeTheTagIsSetLeavesNothing() throws {
        let (_, s, p, made, was) = try hub(), list = try names("hub/roadmap"), temp = SafeFiles.temp()
        try open("proposals") { try s.write(.init(id: made.id, path: p, base: made.base, after: "x", at: 7, temp: temp), in: $0) }
        let kept = try names("proposals").filter { $0 != ProposalStore.note }
        try Data().write(to: file("roadmap/\(temp)")); try Data().write(to: beside(SafeFiles.temp())); s.recover()
        XCTAssertEqual(try names("hub/roadmap"), list); XCTAssertEqual(try names("proposals"), kept);
        // Without a note that names it, even an empty file in the roadmap folder is somebody's.
        try Data().write(to: file("roadmap/\(temp)")); s.recover(); XCTAssertTrue(fm.fileExists(atPath: file("roadmap/\(temp)").path)); try fm.removeItem(at: file("roadmap/\(temp)")); XCTAssertEqual(try data(p), was); XCTAssertEqual(now(s, made)?.state, .waiting)
    }

    func testAnApprovedFileCarriesNoTag() throws {
        let (v, _, p, made, _) = try hub(); XCTAssertEqual(setxattr(file(p).path, "test.tag", "blue", 4, 0, 0), 0)
        XCTAssertNil(answer(v, .approve, made).error); XCTAssertEqual(getxattr(file(p).path, SafeFiles.tag, nil, 0, 0, 0), -1); XCTAssertEqual(getxattr(file(p).path, "test.tag", nil, 0, 0, 0), 4)
        XCTAssertEqual(getxattr(json.path, SafeFiles.tag, nil, 0, 0, 0), -1)
    }

    // MARK: An edit from elsewhere while the state cannot be saved

    func testAnEditDuringAFailedStateSaveClosesTheProposalOnceItCanBeSaved() throws {
        let (v, s, p, made, _) = try hub(), list = try names("hub/roadmap"); defer { chflags(json.path, 0) }
        fails("Not approved cleanly") { try s.approving(made.id, at: 1) { try self.later.write(to: self.file(p), options: .atomic); XCTAssertEqual(chflags(self.json.path, UInt32(UF_IMMUTABLE)), 0) } }
        XCTAssertEqual(try data(p), later); XCTAssertEqual(now(s, made)?.state, .waiting, "not saved yet"); XCTAssertTrue(fm.fileExists(atPath: beside(ProposalStore.note).path))
        // Until then it is shown closed, and nothing can be approved, rejected or proposed over it.
        let seen = v.answer(Request(.plans)).proposals?.first { $0.id == made.id }; XCTAssertEqual(seen?.state, .rejected); XCTAssertEqual(seen?.outcome, PlanProposal.conflict(made.file))
        for op in [Request.Op.approve, .reject] { XCTAssertTrue(answer(v, op, made).error?.contains("Not approved cleanly") ?? false) }
        fails("Not approved cleanly") { _ = try self.note(s, p) }; XCTAssertEqual(try data(p), later)
        XCTAssertEqual(chflags(json.path, 0), 0); s.recover()
        XCTAssertEqual(now(s, made)?.state, .rejected); XCTAssertEqual(now(s, made)?.outcome, PlanProposal.conflict(made.file)); XCTAssertEqual(try data(p), later)
        XCTAssertFalse(fm.fileExists(atPath: beside(ProposalStore.note).path)); XCTAssertEqual(try names("hub/roadmap"), list)
        XCTAssertEqual(answer(v, .approve, made).error, PlanProposal.conflict(made.file)); XCTAssertEqual(try data(p), later)
        let again = try note(s, p); XCTAssertNil(answer(v, .approve, again).error); XCTAssertEqual(try data(p), added(later))
    }

    func testAnEditInPlaceDuringAFailedStateSaveIsKept() throws {
        let (v, s, p, made, was) = try hub()
        fails("Not approved cleanly") { try s.approving(made.id, at: 1) { let h = try FileHandle(forWritingTo: self.file(p)); try h.seekToEnd(); try h.write(contentsOf: self.later); try h.close(); throw HubError("the test stops here") } }
        XCTAssertEqual(try data(p), added(was) + later); XCTAssertEqual(now(s, made)?.state, .rejected)
        XCTAssertNotNil(answer(v, .approve, made).error); XCTAssertEqual(try data(p), added(was) + later)
    }

    func testAnEditAfterAHelperWasKilledClosesTheProposal() throws {
        let (_, s, p, made, was) = try hub(), list = try names("hub/roadmap")
        _ = try killed(s, made); try later.write(to: file(p), options: .atomic); s.recover()
        XCTAssertEqual(try data(p), later); XCTAssertEqual(now(s, made)?.state, .rejected); XCTAssertEqual(try names("hub/roadmap"), list)
        // A note from 0.5.3, which does not say which files changed places, comes to the same.
        try was.write(to: file(p)); let two = try note(s, p); try later.write(to: file(p))
        try open("proposals") { try s.write(.init(id: two.id, path: p, base: two.base, after: "x", at: 7), in: $0) }
        s.recover(); XCTAssertEqual(try data(p), later); XCTAssertEqual(now(s, two)?.outcome, PlanProposal.conflict(two.file))
    }

    func testAnEditBeforeTheFileWasWrittenLeavesTheProposalWaiting() throws {
        let (_, s, p, made, _) = try hub(), list = try names("hub/roadmap"); var calls = 0
        fails("replaced or linked") { try s.approving(made.id, at: 1, swap: { d, a, b in calls += 1; if calls == 1 { try! self.later.write(to: self.file(p), options: .atomic) }; return SafeFiles.swap(d, a, b) }) }
        XCTAssertEqual(try data(p), later); XCTAssertEqual(now(s, made)?.state, .waiting, "nothing of it was ever written"); XCTAssertEqual(try names("hub/roadmap"), list)
    }

    func testAnEditRightAfterTheExchangeIsKept() throws {
        let (_, s, p, made, _) = try hub(), list = try names("hub/roadmap")
        var text = later
        let edit: SafeFiles.Swap = { d, a, b in let e = SafeFiles.swap(d, a, b); try! text.write(to: self.file(p), options: .atomic); return e }
        XCTAssertEqual(try s.approving(made.id, at: 1, swap: edit).state, .approved, "written, and edited afterwards"); XCTAssertEqual(try data(p), later); XCTAssertEqual(try names("hub/roadmap"), list)
        let two = try note(s, p); text = Data("another edit\n".utf8); fails("Not approved cleanly") { try s.approving(two.id, at: 1, beforeStatus: { throw HubError("the test stops here") }, swap: edit) }
        XCTAssertEqual(try data(p), text); XCTAssertEqual(now(s, two)?.state, .rejected); XCTAssertEqual(try names("hub/roadmap"), list)
    }

    // MARK: A disk that cannot exchange two files

    func testADiskThatCannotExchangeFilesIsRefusedAndNothingChanges() throws {
        let (v, s, p, made, was) = try hub(), list = try names("hub/roadmap"), kept = try names("proposals"); var a = stat(), b = stat(); lstat(file(p).path, &a)
        for code in [ENOTSUP, EOPNOTSUPP, EINVAL] {
            fails("was not written and is unchanged: the disk the hub is on cannot exchange") { try s.approving(made.id, at: 1, swap: { _, _, _ in code }) }
            lstat(file(p).path, &b); XCTAssertEqual(FileMark(a), FileMark(b)); XCTAssertEqual(try data(p), was); XCTAssertEqual(now(s, made)?.state, .waiting)
            XCTAssertEqual(try names("hub/roadmap"), list); XCTAssertEqual(try names("proposals"), kept)
        }
        XCTAssertNil(answer(v, .approve, made).error, "the same proposal can be approved on a disk that can")
    }

    // MARK: Another version of the helper

    func testAnEmptyHubStaysEmpty() throws {
        let s = try store(), v = Service(s, hub: HubFolder(folder)), p = ProposalStore(folder)
        for d in ["roadmap", "plans/daily", "rules", "skills", "history"] { try fm.createDirectory(at: file(d), withIntermediateDirectories: true) }
        let all = { try self.fm.subpathsOfDirectory(atPath: self.folder.appending(path: "hub").path).sorted() }, before = try all()
        let a = v.answer(Request(.plans)); XCTAssertNil(a.error); XCTAssertEqual(a.proposals, []); p.recover(); XCTAssertEqual(p.notices(), [])
        let t = try ShellCommands.run(["status"], store: { s }); XCTAssertTrue(t.contains("helper  \(HelperVersion.current), proposals format 2")); XCTAssertFalse(t.contains("notice"))
        XCTAssertEqual(try all(), before); XCTAssertFalse(fm.fileExists(atPath: folder.appending(path: "proposals").path))
    }

    func testProposalsFromANewerHelperAreNotChanged() throws {
        let (v, s, p, made, was) = try hub(), record = try Data(contentsOf: json)
        let temp = try open2(), kept = try names("proposals")
        for mark in ["{\"format\":3,\"helper\":\"9.0.0\"}", "3\n", "what"] {
            try Data(mark.utf8).write(to: beside(ProposalStore.format))
            for op in [Request.Op.approve, .reject] { XCTAssertTrue(answer(v, op, made).error?.contains("so nothing was changed. Update hubvessactl there.") ?? false) }
            fails("Update hubvessactl") { _ = try self.note(s, p) }; s.recover()
            XCTAssertEqual(try String(contentsOf: beside(ProposalStore.format), encoding: .utf8), mark); XCTAssertEqual(try Data(contentsOf: json), record); XCTAssertEqual(try data(p), was)
            XCTAssertTrue(fm.fileExists(atPath: file("roadmap/\(temp)").path), "its temporary files are its own business"); XCTAssertEqual(try names("proposals"), kept); XCTAssertEqual(s.notices().count, 1)
        }
        XCTAssertEqual(v.answer(Request(.plans)).proposals?.count, s.all().count, "they can still be read")
        try Data("2".utf8).write(to: beside(ProposalStore.format)); XCTAssertNil(answer(v, .approve, made).error)
    }
    private func open2() throws -> String { var t = ""; try open("hub", "roadmap") { let f = try NewFile(in: $0); f.abandon(); t = f.temp }; return t }

    func testAnOlderHelpersChangeIsSaidOnceBeforeTheNextChange() throws {
        let (v, s, p, made, was) = try hub(); XCTAssertEqual(s.notices(), [])
        // 0.5.3 and earlier write the file without knowing about the mark.
        func older() throws { var a = s.all(); a[0].why = "from an older helper \(UUID())"; try JSONEncoder().encode(a).write(to: json, options: .atomic) }
        try older(); let record = try Data(contentsOf: json)
        XCTAssertTrue(try ShellCommands.run(["status"], store: { try store() }).contains("notice  The proposals on \(HubNames.machine) were changed by an older hubvessactl")); s.recover(); XCTAssertEqual(s.notices().count, 1, "looking does not clear it")
        XCTAssertTrue(answer(v, .approve, made).error?.contains("Older helpers do not wait for this one, so use only one version. Nothing was changed.") ?? false)
        XCTAssertEqual(try data(p), was); XCTAssertEqual(try Data(contentsOf: json), record)
        XCTAssertNil(answer(v, .approve, made).error); XCTAssertEqual(try data(p), added(was)); XCTAssertEqual(s.notices(), [])
        // Finishing a stopped approval does not hide it.
        let two = try note(s, p); _ = try killed(s, two); try older(); s.recover(); XCTAssertEqual(now(s, two)?.state, .approved); XCTAssertEqual(s.notices().count, 1)
        // Proposals from before the mark are taken over without a word.
        try fm.removeItem(at: beside(ProposalStore.format)); XCTAssertEqual(s.notices(), []); _ = try note(s, p); XCTAssertTrue(fm.fileExists(atPath: beside(ProposalStore.format).path))
    }

    func testAnOlderHelpersChangeDuringAnApprovalIsNotWrittenOver() throws {
        let (_, s, p, made, was) = try hub(); var theirs = Data()
        fails("was put back as it was, because the approval could not be recorded: another helper changed") { try s.approving(made.id, at: 1) { var a = s.all(); a[0].why = "older"; theirs = try JSONEncoder().encode(a); try theirs.write(to: self.json, options: .atomic) } }
        XCTAssertEqual(try data(p), was); XCTAssertEqual(try Data(contentsOf: json), theirs); XCTAssertEqual(now(s, made)?.state, .waiting); XCTAssertEqual(s.notices().count, 1)
    }

    func testAProposalsFileThatCannotBeReadIsNotWrittenOver() throws {
        let (v, s, p, made, was) = try hub(), bad = Data("[{\"id\":".utf8); try bad.write(to: json)
        XCTAssertTrue(answer(v, .approve, made).error?.contains("cannot be read, so nothing was changed") ?? false); fails("cannot be read") { _ = try self.note(s, p) }
        XCTAssertEqual(try Data(contentsOf: json), bad); XCTAssertEqual(try data(p), was)
    }

    func testTheHelperVersionIsTheAppsVersion() throws {
        let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources/Info.plist")
        let d = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: u), format: nil) as? [String: Any]); XCTAssertEqual(d["CFBundleShortVersionString"] as? String, HelperVersion.current)
    }
}
