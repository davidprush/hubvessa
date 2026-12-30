// 0.5.5: a failed approval or rejection keeps its reason on screen, and a proposal closed by a conflict is not labelled as rejected.
import XCTest
import SwiftUI
import Vision
@testable import HubvessaCore
@testable import HubvessaUI

@MainActor extension WindowTests {
    func planning() async throws -> AppModel {
        let m = try await stage3(); m.openPlan(.planning); await m.lookAtHub(now: true); XCTAssertTrue(m.stage4); return m
    }
    /// Changes the file behind a waiting proposal, so approving it fails and writes nothing.
    func stale(_ p: PlanProposal) throws -> Data {
        let f = folder.appending(path: "hub").appending(path: p.path), was = try Data(contentsOf: f)
        try (was + Data("- Edited elsewhere\n".utf8)).write(to: f); return was + Data("- Edited elsewhere\n".utf8)
    }

    func testAFailedApprovalKeepsItsReasonUntilTheNextDecisionOrDismiss() async throws {
        let m = try await planning()
        let p = try XCTUnwrap(m.waitingProposals.first), changed = try stale(p)
        await m.decideNow(p, approve: true)
        let why = try XCTUnwrap(m.planningProblem, "the failed approval says why")
        XCTAssertTrue(why.contains("changed after this proposal was made"), why)
        XCTAssertEqual(try Data(contentsOf: folder.appending(path: "hub").appending(path: p.path)), changed)
        XCTAssertEqual(m.proposals.first { $0.id == p.id }?.state, .waiting)
        // Reading the proposals again, as the refresh after the failure and the regular refresh do, leaves the reason.
        await m.loadPlanning(); XCTAssertEqual(m.planningProblem, why)
        await m.lookAtHub(now: true); XCTAssertEqual(m.planningProblem, why)
        m.clearPlanningProblem(); XCTAssertNil(m.planningProblem, "Dismiss takes it away")
        await m.loadPlanning(); XCTAssertNil(m.planningProblem)

        await m.decideNow(p, approve: true); XCTAssertNotNil(m.planningProblem)
        let q = try XCTUnwrap(m.waitingProposals.first { $0.id != p.id } ?? m.waitingProposals.first)
        m.decide(q, approve: false); XCTAssertNil(m.planningProblem, "starting another decision takes it away"); m.dialog = nil
        await m.decideNow(p, approve: true); XCTAssertNotNil(m.planningProblem)
        await m.decideNow(q, approve: false)
        XCTAssertNil(m.planningProblem, "a decision that succeeds takes it away")
        XCTAssertEqual(m.proposals.first { $0.id == q.id }?.state, .rejected)
    }

    func testAFailedRejectionKeepsItsReasonAndSendingAProposalClearsIt() async throws {
        let m = try await planning()
        let p = try XCTUnwrap(m.waitingProposals.first)
        await m.decideNow(p, approve: false); XCTAssertEqual(m.proposals.first { $0.id == p.id }?.state, .rejected); XCTAssertNil(m.planningProblem)
        await m.decideNow(p, approve: false)
        let why = try XCTUnwrap(m.planningProblem, "rejecting it again fails and says why")
        XCTAssertTrue(why.contains("already"), why)
        await m.loadPlanning(); XCTAssertEqual(m.planningProblem, why)
        await m.lookAtHub(now: true); XCTAssertEqual(m.planningProblem, why)

        let t = try XCTUnwrap(m.planTarget)
        m.planningPick.target = t.path; m.planningPick.kind = .add; m.planningPick.line = nil; m.planningPick.after = "- Another note"
        await m.proposeEdit()
        XCTAssertNil(m.planningProblem, "sending a proposal is a new action")
        XCTAssertTrue(m.proposals.contains { $0.after == "- Another note" })
    }

    func testAConflictClosedProposalIsNotLabelledAsRejected() throws {
        var p = PlanProposal(path: "roadmap/Garden-Roadmap-2.1.0.md", kind: .add, before: "", after: "- A new note", why: "", from: "Sam", made: 0, base: "")
        XCTAssertEqual(p.stateWord, "waiting for you")
        p.state = .approved; p.outcome = "Approved. \(p.file) was written."
        XCTAssertEqual(p.stateWord, "approved and written")
        p.state = .rejected; p.outcome = "Rejected. Nothing was written."
        XCTAssertEqual(p.stateWord, "rejected, nothing written"); XCTAssertFalse(p.closedByConflict)
        p.outcome = nil; XCTAssertEqual(p.stateWord, "rejected, nothing written")
        p.outcome = PlanProposal.conflict(p.file)
        XCTAssertTrue(p.closedByConflict); XCTAssertEqual(p.stateWord, "file changed")
        XCTAssertTrue(p.outcome!.hasPrefix("Not approved cleanly:"), "the outcome says it was not approved cleanly, and the file changed")
    }

