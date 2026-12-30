// Stage 4: proposals to the roadmap and plans wait for approval; roles, connections and guardrails.
import XCTest
@testable import HubvessaCore
@testable import HubvessaUI

final class Stage4Tests: Scratch {
    func hub() throws -> (HubFolder, Service, ProposalStore) {
        let s = try store(); try Demo.fill(s, day: Demo.day); try Demo.fillHub(folder)
        let h = HubFolder(folder); return (h, Service(s, hub: h), ProposalStore(folder))
    }
    func tree(_ u: URL) throws -> [String: String] {
        var out: [String: String] = [:]
        for case let f as URL in FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil)! where (try? f.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == false { out[f.path] = try Checksum.of(file: f) }
        return out
    }
    func roadmap(_ s: ProposalStore) throws -> HubFile { try XCTUnwrap(s.targets().first { $0.path.hasPrefix("roadmap/") }) }
    func line(_ s: ProposalStore, _ path: String, _ prefix: String) throws -> String { try XCTUnwrap(s.read(path).text.components(separatedBy: "\n").first { $0.hasPrefix(prefix) }) }

    func testOnlyRoadmapsAndPlansCanBeProposedFor() throws {
        for p in ["roadmap/Garden-Roadmap-2.0.0.md", "plans/daily/2026-12-24.md"] { XCTAssertTrue(PlanEdits.allowed(p), p) }
        for p in ["rules/rules.md", "skills/labels/SKILL.md", "skills/proposals.md", "history/history.jsonl", "roadmap/../rules/rules.md", "roadmap/watering-chart.md", "plans/daily/notes.md", "plans/other.md", "/etc/hosts", "roadmap/a/b-roadmap.md", ""] { XCTAssertFalse(PlanEdits.allowed(p), p) }
        let (_, v, s) = try hub()
        for p in ["rules/rules.md", "skills/labels/SKILL.md", "history/history.jsonl"] {
            var q = Request(.propose); q.edit = PlanProposal(path: p, kind: .add, before: "", after: "x", why: "", from: "Sam", made: 0, base: "")
            XCTAssertNotNil(v.answer(q).error, p)
        }
        XCTAssertFalse(s.targets().contains { !PlanEdits.allowed($0.path) })
    }
    func testAProposalWritesNothingUntilItIsApproved() throws {
        let (h, v, s) = try hub(), r = try roadmap(s), before = try tree(h.root)
        let l = try line(s, r.path, "Summary: A turning model")
        var q = Request(.propose); q.edit = PlanProposal(path: r.path, kind: .replace, before: l, after: "Summary: changed", why: "", from: "Sam", made: 0, base: "")
        let a = v.answer(q); XCTAssertNil(a.error)
        let p = try XCTUnwrap(a.proposal); XCTAssertEqual(p.state, .waiting)
        XCTAssertEqual(try tree(h.root), before, "proposing changed the hub")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appending(path: "proposals/plan-proposals.json").path))
        // Unanswered: still nothing.
        XCTAssertEqual(try tree(h.root), before)
        // Approve writes exactly that change.
        var ok = Request(.approve); ok.id = p.id; let b = v.answer(ok); XCTAssertNil(b.error); XCTAssertEqual(b.proposal?.state, .approved)
        let now = try s.read(r.path).text
        XCTAssertTrue(now.contains("Summary: changed")); XCTAssertFalse(now.contains(l))
        XCTAssertEqual(now.components(separatedBy: "\n").count, try XCTUnwrap(String(data: Data(contentsOf: h.root.appending(path: r.path)), encoding: .utf8)).components(separatedBy: "\n").count)
        var again = Request(.approve); again.id = p.id; XCTAssertNotNil(v.answer(again).error, "a decided proposal is not applied twice")
    }
    func testARejectedProposalLeavesTheStoredFilesUnchanged() throws {
        let (h, v, s) = try hub(), before = try tree(h.root)
        let plan = try XCTUnwrap(s.targets().last { $0.path.hasPrefix("plans/") })
        var q = Request(.propose); q.edit = PlanProposal(path: plan.path, kind: .add, before: "", after: "- [ ] Water the seedlings", why: "", from: "Sam", made: 0, base: "")
        let p = try XCTUnwrap(v.answer(q).proposal)
        var no = Request(.reject); no.id = p.id; XCTAssertEqual(v.answer(no).proposal?.state, .rejected)
        var late = Request(.approve); late.id = p.id; XCTAssertNotNil(v.answer(late).error, "a rejected proposal cannot be approved later")
        XCTAssertEqual(try tree(h.root), before)
    }
    func testAddAndRemoveChangeOneLine() throws {
        let text = "# Plan\n\n## Plan\n- [ ] a\n- [ ] b\n"
        var e = PlanProposal(path: "plans/daily/2026-12-24.md", kind: .add, before: "- [ ] a", after: "- [ ] x", why: "", from: "", made: 0, base: "")
        XCTAssertEqual(try PlanEdits.apply(e, to: text), "# Plan\n\n## Plan\n- [ ] a\n- [ ] x\n- [ ] b\n")
        e.before = ""; XCTAssertEqual(try PlanEdits.apply(e, to: text), "# Plan\n\n## Plan\n- [ ] a\n- [ ] b\n- [ ] x\n")
        e.kind = .remove; e.before = "- [ ] b"; XCTAssertEqual(try PlanEdits.apply(e, to: text), "# Plan\n\n## Plan\n- [ ] a\n")
        e.before = "- [ ] missing"; XCTAssertThrowsError(try PlanEdits.apply(e, to: text))
        e.kind = .replace; e.before = "- [ ] a"; e.after = "two\nlines"; XCTAssertThrowsError(try PlanEdits.apply(e, to: text))
    }
    func testApprovingDoesNotOverwriteAFileThatChangedSince() throws {
        let (h, v, s) = try hub(), r = try roadmap(s), l = try line(s, r.path, "Summary: A turning model")
        let p = try s.propose(path: r.path, kind: .replace, before: l, after: "Summary: changed", why: "", from: "Sam")
        let u = h.root.appending(path: r.path); try (try String(contentsOf: u, encoding: .utf8) + "\n- A later note\n").write(to: u, atomically: true, encoding: .utf8)
        let changed = try tree(h.root)
        var ok = Request(.approve); ok.id = p.id; XCTAssertNotNil(v.answer(ok).error)
        XCTAssertEqual(try tree(h.root), changed)
        XCTAssertEqual(s.all().first { $0.id == p.id }?.state, .waiting)
    }
    func testListingAndReadingProposalsChangeNothing() throws {
        let (h, v, _) = try hub()
        let all = try tree(h.root)
        for op in [Request.Op.plans, .proposals] { XCTAssertNil(v.answer(Request(op)).error) }
        XCTAssertEqual(try tree(h.root), all)
        XCTAssertEqual(v.answer(Request(.hello)).stage4, true)
    }
    func testRolesConnectionsAndGuardrails() {
        XCTAssertEqual(Roles.all.map(\.name), ["CHIEF", "OPS", "CHECKER", "SPECIALIST", "MISC"])
        XCTAssertEqual(Roles.flow.count, 5)
        let c = Connections.all(online: true, link: "over ssh", helper: true)
        XCTAssertTrue(c.contains { $0.name == "Outside MCP services" && $0.state == "not connected" })
        XCTAssertFalse(c.contains { $0.reach == .writesWithApproval && $0.name != "Planning proposals" })
        XCTAssertTrue(Connections.all(online: true, link: "", helper: false).contains { $0.name == "Planning proposals" && $0.state.hasPrefix("needs") })
        XCTAssertTrue(Guardrails.all.contains { $0.name.contains("Rules stay read-only") })
        XCTAssertTrue(Guardrails.all.contains { $0.name.contains("Skills stay read-only") })
    }
}

