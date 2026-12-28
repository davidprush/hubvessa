// The Today tab: the daily checklist as written on HubMachine. The boxes are drawn, not buttons, so nothing can be checked off here.
import SwiftUI
import HubvessaCore

struct TodayPick { var day: String?, week = false, list = 0 }
extension AppModel {
    var days: [Day] { records?.days ?? [] }
    var todayDate: String { When.plain(clock()) }
    /// The chosen day, or today, even when nothing is planned for it.
    var dayDate: String { todayPick.day ?? todayDate }
    var day: Day? { days.first { $0.date == dayDate } }
    func moveDay(_ n: Int) { if let d = When.date(dayDate), let e = Calendar.current.date(byAdding: .day, value: n, to: d) { todayPick.day = When.plain(e) } }
    /// Monday to Friday of the chosen day's week, and the weekend days that have a plan.
    var week: [String] {
        guard let d = When.date(dayDate) else { return [] }
        let back = (Calendar(identifier: .gregorian).component(.weekday, from: d) + 5) % 7
        return (0..<7).compactMap { i in Calendar.current.date(byAdding: .day, value: i - back, to: d).map(When.plain) }.enumerated().filter { i, x in i < 5 || x == dayDate || days.contains { $0.date == x } }.map(\.element)
    }
}
struct TodaySide: View {
    @ObservedObject var m: AppModel
    var body: some View {
        SideList("The checklist is kept on \(HubNames.machine), so it is the same on every desk Mac. It is read-only here.") {
            Head("DAYS")
            ForEach(m.week, id: \.self) { d in
                let x = m.days.first { $0.date == d }
                SideRow(lit: d == m.dayDate) { m.todayPick.day = d } _: { Dot(d == m.todayDate ? .accent : x.map { $0.done == $0.items.count } == true ? .good : .plain); Name(When.weekday(d)); Spacer(minLength: 4); Note(x.map { "\($0.done) / \($0.items.count)" } ?? "no plan", x == nil ? .muted : .plain) }
            }
            Head("LISTS")
            let w = m.days.filter { m.week.contains($0.date) }
            ForEach(Array([("Whole day", m.day?.items.count ?? 0), ("Still open", (m.day?.items.count ?? 0) - (m.day?.done ?? 0)), ("This week", w.reduce(0) { $0 + $1.items.count }), ("Waiting on me", m.day?.decisions.count ?? 0), ("Waiting on \(HubNames.bot)", m.day?.waiting.count ?? 0)].enumerated()), id: \.offset) { i, x in
                SideRow(lit: m.todayPick.list == i) { m.todayPick.list = i } _: { Name(x.0); Spacer(minLength: 4); Note("\(x.1)") }
            }
        }
    }
}
struct TodayStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Pill(.accent, When.weekday(m.dayDate).uppercased()); if let d = m.day { Pill(.good, "\(d.done) OF \(d.items.count) DONE") }; Pill(.plain, "READ-ONLY IN STAGES 1–3")
        Spacer()
        Segments(["Day", "Week"], m.todayPick.week ? 1 : 0) { m.todayPick.week = $0 == 1 }
        Btn("←") { m.moveDay(-1) }.accessibilityLabel("Day before"); Btn("Today") { m.todayPick.day = nil }; Btn("→") { m.moveDay(1) }.accessibilityLabel("Day after")
        Btn("Download .md") { if let d = m.day { Task { await m.save(d.path) } } }.disabled(m.day == nil || !m.online)
    }
}
struct TodayTab: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        if m.records == nil || m.days.isEmpty { Panel("TODAY", "read-only", fill: true) { Waiting(m: m, title: "No daily plan on \(HubNames.machine) yet", text: "\(HubNames.bot) keeps one file a day in hub/plans/daily. It appears here as soon as one is there.") } }
        else if m.todayPick.week { WeekCard(m: m, tall: true) }
        else {
            Halves("today", 0.46) {
                Panel(title, m.day.map { d in "checklist" + (d.unread.map { " · \($0.count) heading\($0.count == 1 ? "" : "s") not shown" } ?? "") } ?? "", fill: true) {
                    if let l = lines, !l.isEmpty { ScrollView { VStack(spacing: 0) { ForEach(l.indices, id: \.self) { Line(item: l[$0].0, box: l[$0].1) } } } }
                    else { Vacant(m.day == nil ? "No plan for \(When.weekday(m.dayDate))" : "Nothing in this list", m.day == nil ? "Choose another day on the left." : "Choose another list on the left.") }
                }
                Panel("NEXT", "first open item") { Text(m.day?.items.first { !$0.done }?.text ?? "Nothing open").font(.ui(15, .semibold)).foregroundStyle(p.tx).lineLimit(1).frame(height: 26) }
            } right: {
                WeekCard(m: m, tall: false)
                Panel("DECISIONS WAITING ON YOU", "\(m.day?.decisions.count ?? 0)") { ForEach((m.day?.decisions ?? []).prefix(3), id: \.self) { t in HStack(spacing: 7) { Dot(.warn); Text(t).font(.ui(12)).foregroundStyle(p.t2).lineLimit(1).help(t) } }; if m.day?.decisions.isEmpty != false { Para("None.") } }
                Panel("DAILY NOTE", "from \(HubNames.bot)") { Para(m.day?.note.or("No note for this day.") ?? "No note for this day.").lineLimit(3) }
                Panel("LOG", When.weekday(m.dayDate), fill: true) { Bullets(m.day?.log ?? [], .cyan, empty: "Nothing logged.") }
            }
        }
    }
    var title: String { m.dayDate == m.todayDate ? "TODAY'S PLAN" : "PLAN · \(When.weekday(m.dayDate).uppercased())" }
    /// The items of the chosen list, and whether each has a box.
    var lines: [(PlanItem, Bool)]? {
        guard let d = m.day else { return nil }
        func plain(_ t: [String]) -> [(PlanItem, Bool)] { t.map { (PlanItem(text: $0, note: "", done: false), false) } }
        switch m.todayPick.list {
        case 1: return d.items.filter { !$0.done }.map { ($0, true) }
        case 2: return m.days.filter { m.week.contains($0.date) }.flatMap { x in x.items.map { (PlanItem(text: $0.text, note: When.weekday(x.date), done: $0.done), true) } }
        case 3: return plain(d.decisions)
        case 4: return plain(d.waiting)
        default: return d.items.map { ($0, true) }
        }
    }
    struct Line: View {
        @Environment(\.pal) private var p
        let item: PlanItem, box: Bool
        var body: some View {
            HStack(spacing: 9) {
                if box { RoundedRectangle(cornerRadius: p.native ? 3.5 : 0).strokeBorder(item.done ? p.ac : p.t2, lineWidth: 1.3).background(RoundedRectangle(cornerRadius: p.native ? 3.5 : 0).fill(item.done ? p.ac.opacity(p.native ? 1 : 0) : .clear)).frame(width: 13, height: 13).overlay { if item.done { if p.native { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white) } else { p.ac.frame(width: 7, height: 7) } } } } else { Dot(.warn) }
                Text(item.text).font(.ui(13)).strikethrough(item.done).foregroundStyle(item.done ? p.mu : p.tx).lineLimit(1).layoutPriority(1).help(item.text); Spacer(minLength: 8); Note(item.note).truncationMode(.middle).layoutPriority(-1).help(item.note)
            }.frame(height: 28).overlay(alignment: .bottom) { p.faint.frame(height: p.hair) }.accessibilityElement(children: .ignore).accessibilityLabel(item.text).accessibilityValue(box ? item.done ? "done" : "open" : "")
        }
    }
}
struct WeekCard: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let tall: Bool
    var body: some View {
        Panel("WEEK", "\(When.weekday(m.week.first ?? "")) – \(When.weekday(m.week.last ?? ""))", fill: tall) {
            HStack(spacing: 7) { ForEach(m.week, id: \.self) { d in
                let on = d == m.dayDate, items = m.days.first { $0.date == d }?.items ?? []
                Button { m.todayPick.day = d } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(When.weekday(d).uppercased()).font(p.label(10.5, .semibold)).foregroundStyle(on ? p.ac : p.mu).lineLimit(1)
                        ForEach(items.prefix(tall ? 12 : 3).indices, id: \.self) { i in HStack(spacing: 5) { (items[i].done ? p.gn : p.cy).frame(width: 2); Text(items[i].text).font(.ui(tall ? 12.5 : 11)).foregroundStyle(p.t2).lineLimit(tall ? 3 : 2).multilineTextAlignment(.leading) }.fixedSize(horizontal: false, vertical: true) }
                        Spacer(minLength: 0)
                    }.padding(7).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(RoundedRectangle(cornerRadius: p.native ? 8 : 4).fill(on ? p.ac.opacity(0.08) : p.tx.opacity(0.025))).overlay(RoundedRectangle(cornerRadius: p.native ? 8 : 4).strokeBorder(on ? p.ac.opacity(0.7) : p.bd, lineWidth: on ? 1 : p.hair)).clipped().contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityElement(children: .combine)
            } }.frame(height: tall ? nil : 138)
        }
    }
}
