// The Telemetry tab: HubMachine's readings, builds, soaks and swap. This Mac is read by the app itself; other desk Macs are not read.
import SwiftUI
import HubvessaCore

struct TelemetryPick { var view = 0, range = 0 }
extension AppModel {
    func readTelemetry() async {
        async let mine = Task.detached { Reading.now() }.value
        let r = round
        do {
            let a = try await hub.call(Request(.telemetry))
            if r == round, let t = a.telemetry { telemetry = t }
        } catch {
            if r == round, error is Unreachable { link = .offline(error.localizedDescription) }
        }
        if demoReading == nil { thisMac = await mine } else { thisMac = demoReading }
    }
    var peak: Int { telemetry?.swap.filter { Calendar.current.isDate(Date(timeIntervalSince1970: $0.at), inSameDayAs: clock()) }.map(\.used).max() ?? telemetry?.now.swap ?? 0 }
    var activity: [(at: Double, text: String, tone: Tone)] {
        let t = telemetry
        let jobs = (t?.jobs ?? []).map { ($0.ended ?? $0.started, "\($0.name), \($0.kind) \($0.state)", $0.state == "done" ? Tone.good : $0.state == "running" ? .accent : .warn) }
        let soaks = (t?.soaks ?? []).map { ($0.changed, "\($0.project), \($0.name) \($0.state == "recording" ? "is recording" : "written")", Tone.cyan) }
        let events = (records?.history ?? []).filter { $0.source != "build records" }.prefix(20).map { ($0.when, $0.event, tone(kind: $0.kind)) }
        return (jobs + soaks + events).sorted { $0.0 > $1.0 }.prefix(40).map { (at: $0.0, text: $0.1, tone: $0.2) }
    }
}
func gigabytes(_ n: Int) -> String { String(format: "%.2f GB", Double(n) / 1_073_741_824) }
private func tone(state: String) -> Tone { state == "done" ? .good : state == "running" || state == "recording" ? .accent : state == "ended" ? .plain : .warn }
struct TelemetrySide: View {
    @ObservedObject var m: AppModel
    var body: some View {
        SideList() {
            Head("VIEWS")
            ForEach(Array(["Fleet", "Builds", "Soaks", "Swap", "Activity"].enumerated()), id: \.offset) { i, t in SideRow(lit: m.telemetryPick.view == i) { m.telemetryPick.view = i } _: { Name(t) } }
            Head("LATEST BY PROJECT")
            let jobs = m.telemetry?.jobs ?? []
            ForEach(jobs.enumerated().filter { i, j in !jobs[..<i].contains { $0.name == j.name } }.prefix(8).map(\.element)) { j in SideRow(lit: false) { m.telemetryPick.view = 1 } _: { Dot(tone(state: j.state)); Name(j.name); Spacer(minLength: 4); Note(j.state) } }
        }
    }
}
struct TelemetryStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Pill(m.online ? .good : .bad, m.online ? "\(HubNames.machine.uppercased()) REACHABLE" : "\(HubNames.machine.uppercased()) NOT CONNECTED"); if let t = m.telemetry { Pill(.accent, "UPDATED \(When.time(t.now.at)) \(When.zone)") }; Pill(.plain, "READ-ONLY")
        Spacer()
        Segments(["Now", "1 h", "24 h"], m.telemetryPick.range) { m.telemetryPick.range = $0 }
        Btn("Refresh") { Task { await m.lookAtHub(now: true) } }.disabled(!m.online)
    }
}
struct TelemetryTab: View {
    @ObservedObject var m: AppModel
    var body: some View {
        if let t = m.telemetry {
            Fits("telemetry") { switch m.telemetryPick.view {
            case 1: builds(t, whole: true)
            case 2: soaks(t)
            case 3: SwapCard(m: m, t: t)
            case 4: ActivityCard(m: m)
            default: VStack(spacing: 12) {
                Panel("FLEET", "\(HubNames.machine) and this Mac are read") { Fleet(m: m, t: t) }
                HStack(spacing: 12) { builds(t); SwapCard(m: m, t: t); ActivityCard(m: m) }
            }
            } }
        } else { Panel("TELEMETRY", "read-only", fill: true) { if m.online, m.hubProblem == nil { Vacant("Reading \(HubNames.machine)", "The first reading appears in a moment.") } else { Waiting(m: m, title: "", text: "") } } }
    }
    /// Beside the other cards there is room for the time, or for the day once it is over.
    func started(_ d: Double) -> String { Calendar.current.isDate(Date(timeIntervalSince1970: d), inSameDayAs: m.clock()) ? When.time(d) : When.short(d).split(separator: " ").prefix(2).joined(separator: " ") }
    func builds(_ t: Telemetry, whole: Bool = false) -> some View {
        Panel("BUILDS AND CHECKS", HubNames.machine, fill: true) {
            if t.jobs.isEmpty { Vacant(t.hasJobs ? "No builds on record" : "No build records set", t.hasJobs ? "Builds and tests that run on \(HubNames.machine) appear here." : "Name the job folder in sources.json on \(HubNames.machine).") }
            else { Rows([Col("Project", 1.5), Col("Job", 0.7), Col("State", 0.95), Col(whole ? "Started · \(When.zone)" : "Started", 1)], t.jobs) { [.name($0.name), .text($0.kind), .tone($0.state, tone(state: $0.state)), .text(whole ? When.short($0.started) : started($0.started))] } }
        }
    }
    func soaks(_ t: Telemetry) -> some View {
        Panel("SOAK RECORDS", "on \(HubNames.machine)", fill: true) {
            if t.soaks.isEmpty { Vacant("No soak records on \(HubNames.machine)", "Logs with soak in their name, in the folders named in sources.json, appear here.") }
            else { Rows([Col("Project", 1.3), Col("Record"), Col("State", 0.6), Col("Last written · \(When.zone)", 1), Col("Last line", 3)], t.soaks) { [.name($0.project), .text($0.name), .tone($0.state, tone(state: $0.state)), .text(When.short($0.changed)), .text($0.last)] } }
        }
    }
}
struct Fleet: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let t: Telemetry
    var body: some View {
        HStack(spacing: 10) {
            card(HubNames.machine, "hub", t.jobs.contains { $0.state == "running" } ? ("BUILD", .warn) : ("ONLINE", .good)) { meters(t.now); Meter(name: "SWAP", value: Double(t.now.swap) / Double(Reading.cap), text: "\(String(format: "%.2f", Double(t.now.swap) / 1_073_741_824)) / 2 GB", tone: t.now.swap >= Reading.cap ? .bad : .warn) }
            card("This Mac", m.mac, ("ONLINE", .good)) { if let r = m.thisMac { meters(r) }; Note("read by this app only", .muted, size: 11).frame(height: 18) }
            let configured = Self.otherMachines(t, thisMac: m.mac, hub: HubNames.machine)
            if configured.count <= 3 {
                ForEach(configured, id: \.name) { d in card(d.name, d.role, ("NOT READ", .plain)) { Para("The desk reading is not available. Reading it would need something installed there.").lineLimit(3) } }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(configured, id: \.name) { d in
                            card(d.name, d.role, ("NOT READ", .plain)) { Para("The desk reading is not available. Reading it would need something installed there.").lineLimit(3) }.frame(minWidth: 180)
                        }
                    }
                }
            }
            if configured.isEmpty { card("Other desk Macs", "", ("NOT READ", .plain)) { Para("Desk readings are not available. Reading them would need something installed there.").lineLimit(3) } }
        }.frame(height: 104)
    }
    static func otherMachines(_ t: Telemetry, thisMac: String, hub: String) -> [(name: String, role: String)] {
        let profile = HubNames.current
        var names = t.desks
        for mc in profile.displayedMachines(t.machines) where !names.contains(where: { $0.caseInsensitiveCompare(mc.name) == .orderedSame }) { names.append(mc.name) }
        return names.filter { $0.caseInsensitiveCompare(thisMac) != .orderedSame && $0.caseInsensitiveCompare(hub) != .orderedSame }.map { name in
            let r = profile.roleText(for: name, isHub: false, machines: (profile.ownMachines != nil || profile.removedMachines != nil) ? profile.displayedMachines(t.machines) : t.machines, primaryBuilder: t.primaryBuilder, fallbackBuilder: t.fallbackBuilder)
            return (name, r == "desk" ? "" : r)
        }
    }
    @ViewBuilder func meters(_ r: Reading) -> some View { Meter(name: "CPU", value: r.cpu, text: "\(Int((r.cpu * 100).rounded()))%", tone: .accent); Meter(name: "MEM", value: r.memory, text: "\(Int((r.memory * 100).rounded()))%", tone: .cyan) }
    func card<C: View>(_ n: String, _ note: String, _ s: (String, Tone), @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) { Text(n).font(p.label(12.5, .semibold)).foregroundStyle(p.tx).lineLimit(1).layoutPriority(1); Note(note, size: 11); Spacer(minLength: 2); Pill(s.1, s.0) }.frame(height: 24)
            p.faint.frame(height: p.hair); c(); Spacer(minLength: 0)
        }.padding(.horizontal, 10).padding(.vertical, 5).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(RoundedRectangle(cornerRadius: p.native ? 8 : 4).fill(p.tx.opacity(0.025))).overlay(RoundedRectangle(cornerRadius: p.native ? 8 : 4).strokeBorder(p.bd, lineWidth: p.hair))
    }
}
struct SwapCard: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let t: Telemetry
    var body: some View {
        let span = [900.0, 3600, 86400][m.telemetryPick.range], s = t.swap.filter { $0.at >= t.now.at - span }, over = t.now.swap >= Reading.cap
        Panel("\(HubNames.machine.uppercased()) SWAP", ["last 15 minutes", "last hour", "last 24 hours"][m.telemetryPick.range], fill: true) {
            HStack(spacing: 8) { fact("NOW", gigabytes(t.now.swap), over ? .bad : .warn); fact("PEAK TODAY", gigabytes(m.peak), .text); fact("CAP", "2 GB", .good) }
            Canvas { c, z in
                let top = Double(max(Reading.cap, s.map(\.used).max() ?? 0)) * 1.12
                func at(_ x: Sample) -> CGPoint { CGPoint(x: z.width * (1 - (t.now.at - x.at) / span), y: (z.height - 3) * (1 - Double(x.used) / top)) }
                var cap = Path(); let y = (z.height - 3) * (1 - Double(Reading.cap) / top); cap.move(to: CGPoint(x: 0, y: y)); cap.addLine(to: CGPoint(x: z.width, y: y))
                c.stroke(cap, with: .color(p.rd), style: StrokeStyle(lineWidth: 1, dash: [4, 3])); c.draw(Text("2 GB cap").font(p.label(10)).foregroundStyle(p.t2), at: CGPoint(x: 2, y: y + 9), anchor: .leading)
                var line = Path(), last: Sample?
                // A gap longer than a tenth of the span is left open instead of drawn as if it had been measured.
                for x in s { if let l = last, x.at - l.at < max(150, span / 10) { line.addLine(to: at(x)) } else { line.move(to: at(x)) }; last = x; c.fill(Path(ellipseIn: CGRect(x: at(x).x - 1.5, y: at(x).y - 1.5, width: 3, height: 3)), with: .color(p.am)) }
                c.stroke(line, with: .color(p.am), lineWidth: 1.8)
            }.frame(minHeight: 60, maxHeight: .infinity).accessibilityLabel("Swap over time, now \(gigabytes(t.now.swap)), peak today \(gigabytes(m.peak)), cap 2 GB")
            Note("one reading a minute while connected", .muted, size: 10.5)
        }
    }
    func fact(_ n: String, _ v: String, _ k: Tone) -> some View {
        VStack(alignment: .leading, spacing: 2) { Note(n, size: 10); Text(v).font(p.label(14, .bold)).foregroundStyle(p.tone(k)).lineLimit(1).minimumScaleFactor(0.75) }.padding(7).frame(maxWidth: .infinity, alignment: .leading).overlay(RoundedRectangle(cornerRadius: p.native ? 7 : 3).strokeBorder(p.bd, lineWidth: p.hair))
    }
}
struct ActivityCard: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        let a = m.activity
        Panel("ACTIVITY", "newest first", fill: true) {
            if a.isEmpty { Para("Nothing recorded yet.") }
            ScrollView { VStack(spacing: 0) { ForEach(a.indices, id: \.self) { i in HStack(spacing: 7) { Note(When.short(a[i].at), size: 10.5).fixedSize(); Dot(a[i].tone); Text(a[i].text).font(.ui(12)).foregroundStyle(p.t2).lineLimit(1).help(a[i].text); Spacer(minLength: 0) }.frame(height: 21) } } }
        }
    }
}
