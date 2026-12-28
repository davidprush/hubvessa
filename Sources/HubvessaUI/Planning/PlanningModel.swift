// Stage 4: Planning. Proposals are asked of HubMachine; the roadmap and plans change only when the owner approves a proposal.
import SwiftUI
import HubvessaCore

enum PlanPage: Int, CaseIterable { case plans, roles, mcp, guardrails
    var title: String { ["Plans", "Roles", "MCP", "Guardrails"][rawValue] }
}
struct PlanningPick {
    var page = PlanPage.plans
    var chosen: String?            // the chosen proposal
    var target: String?            // the file a new proposal is for
    var kind = EditKind.replace
    var line: String?              // the chosen line
    var after = "", why = ""
    var composing = false
    var role: String?
}
extension AppModel {
    var planProposals: [PlanProposal] { proposals }
    var waitingProposals: [PlanProposal] { proposals.filter { $0.state == .waiting } }
    var planTargets: [HubFile] { targets }
    var planTarget: HubFile? { targets.first { $0.path == planningPick.target } ?? targets.first }
    var planLines: [String] { (planTarget.flatMap { texts[$0.path] }).map { $0.components(separatedBy: "\n").filter { !$0.isEmpty } } ?? [] }
    var chosenProposal: PlanProposal? { proposals.first { $0.id == planningPick.chosen } ?? waitingProposals.first ?? proposals.first }
    var connections: [Connection] { Connections.all(online: online, link: prefs.address.host.isEmpty ? "this Mac" : "over ssh", helper: stage4) }

    /// Reads the proposals and the files that can be proposed for.
    func loadPlanning() async {
        guard online else { return }
        if let a = await ask(Request(.plans)) { targets = a.targets ?? []; texts = a.texts ?? [:]; proposals = a.proposals ?? []; if !planningProblemHeld { planningProblem = nil }; stage4 = true }
        else if stage4, !planningProblemHeld { planningProblem = hubProblem }
        if let a = await ask(Request(.proposals)) { proposals = a.proposals ?? [] }
    }
    /// Sends a proposal. Nothing in the roadmap or the plans changes.
    func proposeEdit() async {
        guard let t = planTarget else { return }
        let k = planningPick.kind, line = planningPick.line ?? ""
        var e = PlanProposal(path: t.path, kind: k, before: line, after: planningPick.after.trimmingCharacters(in: .whitespaces), why: planningPick.why.trimmingCharacters(in: .whitespaces), from: me, made: 0, base: "")
        if k == .add, planningPick.line == nil { e.before = "" }
        var q = Request(.propose); q.edit = e
        planningProblem = nil; planningProblemHeld = false
        do {
            let a = try await hub.call(q); proposals = a.proposals ?? proposals; planningPick.chosen = a.proposal?.id
            planningPick.composing = false; planningPick.after = ""; planningPick.why = ""; planningPick.line = nil
            say("Proposal sent. Nothing is written until you approve it.")
        } catch { planningProblem = error.localizedDescription; planningProblemHeld = true }
    }
    /// the owner decides. Approve writes the change; reject writes nothing to the roadmap or plans.
    func decide(_ p: PlanProposal, approve: Bool) {
        clearPlanningProblem()
        dialog = Dialog(title: approve ? "Approve this proposal?" : "Reject this proposal?",
                        text: approve ? "\(p.file) on \(HubNames.machine) will be changed as shown. This is the only way a proposal is written." : "Nothing will be written. \(p.file) stays as it is.",
                        ok: approve ? "Approve and write" : "Reject", bad: !approve) { Task { await self.decideNow(p, approve: approve) } }
    }
    func decideNow(_ p: PlanProposal, approve: Bool) async {
        var q = Request(approve ? .approve : .reject); q.id = p.id
        do {
            let a = try await hub.call(q); proposals = a.proposals ?? proposals; planningProblem = nil; planningProblemHeld = false
            say(a.proposal?.outcome ?? (approve ? "Approved." : "Rejected."))
            if approve { records = nil; mark = nil; await lookAtHub(now: true); await loadPlanning() }
        } catch {
            // The refresh below reads the proposals again. It must not wipe the reason this decision failed.
            planningProblem = error.localizedDescription; planningProblemHeld = true
            await loadPlanning()
        }
    }
    /// Takes the planning error off the screen. Called when the owner starts another decision, sends a proposal, or dismisses it.
    func clearPlanningProblem() { planningProblem = nil; planningProblemHeld = false }
}
