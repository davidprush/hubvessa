// The Projects tab: each project with its goal, checks and proof, and the habits that keep work honest. Only the owner agrees and finishes.
import SwiftUI
import HubvessaCore

struct ProjectsSide: View {
    @ObservedObject var m: AppModel
    var body: some View {
        SideList() {
            Head("LISTS")
            ForEach(ProjectList.allCases, id: \.self) { l in SideRow(lit: m.projectPick.list == l) { m.projectPick.list = l; m.projectPick.form = nil; m.projectPick.problem = nil } _: { Name(l.title); Spacer(minLength: 4); Note(count(l)) } }
            Head("SHOW")
            ForEach([("All", nil), ("Open", true), ("Finished", false)] as [(String, Bool?)], id: \.0) { x in SideRow(lit: m.projectPick.open == x.1) { m.projectPick.open = x.1; m.projectPick.list = .works } _: { Name(x.0); Spacer(minLength: 4); Note("\((m.board?.works ?? []).filter { x.1 == nil || ($0.finished == nil) == x.1! }.count)") } }
            Head("TRUST")
            if m.roster == nil { Note("No bots yet", .muted, size: 11) }
            ForEach((m.roster?.bots ?? []).filter { $0.missing != true }.prefix(16)) { b in
                HStack(spacing: 6) { Name(b.name); Spacer(minLength: 4); Menu { ForEach(BotTrust.allCases, id: \.self) { t in Button("\(t.title): \(t.meaning)") { m.setTrust(b, t) } } } label: { Pill(b.trust == .letGo ? .good : b.trust == .save ? .cyan : .plain, b.trust.title) }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("Trust in \(b.name)").disabled(!m.online) }.padding(.vertical, 2)
            }
        }
    }
    func count(_ l: ProjectList) -> String { guard let b = m.board else { return "" }; return switch l { case .works: "\(b.works.count)"; case .corrections: "\(b.corrections.count)"; case .review: b.reviewIsDue(at: m.clock().timeIntervalSince1970) ? "due" : "\(b.reviews.count)"; case .skills: "\(m.records?.skills.count ?? 0)" } }
}
struct ProjectsStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        let b = m.board, wait = (b?.works ?? []).filter { $0.stage == .proposed }.count, ready = (b?.works ?? []).filter { $0.stage == .ready }.count
        Pill(.accent, "\((b?.works ?? []).filter { $0.finished == nil }.count) OPEN"); if wait > 0 { Pill(.warn, "\(wait) WAIT\(wait == 1 ? "S" : "") FOR YOU") }; if ready > 0 { Pill(.good, "\(ready) READY TO FINISH") }
        Spacer()
        Btn("Ask \(HubNames.bot)") { m.askAbout(m.work.map { "the project “\($0.name)”" } ?? "a new project") }
        Btn("New project", .primary) { m.newProject() }.disabled(!m.online || !m.hubIsNew)
        InfoButton("projects", label: "Projects", m: m) {
            InfoSection("ROLES & FINISHING") {
                Para("Bots propose and record checks. You agree to a goal and finish a project.")
                Para("Each project tracks its goal, done criterion, checks, proof, and habits in one place. Only you agree to a goal and mark a project finished.")
            }
        }
    }
}
struct ProjectsTab: View {
    @ObservedObject var m: AppModel
    var body: some View {
        if m.online, m.helperVersion == nil { Panel("PROJECTS", fill: true) { Vacant("This hub needs the 2.0.0 helper", "Open Settings, Hub & Bots, and choose Update helper. Messages and the other tabs work as before.") } }
        else if m.board == nil { Panel("PROJECTS", fill: true) { if let t = m.projectPick.problem { Vacant("\(HubNames.machine) could not show this", t) } else { Waiting(m: m, title: "Reading projects", text: "This appears in a moment.") } } }
        else { switch m.projectPick.list { case .works: WorksPage(m: m); case .corrections: CorrectionsPage(m: m); case .review: ReviewPage(m: m); case .skills: SkillsPage(m: m) } }
    }
}
struct Trouble: View { @ObservedObject var m: AppModel; var body: some View { if let t = m.projectPick.problem { HStack(alignment: .top, spacing: 8) { Dot(.bad).padding(.top, 4); Note(t, .bad, wraps: true); Btn("Dismiss") { m.projectPick.problem = nil } } } } }
struct WorksPage: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Halves("projects", 0.46) {
            Panel("PROJECTS", "\(m.works.count) shown", fill: true) {
                if m.works.isEmpty { Vacant("No projects here yet", "Write down a goal and one line that says when it is done. Or ask \(HubNames.bot) to propose one.") }
                else { Rows([Col("Project", 1.6), Col("Bot", 1), Col("Checks", 0.6), Col("State", 1.4)], m.works, chosen: m.projectPick.form == nil ? m.work?.id : nil) { m.projectPick.form = nil; m.projectPick.problem = nil; m.projectPick.id = $0.id } cells: { w in [.name(w.name), .text(w.bot.or("—")), .text(w.checks.isEmpty ? "—" : "\(w.checks.filter(\.ok).count)/\(w.checks.count)"), .tone(w.stage.title, tone(w.stage))] } }
            }
            Panel("HABITS", "yours to turn on") { ScrollView { VStack(alignment: .leading, spacing: 0) { HabitList(m: m, habits: Habit.allCases.filter { !$0.isAboutBots }) } }.frame(height: 176) }
        } right: { if m.projectPick.form != nil { ProjectForm(m: m) } else if let w = m.work { WorkCard(m: m, w: w) } else { Panel("SELECTED", fill: true) { Trouble(m: m); Vacant("Nothing chosen", "A project shows its goal, its checks and what was not checked.") } } }
    }
    func tone(_ s: Work.Stage) -> Tone { switch s { case .proposed: .warn; case .agreed: .accent; case .checking: .cyan; case .ready, .finished: .good } }
}
struct WorkCard: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let w: Work
    var body: some View {
        Panel(w.name.uppercased(), w.finished.map { w.isProved ? "finished \(When.date($0)), with proof" : "finished \(When.date($0)), without proof" } ?? w.stage.title, fill: true) {
            ScrollView { VStack(alignment: .leading, spacing: 9) {
                part("Goal", w.goal); part("Problem", w.problem); part("Limits", w.limits); part("Done when", w.done)
                Head("CHECKS")
                if w.checks.isEmpty { Para("No check yet. A bot records each one with its proof.") }
                ForEach(w.checks) { c in HStack(alignment: .firstTextBaseline, spacing: 8) { Pill(c.ok ? .good : .bad, c.ok ? "passed" : "failed"); VStack(alignment: .leading, spacing: 1) { Name(c.name); Text(c.proof).font(p.label(11)).foregroundStyle(p.t2).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }; Spacer(minLength: 0) } }
                ForEach(w.unchecked) { u in HStack(alignment: .firstTextBaseline, spacing: 8) { Dot(.warn); Para(u.line) } }
            }.frame(maxWidth: .infinity, alignment: .leading) }
            Trouble(m: m)
            HStack(spacing: 8) {
                Btn("Remove", .bad) { m.removeProject(w) }; Spacer(minLength: 0)
                if w.finished != nil { Btn("Open again") { m.onWork(.reopen, w) } }
                else { Btn("Edit") { m.editProject(w) }; if w.agreed == nil { Btn("Agree to this goal", .primary) { m.onWork(.agree, w) } } else { Btn("Finish", w.stage == .ready ? .primary : .plain) { m.finish(w) } } }
            }.disabled(!m.online)
        }
    }
    @ViewBuilder func part(_ a: String, _ b: String) -> some View { if !b.isEmpty { VStack(alignment: .leading, spacing: 2) { Note(a, .muted, size: 11); Text(b).font(.ui(13)).foregroundStyle(p.tx).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) } } }
}
struct ProjectForm: View {
    @ObservedObject var m: AppModel
    var body: some View {
        let must = m.board?.has(.sayGoal) == true
        Panel(m.projectPick.editing == nil ? "NEW PROJECT" : "EDIT PROJECT", must ? "say the goal, problem and limits" : "", fill: true) {
            line("Name", "Short name", \.name); line("Goal", "What you want at the end", \.goal); line("Problem", must ? "Why you ask" : "Why you ask (may stay empty)", \.problem); line("Limits", must ? "What must not be touched" : "What must not be touched (may stay empty)", \.limits); line("Done when", "One sentence that can be checked", \.done)
            Setting("Bot") { Pick((m.projectPick.form?.bot ?? "").or("Not decided") + " ▾", label: "Bot") { Button("Not decided") { m.projectPick.form?.bot = "" }; ForEach(m.roster?.bots ?? []) { b in Button(b.name) { m.projectPick.form?.bot = b.name } } } }
            Trouble(m: m); Spacer(minLength: 0)
            HStack(spacing: 9) { Spacer(); Btn("Cancel") { m.projectPick.form = nil; m.projectPick.problem = nil }; Btn(m.projectPick.editing == nil ? "Write down" : "Keep changes", .primary) { m.keepProject() }.disabled(!m.online) }
        }
    }
    func line(_ t: String, _ h: String, _ k: WritableKeyPath<Work, String>) -> some View { VStack(alignment: .leading, spacing: 3) { Note(t, .muted, size: 11); Field(h, Binding(get: { m.projectPick.form?[keyPath: k] ?? "" }, set: { m.projectPick.form?[keyPath: k] = $0 }), mono: false) } }
}
struct CorrectionsPage: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        let l = m.board?.corrections ?? []
        Panel("CORRECTIONS", "date, mistake and fix", fill: true) {
            if l.isEmpty { Vacant("No corrections yet", "A bot logs a mistake with its fix. The second time, the fix belongs at the source: impossible, made to fail, tested, or written down.") }
            else { ScrollView { VStack(alignment: .leading, spacing: 0) { ForEach(l) { c in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Note(When.date(c.last), .muted, size: 11).frame(width: 92, alignment: .leading); VStack(alignment: .leading, spacing: 2) { Text(c.mistake).font(.ui(13, .semibold)).foregroundStyle(p.tx).fixedSize(horizontal: false, vertical: true); Para(c.fix) }
                    if c.times > 1 { Pill(c.kind == nil ? .bad : .warn, "\(c.times) times") }; if let k = c.kind { Pill(.good, k.title) }; Btn("Remove") { var q = BoardAsk(.remove, c.id); q.name = "correction"; Task { await m.tellBoard(q) } }
                }.padding(.vertical, 7).overlay(alignment: .bottom) { p.faint.frame(height: p.hair) }
            } } } }
            Trouble(m: m)
        }
    }
}
struct ReviewPage: View {
    @ObservedObject var m: AppModel
    var body: some View {
        let r = m.board?.reviews.first
        if m.board?.has(.review) != true && r == nil { Panel("WEEKLY REVIEW", "off", fill: true) { Vacant("The weekly review is off", "Turn on “\(Habit.review.title)” in Projects. Once a week the Coordinator then says what broke, was fixed, made noise, could be one, and needs you. Nothing changes without your yes."); HStack { Spacer(); Btn("Turn on", .primary) { m.setHabit(.review, true) }.disabled(!m.online); Spacer() } } }
        else if let r { Halves("review", 0.5) { part("BROKE", r.broke, .bad); part("FIXED", r.fixed, .good); part("NOISY", r.noisy, .warn) } right: { part("COULD BE ONE", r.merge, .cyan); part("ASKS YOU", r.ask, .accent); Panel("THIS REVIEW", r.by) { Pair("Written", When.date(r.at)); Pair("Reviews kept", "\(m.board?.reviews.count ?? 0)"); Para("These are suggestions. Nothing was changed by them.") } } }
        else { Panel("WEEKLY REVIEW", "due", fill: true) { Vacant("No review yet", "\(HubNames.bot) writes one when you ask, once a week at most.") } }
    }
    func part(_ t: String, _ l: [String], _ c: Tone) -> some View { Panel(t, "\(l.count)", fill: true) { Bullets(l, c, empty: "Nothing.") } }
}
struct SkillsPage: View {
    @ObservedObject var m: AppModel
    struct Gap: Identifiable { var id: String, name: String, missing: [String] }
    var body: some View {
        let b = m.board, l = (m.records?.skills ?? []).map { Gap(id: $0.path, name: $0.name, missing: SkillParts.missing($0)) }
        Halves("skills and scripts", 0.46) {
            Panel("FOUR PARTS OF A SKILL", b?.has(.ownSkills) == true ? "\(l.filter { !$0.missing.isEmpty }.count) of \(l.count) miss something" : "off", fill: true) {
                if b?.has(.ownSkills) != true { Vacant("Not looked at", "Turn on “\(Habit.ownSkills.title)” to see which skills miss when, steps, never or proof. Skills are never changed by the app.") }
                else if l.isEmpty { Vacant("No skills yet", "Each skill is a folder with a SKILL.md in hub/skills.") }
                else { Rows([Col("Skill", 1.6), Col("Missing")], l) { g in [.name(g.name), g.missing.isEmpty ? .tone("nothing", .good) : .tone(g.missing.joined(separator: ", "), .warn)] } }
            }
        } right: {
            Panel("VERSIONS OF THE LIBRARY", b?.has(.keptSkills) == true ? "on" : "off", fill: true) { Bullets((b?.skills ?? []).map { "Copy \($0.number), \(When.date($0.at)): \($0.files) files, \($0.sum.prefix(8))\($0.changed.isEmpty ? "" : ". Changed: \($0.changed.joined(separator: ", "))")" }, .cyan, empty: b?.has(.keptSkills) == true ? "The first copy is made as soon as there are skills." : "Turn on “\(Habit.keptSkills.title)” to keep a copy each time a skill changes.") }
            Panel("SCRIPTS", "\(b?.scripts.count ?? 0)", fill: true) { Bullets((b?.scripts ?? []).map { "\($0.name): \($0.does)" } + (b?.has(.scripts) == true ? (b?.byHand ?? []).map { "“\($0.name)” was done by hand \($0.times) times. Make it a script." } : []), .accent, empty: "No scripts reported yet.") }
            Panel("ROUTINES", "\(b?.routines.count ?? 0)", fill: true) { Bullets((b?.routines ?? []).map { "\($0.name), \($0.bot): \($0.when)" }, .plum, empty: "No routines reported yet.") }
        }
    }
}
