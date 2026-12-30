// Stage 4 follow-up: a symlink may not make a proposal reach outside the roadmap and the daily plans.
import XCTest
@testable import HubvessaCore
@testable import HubvessaUI

final class Stage4FixTests: Scratch {
    func hub() throws -> (HubFolder, Service, ProposalStore) {
        let s = try store(); try Demo.fill(s, day: Demo.day); try Demo.fillHub(folder)
        let h = HubFolder(folder); return (h, Service(s, hub: h), ProposalStore(folder))
    }
    func link(_ name: String, to dest: String) throws -> String {
        let p = "roadmap/\(name)", u = folder.appending(path: "hub/\(p)")
        try? FileManager.default.removeItem(at: u)
        try FileManager.default.createSymbolicLink(atPath: u.path, withDestinationPath: dest)
        return p
    }
    func rules() throws -> Data { try Data(contentsOf: folder.appending(path: "hub/rules/rules.md")) }
    func isLink(_ p: String) -> Bool { (try? FileManager.default.destinationOfSymbolicLink(atPath: folder.appending(path: "hub/\(p)").path)) != nil }

    func testASymlinkTargetIsRefusedWhenTheProposalIsMade() throws {
        let (h, v, s) = try hub()
        let rulesBefore = try rules()
        let p = try link("Linked-Roadmap-9.0.0.md", to: "../rules/rules.md")
        XCTAssertThrowsError(try s.propose(path: p, kind: .add, before: "", after: "- changed", why: "", from: "Sam"))
        var q = Request(.propose); q.edit = PlanProposal(path: p, kind: .add, before: "", after: "- changed", why: "", from: "Sam", made: 0, base: "")
        XCTAssertNotNil(v.answer(q).error)
        XCTAssertFalse(s.targets().contains { $0.path == p }, "a link is not offered as a target")
        XCTAssertFalse(v.answer(Request(.plans)).targets?.contains { $0.path == p } ?? false)
        XCTAssertEqual(try rules(), rulesBefore)
        XCTAssertTrue(isLink(p))
        XCTAssertFalse(s.all().contains { $0.path == p }, "no proposal was recorded")
        _ = h
        // A link to another roadmap is refused too: the real file is not the named one.
        let other = try XCTUnwrap(s.targets().first { $0.path.hasPrefix("roadmap/") }).path
        let p2 = try link("Copy-Roadmap-9.1.0.md", to: (other as NSString).lastPathComponent)
        XCTAssertThrowsError(try s.propose(path: p2, kind: .add, before: "", after: "- x", why: "", from: "Sam"))
        // A real roadmap still works.
        let real = try XCTUnwrap(s.targets().first { $0.path.hasPrefix("roadmap/") })
        XCTAssertNoThrow(try s.propose(path: real.path, kind: .add, before: "", after: "- A new note", why: "", from: "Sam"))
    }

    func testASymlinkMadeAfterTheProposalIsRefusedAtApproval() throws {
        let (h, v, s) = try hub()
        let road = try XCTUnwrap(s.targets().first { $0.path.hasPrefix("roadmap/") }).path
        let u = h.root.appending(path: road), original = try Data(contentsOf: u)
        let p = try s.propose(path: road, kind: .add, before: "", after: "- A new note", why: "", from: "Sam")
        // The proposal was made while it was a plain file; then the file is replaced by a link to the rules.
        try FileManager.default.removeItem(at: u)
        try FileManager.default.createSymbolicLink(atPath: u.path, withDestinationPath: "../rules/rules.md")
        let rulesBefore = try rules()
        var ok = Request(.approve); ok.id = p.id
        XCTAssertNotNil(v.answer(ok).error)
        XCTAssertEqual(try rules(), rulesBefore, "the rules file is unchanged")
        XCTAssertTrue(isLink(road), "the link was not replaced by a file")
        XCTAssertEqual(s.all().first { $0.id == p.id }?.state, .waiting)
        // Put the real file back: the proposal can be approved as before.
        try FileManager.default.removeItem(at: u); try original.write(to: u)
        XCTAssertNil(v.answer(ok).error)
        XCTAssertTrue(try String(contentsOf: u, encoding: .utf8).contains("- A new note"))
    }

    func testASymlinkedFolderIsRefused() throws {
        let (_, _, s) = try hub()
        let fm = FileManager.default, daily = folder.appending(path: "hub/plans/daily")
        let moved = folder.appending(path: "hub/rules")
        // plans/daily becomes a link to rules; a plan name inside it must not reach the rules.
        let copy = folder.appending(path: "daily-copy")
        try fm.moveItem(at: daily, to: copy)
        try fm.createSymbolicLink(at: daily, withDestinationURL: moved)
        try "# Rules copy".write(to: moved.appending(path: "2026-12-24.md"), atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try s.propose(path: "plans/daily/2026-12-24.md", kind: .add, before: "", after: "x", why: "", from: "Sam"))
        XCTAssertFalse(s.targets().contains { $0.path.hasPrefix("plans/") })
    }

