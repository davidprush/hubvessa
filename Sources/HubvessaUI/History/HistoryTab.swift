// The History tab: recorded events, decisions sent in Messages, and HubMachine's builds. Append-only, so it offers no edit and no delete.
import SwiftUI
import HubvessaCore

struct HistoryPick { var kind = 0, project: String?, entry: String?, query = "", changes = false }
extension AppModel {
    static let kinds = ["All kinds", "Decisions", "Builds", "Soaks"]
    var entries: [Entry] {
        (historyFound ?? records?.history ?? []).filter { e in
            (historyPick.project == nil || e.project == historyPick.project) && (!historyPick.changes || ["rule", "skill", "roadmap", "standard", "plan", "decision", "release"].contains(e.kind))
                && (historyPick.kind == 0 || (historyPick.kind == 1 && e.kind == "decision") || (historyPick.kind == 2 && ["build", "check", "release"].contains(e.kind)) || (historyPick.kind == 3 && e.kind == "soak"))
        }
    }
    var entry: Entry? { entries.first { $0.id == historyPick.entry } ?? entries.first }
    func searchHistory() {
        historyTask?.cancel()
        let t = historyPick.query.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { historyFound = nil; return }
        historyTask = Task { try? await Task.sleep(for: .milliseconds(250)); guard !Task.isCancelled else { return }; var q = Request(.history); q.text = t; let a = await ask(q); if !Task.isCancelled, let e = a?.entries { historyFound = e } }
    }
}
func tone(kind: String) -> Tone { switch kind { case "rule": .bad; case "decision": .plum; case "release", "check": .good; case "standard", "roadmap": .warn; case "soak": .cyan; default: .accent } }
struct HistorySide: View {
    @ObservedObject var m: AppModel
    var body: some View {
        SideList("History is append-only. Entries are never edited or deleted from the app.") {
            Head("SEARCH · FULL-TEXT")
            Field("Search history…", Binding(get: { m.historyPick.query }, set: { m.historyPick.query = $0; m.searchHistory() }), mono: false)
            Head("FILTER")
            ForEach(AppModel.kinds.indices, id: \.self) { i in SideRow(lit: m.historyPick.kind == i) { m.historyPick.kind = i } _: { Name(AppModel.kinds[i]) } }
            Head("PROJECTS")
            SideRow(lit: m.historyPick.project == nil) { m.historyPick.project = nil } _: { Name("All projects") }
            ForEach(Set((m.records?.history ?? []).map(\.project)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self) { x in SideRow(lit: m.historyPick.project == x) { m.historyPick.project = x } _: { Name(x); Spacer(minLength: 4); Note("\(m.records?.history.filter { $0.project == x }.count ?? 0)") } }
        }
    }
}
struct HistoryStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Pill(.accent, "\(m.historyFound?.count ?? m.records?.entries ?? 0) \(m.historyFound == nil ? "ENTRIES" : "FOUND")"); Pill(.plain, "NEWEST FIRST"); Pill(.good, "APPEND-ONLY")
        Spacer()
        Segments(["Timeline", "Changes"], m.historyPick.changes ? 1 : 0) { m.historyPick.changes = $0 == 1 }
        Btn("Download log") { if let l = m.records?.logs.last { Task { await m.save(l) } } }.disabled(m.records?.logs.isEmpty != false || !m.online).help("Copies the newest history file from \(HubNames.machine)")
    }
}
struct HistoryTab: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        if m.records?.history.isEmpty != false { Panel("HISTORY", "read-only", fill: true) { Waiting(m: m, title: "No history yet", text: "Decisions sent in Messages, \(HubNames.machine)'s builds and the files in hub/history are listed here.") } }
        else {
            Halves("history") {
                Panel("HISTORY", (m.records?.entries ?? 0) > (m.records?.history.count ?? 0) ? "newest \(m.records!.history.count); search covers all" : "decisions, builds, soaks, rules", fill: true) {
                    if m.entries.isEmpty { Vacant("No matches", "Choose another filter, or search for other words.") }
                    else { Rows([Col("When · \(When.zone)", 1.35), Col("Project", 1.1), Col("Kind", 0.85), Col("Event", 2.6), Col("By", 0.9)], m.entries, chosen: m.entry?.id) { m.historyPick.entry = $0.id } cells: { [.text(When.short($0.when)), .text($0.project), .pill($0.kind, tone(kind: $0.kind)), .name($0.event), .text($0.by)] } }
                }
            } right: {
                Panel("SELECTED ENTRY", m.entry?.kind ?? "") {
                    Pair("When", m.entry.map { "\(When.short($0.when)) \(When.zone)" } ?? "—"); Pair("By", m.entry?.by.or("—") ?? "—"); Pair("Project", m.entry?.project ?? "—"); Pair("Recorded in", m.entry?.source ?? "—")
                    if let t = m.entry { Para(t.text.or(t.event)).lineLimit(5).textSelection(.enabled) }
                }
                Panel("LINKED") { if let l = m.entry?.links, !l.isEmpty { Wrap { ForEach(l.prefix(5), id: \.self) { Pill(.cyan, String($0.prefix(34))) } } } else { Para("Nothing linked.") } }
                Panel("ENTRIES BY DAY", "last 7 days", fill: true) { Bars(m: m) }
            }
        }
    }
}
struct Bars: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        let days = (0..<7).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: m.clock()) }, n = days.map { d in m.entries.filter { Calendar.current.isDate(Date(timeIntervalSince1970: $0.when), inSameDayAs: d) }.count }, top = max(1, n.max() ?? 1)
        HStack(alignment: .bottom, spacing: 7) { ForEach(days.indices, id: \.self) { i in VStack(spacing: 4) {
            GeometryReader { g in VStack { Spacer(minLength: 0); RoundedRectangle(cornerRadius: 3).fill(p.ac.opacity(0.8)).frame(height: max(2, g.size.height * CGFloat(n[i]) / CGFloat(top))) } }
            Note(days[i].formatted(.dateTime.day()), size: 10.5)
        }.accessibilityElement(children: .ignore).accessibilityLabel("\(days[i].formatted(.dateTime.month().day())), \(n[i]) entries") } }.frame(maxHeight: 130)
    }
}
