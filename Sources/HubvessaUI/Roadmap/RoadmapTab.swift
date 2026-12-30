// The Roadmap tab: versions, stages and projects as written on HubMachine. It has no way to change them.
import SwiftUI
import HubvessaCore

struct RoadmapPick { var version: String?, stage: String?, project: String?, showing = 0 }
extension AppModel {
    var roadmap: Roadmap? { records?.roadmaps.first { $0.path == roadmapPick.version } ?? records?.roadmaps.first }
    var stage: Stage? { roadmap.flatMap { r in r.stages.first { $0.id == roadmapPick.stage } ?? r.stages.first { tone($0.status) != .good } ?? r.stages.first } }
}
private func tone(_ s: String) -> Tone { let s = s.lowercased(); return s.contains("done") || s.contains("accepted") || s.contains("released") ? .good : s.contains("later") || s.contains("wait") ? .warn : s.contains("now") || s.contains("progress") || s.contains("approved") ? .accent : .plain }
struct RoadmapSide: View {
    @ObservedObject var m: AppModel
    var body: some View {
        SideList() {
            Head("VERSIONS")
            ForEach(m.records?.roadmaps ?? []) { r in SideRow(lit: r.id == m.roadmap?.id) { m.roadmapPick = RoadmapPick(version: r.id, showing: m.roadmapPick.showing) } _: { Dot(.accent); Name(r.version); Spacer(minLength: 4); if r.id == m.records?.roadmaps.first?.id { Pill(.good, "current") } else { Note(When.short(r.changed).components(separatedBy: " ").prefix(2).joined(separator: " ")) } }.copyLink(m, DeepLink.roadmap(r.version)) }
            Head("PROJECTS")
            ForEach(m.roadmap?.projects ?? []) { x in SideRow(lit: x.id == m.roadmapPick.project) { m.roadmapPick.project = x.id == m.roadmapPick.project ? nil : x.id } _: { Name(x.name); Spacer(minLength: 4); Note(x.state) } }
        }
    }
}
struct RoadmapStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Pill(.plain, "READ-ONLY"); if let r = m.roadmap { Pill(.accent, "ROADMAP \(r.version)"); Pill(.warn, "\(r.stages.count) STAGES") }
        Spacer()
        Segments(["Board", "List", "Versions"], m.roadmapPick.showing) { m.roadmapPick.showing = $0 }
        Btn("Download .md") { if let r = m.roadmap { Task { await m.save(r.path) } } }.disabled(m.roadmap == nil || !m.online)
        Btn("Ask about this") { if let r = m.roadmap { m.askAbout("roadmap \(r.version), " + (m.roadmapPick.project ?? m.stage.map { [$0.label, $0.title].filter { !$0.isEmpty }.joined(separator: ", ") } ?? "the plan")) } }.disabled(m.roadmap == nil)
    }
}
struct RoadmapTab: View {
    @ObservedObject var m: AppModel
    var body: some View {
        if let r = m.roadmap {
            Halves("roadmap") {
                switch m.roadmapPick.showing {
                case 0:
                    Panel("STAGES", "as written in \(r.version)") { StageCards(m: m, r: r).frame(height: 158) }
                    projects(r)
                case 1:
                    Panel("STAGES", "as written in \(r.version)", fill: true) { Rows([Col("Stage", 0.8), Col("Name", 1.4), Col("Status"), Col("Summary", 3)], r.stages, chosen: m.stage?.id) { m.roadmapPick.stage = $0.id } cells: { [.text($0.label), .name($0.title), .tone($0.status, tone($0.status)), .text($0.summary)] }.links(m) { DeepLink.roadmap(r.version, stage: $0.id) } }
                    projects(r)
                default:
                    Panel("VERSIONS", "\(m.records?.roadmaps.count ?? 0) on \(HubNames.machine)", fill: true) { Rows([Col("Version"), Col("Title", 2), Col("Changed · \(When.zone)", 1.5), Col("Stages"), Col("Projects")], m.records?.roadmaps ?? [], chosen: r.id) { m.roadmapPick.version = $0.id } cells: { [.name($0.version), .text($0.title), .text(When.short($0.changed)), .text("\($0.stages.count)"), .text("\($0.projects.count)")] }.links(m) { DeepLink.roadmap($0.version) } }
                }
            } right: {
                let s = m.stage
                Panel("SELECTED", s.map { [$0.label, $0.title].filter { !$0.isEmpty }.joined(separator: " · ") } ?? "") {
                    Pair("Status", s?.status.or("not given") ?? "—"); Pair("Depends on", s?.depends.or("nothing") ?? "—"); Pair("Changes data", s?.changes.or("not given") ?? "—"); Pair("Models needed", s?.models.or("not given") ?? "—")
                    if let t = s?.summary, !t.isEmpty { Para(t).lineLimit(3) }
                }.copyLink(m, DeepLink.roadmap(r.version, stage: s?.id))
                Panel("DONE CRITERION", "one line") { Para(s?.done.or("Not set yet. You give one line that says when this stage is done.") ?? "").lineLimit(3) }
                Panel("VERSION NOTES", r.version, fill: true) { Bullets(r.notes + (r.unread.map { ["Not shown here: " + $0.joined(separator: ", ")] } ?? []), empty: "This version has no notes.") }.copyLink(m, DeepLink.roadmap(r.version))
            }
        } else { Panel("ROADMAP", "read-only", fill: true) { Waiting(m: m, title: "No roadmap on \(HubNames.machine) yet", text: "\(HubNames.bot) keeps it in hub/roadmap. It appears here as soon as a version is there.") } }
    }
    func projects(_ r: Roadmap) -> some View {
        Panel("PROJECTS", "from roadmap \(r.version)", fill: true) { Rows([Col("Project", 1.2), Col("State"), Col("Last change"), Col("Next step", 2)], r.projects, chosen: m.roadmapPick.project) { m.roadmapPick.project = $0.id } cells: { [.name($0.name), .tone($0.state, .text), .text($0.changed), .text($0.next)] } }
    }
}
struct StageCards: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let r: Roadmap
    var body: some View {
        HStack(spacing: 8) { ForEach(Array(r.stages.prefix(5).enumerated()), id: \.element.id) { i, s in
            let on = s.id == m.stage?.id, top = p.tone([Tone.accent, .cyan, .plum, .warn, .good][i])
            Button { m.roadmapPick.stage = s.id } label: {
                VStack(alignment: .leading, spacing: 5) {
                    ViewThatFits(in: .horizontal) { head(s.label, s.status); head(s.label.split(separator: " ").last.map(String.init) ?? "", s.status) }
                    Text(s.title).font(.ui(13.5, .semibold)).foregroundStyle(p.tx).lineLimit(1)
                    ForEach(s.points.prefix(4), id: \.self) { t in HStack(alignment: .firstTextBaseline, spacing: 6) { Circle().fill(p.mu).frame(width: 5, height: 5).offset(y: -2); Text(t).font(.ui(11.5)).foregroundStyle(p.t2).lineLimit(1).help(t) } }
                    Spacer(minLength: 0)
                }.padding(.horizontal, 9).padding(.top, 9).padding(.bottom, 6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(on ? p.ac.opacity(0.1) : p.tx.opacity(0.025)).overlay(alignment: .top) { top.frame(height: 2.5) }.clipShape(RoundedRectangle(cornerRadius: p.native ? 8 : 4)).overlay(RoundedRectangle(cornerRadius: p.native ? 8 : 4).strokeBorder(on ? p.ac.opacity(0.7) : p.bd, lineWidth: on ? 1 : p.hair)).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).copyLink(m, DeepLink.roadmap(r.version, stage: s.id))
        } }
    }
    func head(_ label: String, _ status: String) -> some View { HStack(spacing: 4) { Text(label.uppercased()).font(p.label(10.5, .semibold)).foregroundStyle(p.mu).fixedSize(); Spacer(minLength: 2); if !status.isEmpty { Pill(tone(status), String(status.prefix(12))) } } }
}