    // MARK: 0.5.2: a failed write leaves the file as it was, and hard links are refused

    func road(_ s: ProposalStore) throws -> String { try XCTUnwrap(s.targets().first { $0.path.hasPrefix("roadmap/") }).path }
    func file(_ p: String) -> URL { folder.appending(path: "hub/\(p)") }
    func names(_ p: String) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: file(p).path).sorted() }
    func big(_ s: ProposalStore) throws -> (path: String, was: Data) {
        let p = try road(s), t = "# Roadmap\n" + (0..<590).map { "- [ ] Step \($0) of a long roadmap, with enough words in it to fill the line\n" }.joined()
        XCTAssertGreaterThan(t.utf8.count, 40_000); XCTAssertLessThan(t.utf8.count, 48 << 10)
        try Data(t.utf8).write(to: file(p)); return (p, Data(t.utf8))
    }

    func testAWriteThatStopsPartWayLeavesTheFileUnchanged() throws {
        let (_, v, s) = try hub(), (p, was) = try big(s)
        let made = try s.propose(path: p, kind: .add, before: "", after: "- A new note", why: "", from: "Sam"), listed = try names("roadmap")
        var ok = Request(.approve); ok.id = made.id
        // No file may grow past 32 KB, as when the disk fills up part way.
        var was32 = rlimit(); XCTAssertEqual(getrlimit(RLIMIT_FSIZE, &was32), 0)
        let old = signal(SIGXFSZ, SIG_IGN)
        var low = was32; low.rlim_cur = 32 << 10; XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &low), 0)
        let e = v.answer(ok).error
        XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &was32), 0); signal(SIGXFSZ, old)
        XCTAssertTrue(e?.contains("was not written and is unchanged") ?? false, e ?? "no error")
        XCTAssertEqual(try Data(contentsOf: file(p)), was)
        XCTAssertEqual(try names("roadmap"), listed, "the unfinished file is cleaned up")
        XCTAssertEqual(s.all().first { $0.id == made.id }?.state, .waiting)
        XCTAssertNil(v.answer(ok).error, "it can be approved once there is room")
        XCTAssertEqual(try Data(contentsOf: file(p)), was + Data("- A new note\n".utf8)); XCTAssertEqual(try names("roadmap"), listed)
    }

    func testAFolderThatCannotBeWrittenLeavesTheFileUnchanged() throws {
        let (_, v, s) = try hub(), (p, was) = try big(s), fm = FileManager.default
        let made = try s.propose(path: p, kind: .add, before: "", after: "- A new note", why: "", from: "Sam")
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: file("roadmap").path); defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file("roadmap").path) }
        var ok = Request(.approve); ok.id = made.id; XCTAssertNotNil(v.answer(ok).error)
        XCTAssertEqual(try Data(contentsOf: file(p)), was)
    }

    func testApprovingKeepsThePermissions() throws {
        let (_, _, s) = try hub(), p = try road(s), fm = FileManager.default
        try fm.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file(p).path)
        try s.approve(try s.propose(path: p, kind: .add, before: "", after: "- A new note", why: "", from: "Sam").id)
        XCTAssertEqual(try fm.attributesOfItem(atPath: file(p).path)[.posixPermissions] as? Int, 0o640)
    }

    func testALinkWaitingUnderTheTemporaryNameIsNotFollowed() throws {
        let (_, _, s) = try hub(), (p, was) = try big(s), rulesBefore = try rules()
        try FileManager.default.createSymbolicLink(atPath: file("roadmap/.planted.tmp").path, withDestinationPath: "../rules/rules.md")
        XCTAssertThrowsError(try s.replace(p, with: Data("changed\n".utf8), base: Checksum.of(was), temp: ".planted.tmp"))
        XCTAssertEqual(try rules(), rulesBefore); XCTAssertEqual(try Data(contentsOf: file(p)), was); XCTAssertTrue(isLink("roadmap/.planted.tmp"))
    }

    func testAHardLinkIsRefusedWhenTheProposalIsMade() throws {
        let (_, v, s) = try hub(), rulesBefore = try rules(), p = "roadmap/Linked-Roadmap-9.0.0.md"
        try FileManager.default.linkItem(at: file("rules/rules.md"), to: file(p))
        fails("hard link") { try s.propose(path: p, kind: .add, before: "", after: "- A new note", why: "", from: "Sam") }
        XCTAssertFalse(v.answer(Request(.plans)).targets?.contains { $0.path == p } ?? true, "a hard link is not offered as a target")
        XCTAssertFalse(s.all().contains { $0.path == p }); XCTAssertEqual(try rules(), rulesBefore)
    }

    func testAHardLinkMadeAfterTheProposalIsRefusedAtApproval() throws {
        let (_, v, s) = try hub(), p = try road(s), fm = FileManager.default
        // The rules hold the same text as the roadmap, so only the link can give it away, not the checksum.
        try fm.removeItem(at: file("rules/rules.md")); try fm.copyItem(at: file(p), to: file("rules/rules.md"))
        let rulesBefore = try rules(), made = try s.propose(path: p, kind: .add, before: "", after: "- A new note", why: "", from: "Sam")
        try fm.removeItem(at: file(p)); try fm.linkItem(at: file("rules/rules.md"), to: file(p))
        var ok = Request(.approve); ok.id = made.id
        let e = v.answer(ok).error; XCTAssertTrue(e?.contains("hard link") ?? false, e ?? "no error")
        XCTAssertEqual(try rules(), rulesBefore); XCTAssertEqual(try Data(contentsOf: file(p)), rulesBefore)
        XCTAssertEqual(s.all().first { $0.id == made.id }?.state, .waiting)
        // Once it is a file of its own again, it can be approved, and the rules still do not change.
        try fm.removeItem(at: file(p)); try rulesBefore.write(to: file(p))
        XCTAssertNil(v.answer(ok).error); XCTAssertEqual(try rules(), rulesBefore)
        XCTAssertTrue(try String(contentsOf: file(p), encoding: .utf8).contains("- A new note"))
    }

    func testAChangeWhileApprovingIsRefused() throws {
        let (_, _, s) = try hub(), (p, was) = try big(s), fm = FileManager.default, rulesBefore = try rules(), listed = try names("roadmap")
        func swap(_ change: () throws -> Void) { XCTAssertThrowsError(try s.replace(p, with: Data("changed\n".utf8), base: Checksum.of(was), beforeSwap: change)); XCTAssertEqual(try rules(), rulesBefore) }
        func putBack() throws { try fm.removeItem(at: file(p)); try was.write(to: file(p)) }
        swap { try fm.removeItem(at: file(p)); try fm.createSymbolicLink(atPath: file(p).path, withDestinationPath: "../rules/rules.md") }
        XCTAssertTrue(isLink(p), "the link is not replaced"); try putBack()
        swap { try fm.removeItem(at: file(p)); try fm.linkItem(at: file("rules/rules.md"), to: file(p)) }
        XCTAssertEqual(try Data(contentsOf: file(p)), rulesBefore); try putBack()
        swap { try fm.linkItem(at: file(p), to: folder.appending(path: "second-name")) }
        XCTAssertEqual(try Data(contentsOf: file(p)), was); try putBack()
        swap { try fm.removeItem(at: file(p)); try was.write(to: file(p)) }   // the same text, but another file
        XCTAssertEqual(try Data(contentsOf: file(p)), was); XCTAssertEqual(try names("roadmap"), listed)
    }
}

