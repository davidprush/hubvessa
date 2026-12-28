// The Planning tab in stage 4: plans and proposals, the five roles, MCP connections and guardrails.
import SwiftUI
import HubvessaCore

func stateTone(_ s: ProposalState) -> Tone { s == .waiting ? .warn : s == .approved ? .good : .plain }

struct PlanningSide: View {
    @ObservedObject var m: AppModel
    var body: some View {
        SideList("Proposals wait for you. Nothing in the roadmap or plans is written until you approve.") {
            Head("PLANNING")
            ForEach(PlanPage.allCases, id: \.self) { pg in
                SideRow(lit: m.planningPick.page == pg) { m.planningPick.page = pg } _: { Dot(pg == .plans ? .accent : .plain); Name(pg.title); Spacer(minLength: 4)
                    if pg == .plans { Note("\(m.waitingProposals.count) waiting", m.waitingProposals.isEmpty ? .muted : .warn) } }
            }
            if m.planningPick.page == .plans {
                // Proposals come before the files, so the PROPOSALS list is fully in view at the smallest window size.
                Head("PROPOSALS")
                ForEach(m.planProposals) { p in SideRow(lit: p.id == m.chosenProposal?.id) { m.planningPick.chosen = p.id } _: { Dot(stateTone(p.state)); Name(p.file).truncationMode(.middle); Spacer(minLength: 4); Note(p.state == .waiting ? "waiting" : p.closedByConflict ? "closed" : p.state.rawValue) } }
                if m.planProposals.isEmpty { Note("No proposals yet.").padding(.horizontal, 8) }
                Head("FILES")
                ForEach(m.planTargets) { f in SideRow(lit: f.path == m.planTarget?.path) { m.planningPick.target = f.path; m.planningPick.line = nil } _: { Dot(f.path.hasPrefix("plans/") ? .cyan : .accent); Name(f.name).truncationMode(.middle) } }
            }
            if m.planningPick.page == .roles {
                Head("ROLES")
                ForEach(Roles.all) { r in SideRow(lit: r.name == m.planningPick.role) { m.planningPick.role = r.name == m.planningPick.role ? nil : r.name } _: { Dot(.accent); Name(r.name) } }
            }
        }
    }
}
struct PlanningStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Pill(.plum, "STAGE 4"); Pill(.warn, "WRITES WAIT FOR YOUR APPROVAL")
        if !m.waitingProposals.isEmpty { Pill(.accent, "\(m.waitingProposals.count) PROPOSED · WAITING FOR YOU") }
        Spacer()
        Segments(PlanPage.allCases.map(\.title), m.planningPick.page.rawValue) { m.planningPick.page = PlanPage(rawValue: $0) ?? .plans }
        if m.planningPick.page == .plans { Btn(m.planningPick.composing ? "Close proposal" : "Propose an edit") { m.planningPick.composing.toggle() }.disabled(!m.stage4 || m.planTargets.isEmpty) }
    }
}
struct PlanningTab: View {
    @ObservedObject var m: AppModel
    var body: some View {
        switch m.planningPick.page {
        case .plans: PlansPage(m: m)
        case .roles: RolesPage(m: m)
        case .mcp: ConnectionsPage(m: m)
        case .guardrails: GuardrailsPage(m: m)
        }
    }
}

struct PlansPage: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        if !m.online || !m.stage4 {
            Panel("PLANNING", "stage 4", fill: true) { Waiting(m: m, title: m.online ? "Planning needs the updated helper on \(HubNames.machine)" : "\(HubNames.machine) is not connected", text: "Proposals are kept on \(HubNames.machine). Until then the roadmap and plans stay as they are, and nothing can be written.") }
        } else {
            Halves("planning", 0.36) {
                if m.planningPick.composing { ProposalForm(m: m) } else { PlansOverview(m: m) }
            } right: { ProposalDetails(m: m) }
        }
    }
}

