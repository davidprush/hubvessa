// The consolidated Plan tab: Today | Roadmap | Planning, with a unified ⓘ info popover.
import SwiftUI
import HubvessaCore

struct PlanSide: View {
    @ObservedObject var m: AppModel
    var body: some View {
        switch m.planSegment {
        case .today: TodaySide(m: m)
        case .roadmap: RoadmapSide(m: m)
        case .planning: PlanningSide(m: m)
        }
    }
}

struct PlanStrip: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        Segments(PlanSegment.allCases.map(\.title), m.planSegment.rawValue) { m.planSegment = PlanSegment(rawValue: $0) ?? .today }
        switch m.planSegment {
        case .today: TodayStrip(m: m)
        case .roadmap: RoadmapStrip(m: m)
        case .planning: PlanningStrip(m: m)
        }
        InfoButton("plan", label: "Plan", m: m) {
            InfoSection("READ-ONLY & APPROVAL") {
                Para("Today and Roadmap are read-only views of the files kept on \(HubNames.machine). Proposals in Planning wait for you — nothing in the roadmap or daily plans is written until you approve.")
            }
            Divider()
            InfoSection("HOW PLANS CONNECT", "roadmap, stages, checklist, done criteria") {
                Para("Roadmap → stages → daily checklist → done criteria. Each checklist item points to one stage, and each stage waits for its one-line done criterion from you.")
            }
            Divider()
            InfoSection("HOW A REQUEST MOVES THROUGH THE ROLES") {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(Roles.flow.enumerated()), id: \.offset) { i, f in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(i + 1).").font(p.label(11, .bold)).foregroundStyle(p.ac)
                            Name(f.who)
                            Para("— \(f.what)")
                        }
                    }
                }
                ForEach(Roles.notes, id: \.self) { Note($0, .muted, size: 11, wraps: true) }
            }
            Divider()
            InfoSection("LIMITS") {
                Para(Roles.limits)
            }
            Divider()
            InfoSection("GUARDRAILS · READ-ONLY", "stays as it is") {
                ForEach(["Rules", "Skills", "History", "Files", "Telemetry", "3D view", "Graph"], id: \.self) { t in
                    HStack { Dot(.plain); Name(t); Spacer(); Note("read-only") }
                }
                Para("Planning can propose changes only to the roadmap and the daily plans, and writes them only after you approve.")
            }
            if let r = m.roadmap {
                Divider()
                InfoSection("VERSION NOTES", r.version) {
                    let notes = r.notes + (r.unread.map { ["Not shown here: " + $0.joined(separator: ", ")] } ?? [])
                    if notes.isEmpty { Para("No notes for this version.") }
                    else { ForEach(notes, id: \.self) { n in HStack(alignment: .firstTextBaseline, spacing: 6) { Dot(.cyan); Para(n) } } }
                }
            }
        }
    }
}

struct PlanTab: View {
    @ObservedObject var m: AppModel
    var body: some View {
        switch m.planSegment {
        case .today: TodayTab(m: m)
        case .roadmap: RoadmapTab(m: m)
        case .planning: PlanningTab(m: m)
        }
    }
}