@MainActor extension WindowTests {
    func testStage4InEveryThemeAtEverySize() async throws {
        let m = try await stage3(); m.openPlan(.planning); await m.lookAtHub(now: true)
        XCTAssertTrue(m.stage4); XCTAssertFalse(m.proposals.isEmpty, "demo proposals are shown")
        for (look, theme) in [(Preferences.Look.dark, "dark"), (.light, "light"), (.huddy, "huddy"), (.slate, "slate")] {
            for (n, s) in Self.sizes { for pg in PlanPage.allCases {
                m.setLook(look); m.planningPick.page = pg
                let name = "stage4-\(theme)-\(pg.title.lowercased())\(n == "standard" ? "" : "-" + n)"; check(try await picture(m, name, s), name, m.palette)
            } }
        }
        m.planningPick.page = .plans; m.planningPick.composing = true
        for (look, theme) in [(Preferences.Look.dark, "dark"), (.light, "light")] { m.setLook(look); _ = try await picture(m, "stage4-\(theme)-propose", Self.sizes[0].1) }
        m.planningPick.composing = false
    }
    func testStage4FollowsMacOS() async throws {
        _ = NSApplication.shared; let m = try await stage3(); m.openPlan(.planning); await m.lookAtHub(now: true); XCTAssertEqual(m.prefs.look, .system)
        let was = NSApp.appearance, watch = Appearance(m); defer { NSApp.appearance = was; withExtendedLifetime(watch) {} }
        for (name, look, theme) in [("dark", NSAppearance.Name.darkAqua, Palette.dark), ("light", .aqua, .light)] {
            NSApp.appearance = NSAppearance(named: look); for _ in 0..<40 where m.palette != theme { try await Task.sleep(for: .milliseconds(25)) }
            for pg in PlanPage.allCases { m.planningPick.page = pg; let n = "stage4-system-macos-\(name)-\(pg.title.lowercased())"; check(try await picture(m, n, Self.sizes[0].1), n, theme) }
        }
        m.planningPick.page = .plans
    }
    func testDecidingInTheAppAsksFirstAndRejectingWritesNothing() async throws {
        let m = try await stage3(); m.openPlan(.planning); await m.lookAtHub(now: true)
        let p = try XCTUnwrap(m.waitingProposals.first), file = folder.appending(path: "hub").appending(path: p.path), before = try Data(contentsOf: file)
        m.decide(p, approve: false); XCTAssertNotNil(m.dialog, "rejecting asks first"); XCTAssertEqual(m.proposals.first { $0.id == p.id }?.state, .waiting)
        m.dialog = nil
        await m.decideNow(p, approve: false); XCTAssertEqual(m.proposals.first { $0.id == p.id }?.state, .rejected)
        XCTAssertEqual(try Data(contentsOf: file), before)
        let q = try XCTUnwrap(m.waitingProposals.first)
        m.decide(q, approve: true); XCTAssertEqual(m.dialog?.ok, "Approve and write"); m.dialog = nil
        XCTAssertEqual(m.proposals.first { $0.id == q.id }?.state, .waiting, "opening the confirmation writes nothing")
        await m.decideNow(q, approve: true); XCTAssertEqual(m.proposals.first { $0.id == q.id }?.state, .approved)
        XCTAssertNotEqual(try Data(contentsOf: folder.appending(path: "hub").appending(path: q.path)), q.path == p.path ? before : Data())
    }
}