struct PlansOverview: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Panel("HOW PLANS CONNECT", "roadmap, stages, checklist, done criteria") {
            Para("Roadmap → stages → daily checklist → done criteria. Each checklist item points to one stage, and each stage waits for its one-line done criterion from you.").lineLimit(2)
        }
        if let r = m.records?.roadmaps.first {
            Panel("STAGES · HUB", "roadmap \(r.version) · as written") {
                HStack(spacing: 8) { ForEach(Array(r.stages.prefix(5).enumerated()), id: \.element.id) { _, s in
                    VStack(alignment: .leading, spacing: 3) { Note(s.label.uppercased()); Name(s.title); Note("done criterion: \(s.done.isEmpty ? "not set yet" : s.done)").lineLimit(2) }
                        .padding(8).frame(maxWidth: .infinity, alignment: .topLeading).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.35)))
                } }.frame(height: 92)
            }
        }
        Panel("PROPOSALS", "\(m.waitingProposals.count) waiting for you", fill: true) {
            if m.planProposals.isEmpty { Vacant("No proposals", "Press Propose an edit to suggest a change. It waits for your approval.") }
            else { Rows([Col("File", 1.70), Col("Change", 1.00), Col("From", 0.78), Col("State", 1.90)], m.planProposals, chosen: m.chosenProposal?.id, gap: 4) { m.planningPick.chosen = $0.id } cells: { [.name($0.file), .text($0.kind.word), .text($0.from), .tone($0.stateWord, stateTone($0.state))] } }
        }
    }
}

struct ProposalForm: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        Panel("PROPOSE AN EDIT", m.planTarget?.name ?? "", fill: true) {
            HStack(spacing: 8) { Note("FILE"); Name(m.planTarget?.name ?? "none"); Spacer(); Segments(EditKind.allCases.map(\.word), m.planningPick.kind == .replace ? 0 : m.planningPick.kind == .add ? 1 : 2) { m.planningPick.kind = EditKind.allCases[$0] } }
            Note(m.planningPick.kind == .add ? "CHOOSE THE LINE TO ADD AFTER, OR NONE TO ADD AT THE END" : "CHOOSE THE LINE")
            ScrollView { VStack(alignment: .leading, spacing: 1) { ForEach(Array(m.planLines.enumerated()), id: \.offset) { _, l in
                Button { m.planningPick.line = m.planningPick.line == l ? nil : l } label: {
                    Text(l).font(.ui(11.5)).foregroundStyle(p.tx).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(m.planningPick.line == l ? p.sel : .clear)).contentShape(Rectangle())
                }.buttonStyle(.plain)
            } } }.frame(maxHeight: .infinity)
            if m.planningPick.kind != .remove { HStack { Note("NEW LINE"); Field("The line as it should read", $m.planningPick.after) } }
            HStack { Note("WHY"); Field("Optional", $m.planningPick.why) }
            HStack { Para("Sending a proposal writes nothing. It waits for you to approve or reject it.").lineLimit(2); Spacer()
                Btn("Send proposal", .primary) { Task { await m.proposeEdit() } }.disabled(!canSend) }
            if let e = m.planningProblem { HStack(alignment: .top, spacing: 8) { Note(e, .bad, wraps: true); Btn("Dismiss") { m.clearPlanningProblem() } } }
        }
    }
    var canSend: Bool {
        let k = m.planningPick.kind
        if k != .add, m.planningPick.line == nil { return false }
        if k != .remove, m.planningPick.after.trimmingCharacters(in: .whitespaces).isEmpty { return false }
        return m.planTarget != nil
    }
}

struct ProposalDetails: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        if let x = m.chosenProposal {
            Panel("PROPOSAL", x.stateWord, fill: true) {
                Pair("File", x.path); Pair("Change", x.kind.word); Pair("From", x.from); Pair("Made", When.short(x.made))
                if !x.why.isEmpty { Pair("Why", x.why) }
                Note("WHAT IT WOULD CHANGE").padding(.top, 4)
                let text = m.texts[x.path] ?? ""
                ScrollView { VStack(alignment: .leading, spacing: 2) { ForEach(PlanEdits.diff(x, in: x.state == .approved ? before(x, text) : text)) { d in
                    Text("\(d.mark == .removed ? "− " : d.mark == .added ? "+ " : "  ")\(d.text)").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(d.mark == .removed ? p.rd : d.mark == .added ? p.gn : p.t2).lineLimit(2)
                } } }.frame(maxHeight: .infinity)
                if x.state == .waiting {
                    Para("Nothing is written until you approve. Rejecting, or leaving this, keeps \(x.file) as it is.").lineLimit(3)
                    HStack { Spacer(); Btn("Reject") { m.decide(x, approve: false) }; Btn("Approve", .primary) { m.decide(x, approve: true) } }
                } else if let o = x.outcome { Note(o, x.state == .approved ? .good : .plain, wraps: true) }
                if let e = m.planningProblem { HStack(alignment: .top, spacing: 8) { Note(e, .bad, wraps: true); Btn("Dismiss") { m.clearPlanningProblem() } } }
            }
        } else {
            Panel("PROPOSAL", "none chosen", fill: true) { Vacant("No proposal chosen", "Choose a proposal to see what it would change, then approve or reject it.") }
        }
    }
    /// For an approved proposal the file already holds the change, so show the lines as they were.
    func before(_ x: PlanProposal, _ text: String) -> String {
        var back = x; 
        switch x.kind { case .replace: back.kind = .replace; back.before = x.after; back.after = x.before; case .add: back.kind = .remove; back.before = x.after; case .remove: back.kind = .add; back.before = "" }
        return (try? PlanEdits.apply(back, to: text)) ?? text
    }
}