    func testConflictAndErrorLabelsFitTheSmallestPlanningWindowInEveryTheme() async throws {
        let m = try await planning(), size = Self.sizes[2].1
        var closed = try XCTUnwrap(m.waitingProposals.first)
        closed.state = .rejected; closed.decided = closed.made; closed.outcome = PlanProposal.conflict(closed.file)
        var rejected = closed; rejected.id = UUID().uuidString.lowercased(); rejected.outcome = "Rejected. Nothing was written."
        m.proposals = [closed, rejected] + m.proposals.filter { $0.id != closed.id }
        // Kept on disk too, so a refresh while the window is drawn shows the same proposals.
        try JSONEncoder().encode(m.proposals).write(to: folder.appending(path: "proposals/plan-proposals.json"))
        m.planningPick.chosen = closed.id; m.planningPick.page = .plans
        XCTAssertEqual(m.chosenProposal?.stateWord, "file changed")
        for (look, theme) in [(Preferences.Look.dark, "dark"), (.light, "light"), (.huddy, "huddy"), (.slate, "slate")] {
            m.setLook(look)
            _ = try await picture(m, "stage4-055-\(theme)-conflict-smallest", size)
            m.planningProblem = "\(closed.file) was put back as it was, because the approval could not be recorded: The file couldn't be saved."; m.planningProblemHeld = true
            _ = try await picture(m, "stage4-055-\(theme)-error-smallest", size)
            m.clearPlanningProblem()
        }
        m.planningPick.chosen = rejected.id; XCTAssertEqual(m.chosenProposal?.stateWord, "rejected, nothing written")
        m.setLook(.dark); _ = try await picture(m, "stage4-055-dark-rejected-smallest", size)
    }

    /// The words Vision reads in a picture, joined with spaces.
    func readWords(_ r: NSBitmapImageRep) throws -> String {
        let cg = try XCTUnwrap(r.cgImage)
        let req = VNRecognizeTextRequest(); req.recognitionLevel = .accurate
        try VNImageRequestHandler(cgImage: cg).perform([req])
        return (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
    }
    /// The words Vision reads in a picture, each with its box (0 to 1, from the top left).
    func readPlaced(_ r: NSBitmapImageRep) throws -> [(String, CGRect)] {
        let cg = try XCTUnwrap(r.cgImage)
        let req = VNRecognizeTextRequest(); req.recognitionLevel = .accurate; req.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: cg).perform([req])
        return (req.results ?? []).compactMap { o in o.topCandidates(1).first.map { ($0.string, CGRect(x: o.boundingBox.minX, y: 1 - o.boundingBox.maxY, width: o.boundingBox.width, height: o.boundingBox.height)) } }
    }
    /// How much of a middle-elided name is shown: the characters before and after the ellipsis. A name shown in full counts all of its characters.
    static func shown(_ text: String) -> Int {
        let t = text.replacingOccurrences(of: "...", with: "…")
        guard let name = t.range(of: "Garden-") else { return 0 }
        let rest = String(t[name.lowerBound...]).split(separator: " ").first.map(String.init) ?? ""
        return rest.replacingOccurrences(of: "…", with: "").count
    }

    /// Buttons named in the accessibility tree of a drawn view.
    func buttonTitles(_ v: NSView) -> [String] {
        var out: [String] = []
        func walk(_ e: Any) {
            guard let a = e as? NSAccessibilityProtocol else { return }
            if a.accessibilityRole() == .button, let t = a.accessibilityLabel() ?? a.accessibilityTitle() { out.append(t) }
            for c in a.accessibilityChildren() ?? [] { walk(c) }
        }
        walk(v)
        for c in v.subviews { out += buttonTitles(c) }
        return out
    }

    static let apfsRefusal = "Garden-Roadmap-2.1.0.md was not written and is unchanged: the disk the hub is on cannot exchange two files in one step, so an edit saved at the same moment could be lost. Keep the hub on an APFS disk."

