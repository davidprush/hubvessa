// The Skills tab: the shared skill library as written on HubMachine. Read-only in every stage.
import SwiftUI
import HubvessaCore

struct SkillsPick { var skill: String?, query = "", usedBy: String?, proposals = false }
extension AppModel {
    var skills: [Skill] { let w = Words(skillsPick.query); return (records?.skills ?? []).filter { s in (skillsPick.usedBy == nil || s.usedBy.contains(skillsPick.usedBy!)) && (w.isEmpty || w.areIn("\(s.name)\n\(s.about)\n\(s.usedBy.joined(separator: " "))\n\(s.body)")) } }
    var skill: Skill? { skills.first { $0.id == skillsPick.skill } ?? skills.first }
}
struct SkillsSide: View {
    @ObservedObject var m: AppModel
    var body: some View {
        SideList("Skills are reusable procedures. Nothing here is created or changed by the app.") {
            Head("LIBRARY")
            SideRow(lit: !m.skillsPick.proposals) { m.skillsPick.proposals = false } _: { Dot(.accent); Name("Shared skill library"); Spacer(minLength: 4); Note("\(m.records?.skills.count ?? 0)") }
            SideRow(lit: m.skillsPick.proposals) { m.skillsPick.proposals = true } _: { Dot(.warn); Name("Proposed changes"); Spacer(minLength: 4); Note("\(m.records?.proposals.count ?? 0)") }
            Head("USED BY")
            SideRow(lit: m.skillsPick.usedBy == nil) { m.skillsPick.usedBy = nil } _: { Name("Everyone") }
            ForEach(Set((m.records?.skills ?? []).flatMap(\.usedBy)).sorted(), id: \.self) { x in SideRow(lit: m.skillsPick.usedBy == x) { m.skillsPick.usedBy = x } _: { Name(x) } }
            Head("CHANGE RULE")
            Para("Skills change only when you say so. A bot may propose a change; it waits until you approve it.")
        }
    }
}
struct SkillsStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Pill(.accent, "SHARED BY DEFAULT"); Pill(.plain, "READ-ONLY"); if let n = m.records?.proposals.count, n > 0 { Pill(.warn, "\(n) PROPOSED · WAITING FOR YOU") }
        Spacer()
        Field("Search skills…", $m.skillsPick.query, mono: false).frame(width: 180)
        Btn("Download .md") { if let s = m.skill { Task { await m.save(s.path) } } }.disabled(m.skill == nil || !m.online)
        Btn("Ask about this") { if let s = m.skill { m.askAbout("the skill “\(s.name)”") } }.disabled(m.skill == nil)
    }
}
struct SkillsTab: View {
    @ObservedObject var m: AppModel
    var body: some View {
        if m.records?.skills.isEmpty != false { Panel("SKILLS", "read-only", fill: true) { Waiting(m: m, title: "No skills on \(HubNames.machine) yet", text: "Each skill is a folder with a SKILL.md in hub/skills. They appear here as soon as one is there.") } }
        else {
            Halves("skills") {
                if !m.skillsPick.proposals {
                    Panel("SHARED SKILL LIBRARY", "\(m.skills.count) skills", fill: true) {
                        if m.skills.isEmpty { Vacant("No matches", "Every word has to be in the skill.") }
                        else { Rows([Col("Skill", 2.2), Col("Library", 0.8), Col("Used by", 1.7), Col("Last changed")], m.skills, chosen: m.skill?.id) { m.skillsPick.skill = $0.id } cells: { [.name($0.name), .text($0.library), .text($0.usedBy.joined(separator: ", ")), .text($0.changed)] } }
                    }
                    if m.records?.proposals.isEmpty == false { Panel("PROPOSED CHANGES", "waiting for you") { proposals.frame(height: 82) } }
                } else { Panel("PROPOSED CHANGES", "waiting for you", fill: true) { if m.records?.proposals.isEmpty != false { Vacant("Nothing proposed", "A proposed change is shown here and applied only when you say so.") } else { proposals } } }
            } right: {
                let s = m.skill
                Panel("SELECTED", s?.name ?? "") {
                    Pair("Library", s?.library ?? "—"); Pair("Used by", s?.usedBy.joined(separator: ", ").or("not given") ?? "—"); Pair("Last changed", s?.changed ?? "—"); Pair("Changed by", s?.by.or("not given") ?? "—"); Pair("Version", s?.version.or("not given") ?? "—")
                }
                Panel("WHAT IT COVERS") { Para(s?.about.or("No description.") ?? "").lineLimit(5) }
                Panel("CHANGES", "append-only", fill: true) { Bullets(s?.changes ?? [], .cyan, empty: "No changes recorded.") }
            }
        }
    }
    var proposals: some View { Rows([Col("Proposal", 2), Col("From"), Col("When"), Col("State", 0.7)], m.records?.proposals ?? []) { [.name($0.name), .text($0.from), .text($0.when), .tone($0.state, .warn)] } }
}