struct RolesPage: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        VStack(spacing: 12) {
            Panel("ROLES", "CHIEF, OPS, CHECKER, SPECIALIST, MISC · they describe work that already happens; they are not new bots") {
                HStack(alignment: .top, spacing: 8) { ForEach(Array(Roles.all.enumerated()), id: \.element.id) { i, r in
                    let top = p.tone([Tone.accent, .cyan, .good, .plum, .warn][i]), on = r.name == m.planningPick.role
                    Button { m.planningPick.role = on ? nil : r.name } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(r.name).font(p.label(13, .bold)).foregroundStyle(top)
                            Para(r.about).lineLimit(3)
                            Note("MAPS TO TODAY").padding(.top, 3)
                            Name(r.maps).lineLimit(2)
                            Para(r.detail).lineLimit(6)
                            Spacer(minLength: 0)
                        }.padding(9).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(on ? p.ac.opacity(0.1) : p.tx.opacity(0.025)).overlay(alignment: .top) { top.frame(height: 2.5) }.clipShape(RoundedRectangle(cornerRadius: p.native ? 8 : 4))
                            .overlay(RoundedRectangle(cornerRadius: p.native ? 8 : 4).strokeBorder(on ? p.ac.opacity(0.7) : p.bd, lineWidth: on ? 1 : p.hair)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityElement(children: .combine)
                } }.frame(maxHeight: .infinity)
            }.frame(maxHeight: .infinity)
            Panel("HOW A REQUEST MOVES THROUGH THE ROLES", "") {
                HStack(spacing: 6) { ForEach(Array(Roles.flow.enumerated()), id: \.offset) { i, f in
                    VStack(spacing: 2) { Name(f.who); Note(f.what).lineLimit(2).multilineTextAlignment(.center) }.padding(8).frame(maxWidth: .infinity)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(p.ac.opacity(0.6)))
                    if i < Roles.flow.count - 1 { Text("→").foregroundStyle(p.ac) }
                } }
                HStack(spacing: 14) { ForEach(Roles.notes, id: \.self) { Note($0) } }
            }
            Panel("LIMITS", "") { Para(Roles.limits).lineLimit(3) }
        }
    }
}

struct ConnectionsPage: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Panel("MCP CONNECTIONS", "shown here · nothing outside \(HubNames.machine) is contacted", fill: true) {
            Rows([Col("Connection", 1.3), Col("What it is for", 2.2), Col("State", 1.6), Col("Can write", 1.3)], m.connections) { c in
                [.name(c.name), .text(c.what), .tone(c.state, c.state.hasPrefix("not") || c.state.hasPrefix("needs") ? .warn : .good), .text(c.reach.rawValue)]
            }.frame(height: CGFloat(m.connections.count) * 27 + 30)
            ForEach(m.connections) { c in HStack(alignment: .firstTextBaseline, spacing: 6) { Name(c.name); Para(c.detail).lineLimit(2) } }
            Spacer(minLength: 0)
            Para("No connection can write to the roadmap or plans without your approval. Outside services are not contacted, and nothing is installed on the desk Macs.")
        }
    }
}

struct GuardrailsPage: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Halves("guardrails", 0.34) {
            Panel("GUARDRAILS", "changes that write wait for your approval", fill: true) {
                ScrollView { VStack(alignment: .leading, spacing: 8) { ForEach(Guardrails.all) { g in
                    VStack(alignment: .leading, spacing: 3) { HStack { Name(g.name); Spacer(); Pill(g.state == "none" || g.state.contains("read") || g.state == "append-only" ? .plain : .warn, g.state.uppercased()) }; Para(g.detail).lineLimit(3) }
                        .padding(8).frame(maxWidth: .infinity, alignment: .leading).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.3)))
                } } }
            }
        } right: {
            Panel("READ-ONLY", "stays as it is", fill: true) {
                ForEach(["Rules", "Skills", "History", "Files", "Telemetry", "3D view", "Graph"], id: \.self) { t in HStack { Dot(.plain); Name(t); Spacer(); Note("read-only") } }
                Para("Planning can propose changes only to the roadmap and the daily plans, and writes them only after you approve.").lineLimit(4)
                Spacer(minLength: 0)
            }
        }
    }
}