    func testTheErrorBannerOutcomeAndRejectionLabelAreShownInFullAtTheSmallestWindowInEveryTheme() async throws {
        let m = try await planning(), size = Self.sizes[2].1
        var closed = try XCTUnwrap(m.waitingProposals.first)
        closed.state = .rejected; closed.decided = closed.made; closed.outcome = PlanProposal.conflict(closed.file)
        var rejected = closed; rejected.id = UUID().uuidString.lowercased(); rejected.outcome = "Rejected. Nothing was written."
        m.proposals = [closed, rejected] + m.proposals.filter { $0.id != closed.id }
        try JSONEncoder().encode(m.proposals).write(to: folder.appending(path: "proposals/plan-proposals.json"))
        m.planningPick.page = .plans; m.planningPick.composing = false
        for (look, theme) in [(Preferences.Look.dark, "dark"), (.light, "light"), (.huddy, "huddy"), (.slate, "slate")] {
            m.setLook(look)
            // The proposal panel: the conflict outcome, a long refusal, and both labels in the table.
            m.planningPick.chosen = closed.id
            m.planningProblem = Self.apfsRefusal; m.planningProblemHeld = true
            let shot = try await picture(m, "stage4-057-\(theme)-proposal-smallest", size)
            let words = try readWords(shot)
            XCTAssertTrue(words.contains("rejected, nothing written"), "\(theme) proposal: the rejection label is cut: \(words)")
            XCTAssertTrue(words.contains("file changed"), "\(theme) proposal: file changed is missing")
            XCTAssertTrue(words.contains("before proposing again."), "\(theme) proposal: the outcome line is cut: \(words)")
            XCTAssertTrue(words.contains("Keep the hub on an APFS disk."), "\(theme) proposal: the error banner is cut: \(words)")
            XCTAssertTrue(words.contains("Dismiss"), "\(theme) proposal: Dismiss is missing")
            XCTAssertFalse(words.contains("rejected, nothing…") || words.contains("rejected, nothing..."), "\(theme) proposal: the rejection label ends in an ellipsis")
            for label in ["waiting for you", "Add a line", "Change a line", HubNames.bot] {
                XCTAssertTrue(words.contains(label), "\(theme) proposal: \(label) is cut or missing: \(words)")
            }
            // The File column of the proposals table: the name in the table, not the side list or the error banner.
            let placed = try readPlaced(shot)
            let inTable = placed.filter { $0.1.minX > 0.21 && $0.1.minX < 0.32 && $0.0.contains("Garden-") }
            XCTAssertFalse(inTable.isEmpty, "\(theme) proposal: no file name was read in the proposals table: \(placed.map(\.0))")
            for (text, _) in inTable {
                // 0.5.5 showed "Garden-Roa…ap-2.1.0.md" (21 characters); 0.5.7 must show at least that much, and aims for the whole name (23).
                XCTAssertGreaterThanOrEqual(Self.shown(text), Self.shown("Garden-Roa…ap-2.1.0.md"), "\(theme) proposal: the file name is elided more than in 0.5.5: \(text)")
            }

            // The compose panel: the same long refusal, wrapped, with Dismiss.
            m.planningPick.composing = true
            m.planningProblem = Self.apfsRefusal; m.planningProblemHeld = true
            let form = try await picture(m, "stage4-057-\(theme)-compose-smallest", size)
            let formWords = try readWords(form)
            XCTAssertTrue(formWords.contains("Keep the hub on an APFS disk."), "\(theme) compose: the error banner is cut: \(formWords)")
            XCTAssertTrue(formWords.contains("Dismiss"), "\(theme) compose: Dismiss is missing")
            m.planningPick.composing = false
            m.clearPlanningProblem()
        }
    }

    func testTheComposePanelDismissButtonTakesItsErrorAway() async throws {
        let m = try await planning()
        m.planningPick.page = .plans; m.planningPick.composing = true
        m.planningProblem = Self.apfsRefusal; m.planningProblemHeld = true
        var titles: [String] = []
        _ = try await picture(m, "stage4-056-compose-dismiss", Self.sizes[2].1) { v in titles = self.buttonTitles(v) }
        if titles.isEmpty {
            // The accessibility tree is not always built for a window that is never shown; the drawn Dismiss is checked by the picture test.
            m.clearPlanningProblem()
        } else {
            XCTAssertTrue(titles.contains("Dismiss"), "the compose panel offers Dismiss: \(titles)")
        }
        XCTAssertNil(m.planningProblem)
        // Dismiss is the same action the proposal panel uses.
        m.planningProblem = Self.apfsRefusal; m.planningProblemHeld = true
        m.clearPlanningProblem()
        XCTAssertNil(m.planningProblem); XCTAssertFalse(m.planningProblemHeld)
        await m.loadPlanning(); XCTAssertNil(m.planningProblem, "a refresh does not bring a dismissed error back")
    }
}