@MainActor extension WindowTests {
    func testTheFilesListScrollsToItsEndAtTheSmallestSize() async throws {
        let m = try await stage3(); m.openPlan(.planning); m.planningPick.page = .plans
        // Enough plans that the list is longer than the smallest window, whatever the demo holds.
        for d in 10..<24 { try "# Plan\n\n## Plan\n- [ ] a\n".write(to: folder.appending(path: "hub/plans/daily/2026-11-\(d).md"), atomically: true, encoding: .utf8) }
        await m.lookAtHub(now: true)
        let last = try XCTUnwrap(m.planTargets.last).name, size = try XCTUnwrap(Self.sizes.first { $0.0 == "smallest" }).1
        for (look, theme) in [(Preferences.Look.dark, "dark"), (.light, "light")] {
            m.setLook(look)
            let top = try textBoxes(try await picture(m, "files-scroll-\(theme)-smallest-top", size)).filter { $0.1.maxX < 249 * 1.5 }
            XCTAssertFalse(top.contains { $0.0.contains(last) }, "\(last) starts below the fold")
            var moved = false
            let r = try await picture(m, "files-scroll-\(theme)-smallest-bottom", size) { v in
                @MainActor func all(_ x: NSView) -> [NSScrollView] { ((x as? NSScrollView).map { [$0] } ?? []) + x.subviews.flatMap(all) }
                guard let side = all(v).first(where: { let f = $0.convert($0.bounds, to: v); return f.maxX <= 255 && f.height > 100 }), let doc = side.documentView else { return }
                let y = doc.isFlipped ? doc.bounds.height - side.contentView.bounds.height : 0
                side.contentView.scroll(to: CGPoint(x: side.contentView.bounds.minX, y: y)); side.reflectScrolledClipView(side.contentView); moved = y > 0
            }
            XCTAssertTrue(moved, "the side list scrolls")
            let seen = try textBoxes(r).filter { $0.1.maxX < 249 * 1.5 }
            XCTAssertTrue(seen.contains { $0.0.contains(last) }, "\(theme): \(last) is not reached; saw \(seen.map(\.0))")
        }
    }
}
