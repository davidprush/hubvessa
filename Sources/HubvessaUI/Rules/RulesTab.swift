// The Rules tab: standing rules, approval gates and deny rules as written on HubMachine. Read-only in every stage.
import SwiftUI
import HubvessaCore

struct RulesPick { var group = 0, rule: String?, query = "" }
extension AppModel {
    func rules(_ all: [Rule]) -> [Rule] { let w = Words(rulesPick.query); return w.isEmpty ? all : all.filter { w.areIn("\($0.name)\n\($0.meaning)\n\($0.note)") } }
}
struct RulesSide: View {
    @ObservedObject var m: AppModel
    var body: some View {
        let r = m.records?.rules
        SideList("Rules change only when you say so. Nothing in this app can change one.") {
            Head("RULE GROUPS")
            ForEach(Array([("All rules", Tone.plain, r?.count ?? 0), ("Standing rules", .accent, r?.standing.count ?? 0), ("Approval gates", .warn, r?.gates.count ?? 0), ("Deny rules · always block", .bad, r?.deny.count ?? 0)].enumerated()), id: \.offset) { i, x in SideRow(lit: m.rulesPick.group == i) { m.rulesPick.group = i } _: { Dot(x.1); Name(x.0); Spacer(minLength: 4); Note("\(x.2)") } }
            Head("SEARCH · FULL-TEXT")
            Field("Search rules…", $m.rulesPick.query, mono: false)
            Head("ORDER")
            Para("1. A deny rule blocks.\n2. Otherwise an approval gate waits for you.\n3. Otherwise the action is read-only and allowed.")
            if let s = r?.source, !s.isEmpty { Head("SOURCE"); Para(s) }
        }
    }
}
struct RulesStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        if let h = m.records?.rules?.hard, !h.isEmpty { Pill(.bad, "HARD RULE · ALWAYS BLOCKS") }; Pill(.plain, "READ-ONLY")
        Spacer()
        Segments(["All", "Standing", "Gates", "Deny"], m.rulesPick.group) { m.rulesPick.group = $0 }
        Btn("Download .md") { if let r = m.records?.rules { Task { await m.save(r.path) } } }.disabled(m.records?.rules == nil || !m.online)
        Btn("Ask about a rule") { m.askAbout(m.rulesPick.rule.map { "the rule “\($0)”" } ?? "the rules") }
    }
}
struct RulesTab: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        if let r = m.records?.rules {
            Halves("rules", 0.38) {
                let g = m.rulesPick.group
                if g == 0 || g == 1 { Panel("STANDING RULES", "\(m.rules(r.standing).count)", fill: true) { table(m.rules(r.standing), "Standing rule", "What it means", "Set", .plain) } }
                if g == 0 || g == 2 { Panel("APPROVAL GATES", "wait for you", fill: true) { table(m.rules(r.gates), "Approval gate", "Waits for", "If no answer", .warn) } }
                if g == 3 { Panel("DENY RULES", "always block", fill: true) { table(m.rules(r.deny), "Deny rule", "Why", "", .plain) } }
            } right: {
                Panel("HARD RULE", "always blocks") {
                    Text(r.hard.or("None written.")).font(.ui(13.5, .bold)).foregroundStyle(p.rd).lineLimit(3).fixedSize(horizontal: false, vertical: true).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 7).fill(p.rd.opacity(0.08))).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(p.rd.opacity(0.7), lineWidth: 1))
                    if !r.hardText.isEmpty { Para(r.hardText).lineLimit(3) }
                }
                if m.rulesPick.group != 3 { Panel("DENY RULES", "win over any approval", fill: true) { ScrollView { VStack(spacing: 0) { ForEach(m.rules(r.deny)) { x in HStack(spacing: 8) { Text(x.name).font(.ui(12.5)).foregroundStyle(p.rd).lineLimit(1).help(x.name); Spacer(minLength: 4); Note(x.meaning).fixedSize() }.frame(height: 25).overlay(alignment: .bottom) { p.faint.frame(height: p.hair) } } } } } }
                Panel("WHO MAY APPROVE", fill: m.rulesPick.group == 3) { ForEach(r.approve.prefix(4)) { Pair($0.name, $0.meaning) }; Pair("Stored on", "\(HubNames.machine), read-only here") }
            }
        } else { Panel("RULES", "read-only", fill: true) { Waiting(m: m, title: "No rules on \(HubNames.machine) yet", text: "\(HubNames.bot) keeps them in hub/rules/rules.md. They appear here as soon as the file is there.") } }
    }
    @ViewBuilder func table(_ r: [Rule], _ a: String, _ b: String, _ c: String, _ k: Tone) -> some View {
        if r.isEmpty { Vacant("No matches", "Every word has to be in the rule.") }
        else { Rows([Col(a, 1.7), Col(b, 2.1), Col(c, 0.9)], r, chosen: m.rulesPick.rule) { m.rulesPick.rule = $0.id } cells: { [.name($0.name), .text($0.meaning), .tone($0.note, k)] } }
    }
}
