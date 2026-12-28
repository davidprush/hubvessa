// Settings, Hub & Bots: build the hub, see its bots, give them a way in, and move the hub to another Mac.
import SwiftUI
import HubvessaCore

struct HubStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Pill(.accent, "\(HubNames.machine.uppercased())"); if let c = m.botInfo?.card { Pill(c.refusal() == nil ? .good : .warn, c.state == .live ? c.pause == nil ? "IN USE" : "PAUSED" : c.state.rawValue.uppercased()) }; if m.isBusy { Pill(.warn, "WORKING") }
        Spacer()
        Segments(HubPart.allCases.map(\.title), m.hubPart.rawValue) { m.hubPart = HubPart(rawValue: $0)!; if !m.isBusy { m.hubTask = HubTask() } }
    }
}
struct HubPage: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Group { switch m.hubPart { case .hub: HubHome(m: m); case .bots: BotsPage(m: m); case .ways: WaysPage(m: m); case .move: MovePage(m: m) } }.task(id: "\(m.online) \(m.helperVersion ?? "")") { await m.loadBots() }
    }
}
/// What was done, what it showed, and what went wrong.
struct TaskView: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let empty: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let t = m.hubTask.problem { HStack(alignment: .top, spacing: 8) { Dot(.bad).padding(.top, 4); Text(t).font(.ui(12.5)).foregroundStyle(p.rd).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) } }
            if let d = m.hubTask.doing { HStack(spacing: 8) { ProgressView().controlSize(.small); Note(d, .accent).truncationMode(.middle) } }
            if let g = m.hubTask.progress, g.total > 1 { GeometryReader { r in Capsule().fill(p.tx.opacity(0.12)).overlay(alignment: .leading) { Capsule().fill(p.ac).frame(width: max(5, r.size.width * Double(g.done) / Double(g.total))) } }.frame(height: 5).accessibilityLabel("\(g.done) of \(g.total) files") }
            if m.hubTask.steps.isEmpty, m.hubTask.doing == nil, m.hubTask.problem == nil { Para(empty) }
            ScrollView { VStack(alignment: .leading, spacing: 7) { ForEach(m.hubTask.steps) { s in HStack(alignment: .firstTextBaseline, spacing: 8) { Dot(s.ok ? .good : .bad); Text(s.name).font(.ui(12.5, .semibold)).foregroundStyle(p.tx).frame(width: 110, alignment: .leading); Para(s.proof) } } } }
        }
    }
}
struct HubHome: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Halves("hub", 0.46) {
            Panel("HUB BUILDER", m.hubForm.here ? "on this Mac" : "on another Mac") { HubFormView(m: m); HStack(spacing: 9) { Spacer(minLength: 0); Btn(m.isBusy ? "Working…" : "Build hub", .primary) { ask() }.disabled(m.isBusy) } }
            Panel("THIS HUB", m.online ? "connected" : "not connected", fill: true) {
                let c = m.botInfo?.card
                if !m.online { Vacant("No hub is connected", "Build one above, or open Connection to reach one that is there.") }
                else if !m.hubIsNew { Para("This hub's helper is from before 2.0.0. Messages work as before. To see bots, projects and moves, bring it up to date. The helper it has now is kept beside the new one."); HStack { Spacer(); Btn("Update helper", .primary) { m.updateHub() }.disabled(m.isBusy) } }
                else {
                    Pair("Called", HubNames.machine); Pair("Coordinator", m.roster?.coordinator?.name ?? HubNames.bot); Pair("Helper", m.helperVersion ?? "—"); Pair("Number of moves", c.map { "\($0.generation - 1)" } ?? "not set up yet"); Pair("Limits for builds", c.map { "swap under \($0.guards.swap >> 30) GB, \($0.guards.disk >> 30) GB free" } ?? "—"); Pair("Models", "none run here", .good)
                    if m.botInfo?.oldSoak == true { HStack(spacing: 9) { Dot(.warn); Para("The rules still say 72-hour soaks."); Btn("Change to 24 hours") { m.dialog = Dialog(title: "Change the soak rule to 24 hours?", text: "Lines about soaks in hub/rules/rules.md that say 72 hours will say 24 hours. The earlier file is kept in backups.", ok: "Change rule") { Task { await m.tellBots(BotAsk(.soak)) } } } } }
                    Spacer(minLength: 0); HStack(spacing: 9) { Spacer(); if c == nil { Btn("Set up what is missing") { m.updateHub() }.disabled(m.isBusy) }; Btn("Check hub") { m.checkHub() }.disabled(m.isBusy) }
                }
            }
        } right: { Panel("STEPS", m.isBusy ? "under way" : "", fill: true) { TaskView(m: m, empty: "Building a hub places the helper, makes the folders, starts the store and the connector, and shows a check of each step here. Nothing that is there already is replaced.") } }
    }
    func ask() {
        let f = m.hubForm, name = f.here ? "this Mac" : f.host
        m.dialog = Dialog(title: "Build a hub on \(name.isEmpty ? "that Mac" : name)?", text: "Hubvessa puts its helper in ~/Hubvessa on \(f.here ? "this Mac" : "that Mac") and starts the hub connector there. A hub that is there already keeps its messages and settings. This copy of Hubvessa then uses that hub.", ok: "Build hub") { Task { _ = await m.buildFromForm() } }
    }
}
struct HubFormView: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Setting("Where") { Segments(["This Mac", "Another Mac"], m.hubForm.here ? 0 : 1) { m.hubForm.here = $0 == 0 } }
        if !m.hubForm.here { Setting("Address, account") { Field("name.local or address", $m.hubForm.host).frame(width: 176); Field("same account", $m.hubForm.account).frame(width: 116) }; Para("Turn on Remote Login there first, and let this Mac log in with its key.") }
        Setting("Call the hub") { Field(m.hubForm.here ? m.mac : "the Mac's name", $m.hubForm.machine, mono: false).frame(width: 220) }
        Setting("Coordinator") { Field(HubNames.bot, $m.hubForm.coordinator, mono: false).frame(width: 220) }
    }
}
struct BotsPage: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        Halves("bots", 0.36) {
            Panel("ACTIVE BOTS", m.roster?.reported.map { "reported \(When.day($0).lowercased())" } ?? "not reported yet", fill: true) {
                if let r = m.roster {
                    ScrollView { VStack(spacing: 0) { ForEach(r.bots.sorted { ($0.role == .coordinator ? 0 : 1, $0.name) < ($1.role == .coordinator ? 0 : 1, $1.name) }) { row($0) } } }
                    if !r.waiting.isEmpty { HStack(spacing: 9) { Dot(.warn); Para("\(r.waiting.count) suggested role\(r.waiting.count == 1 ? " waits" : "s wait") for you."); Btn("Confirm all", .primary) { Task { await m.tellBots(BotAsk(.confirm)) } }.disabled(!m.online) } }
                } else { Vacant("No bots yet", "Give \(HubNames.bot) its way in. It then reports every active bot here, and you confirm the roles.") }
                if let t = m.hubTask.problem { Note(t, .bad, wraps: true) }
                HStack(spacing: 9) { Field("Name of another bot", $m.hubForm.newBot, mono: false) { m.addBot() }; Btn("Add bot") { m.addBot() }.disabled(m.hubForm.newBot.trimmingCharacters(in: .whitespaces).isEmpty || !m.online) }
            }
        } right: {
            Panel("ONE COORDINATOR", m.roster?.coordinator?.name ?? "") { Para("You write to the Coordinator, and it brings in the others. Name one with @ in a message when it is meant for that bot. Another bot takes the place only when you say so.") }
            Panel("HABITS FOR BOTS", "off unless you turn them on") { HabitList(m: m, habits: Habit.allCases.filter(\.isAboutBots)) }
            Panel("WHAT WAS SEEN", fill: true) { Bullets(seen, .warn, empty: "Nothing to point out.") }
        }.task { await m.loadBoard() }
    }
    var seen: [String] {
        guard let b = m.board else { return [] }; var s: [String] = []; let n = m.roster?.bots.filter { $0.missing != true }.count ?? 0
        if b.has(.fewBots), n > 15 { s.append("\(n) bots are on the list. More than 15 is a crowd; ask which could be one.") }
        if b.has(.events) { s += b.routines.filter { $0.minutes != nil }.map { "\($0.name) runs \($0.when). Can an event wake it instead?" } }
        return s + (m.roster?.bots ?? []).filter { $0.missing == true }.map { "\($0.name) was not in the last report. Remove it if it is retired." }
    }
    func row(_ b: Bot) -> some View {
        HStack(spacing: 10) {
            Dot(b.role == .coordinator ? .accent : b.isWorking(at: Date().timeIntervalSince1970) ? .good : .plain)
            VStack(alignment: .leading, spacing: 1) { Name(b.name); Note(b.about.or("no description"), .muted, size: 11).help(b.about) }.frame(maxWidth: .infinity, alignment: .leading)
            Note(b.presence(at: Date().timeIntervalSince1970), .muted, size: 11).fixedSize()
            Pick((b.role?.title ?? "\(b.suggested?.title ?? "Role")?") + " ▾", label: "Role of \(b.name)") { ForEach(BotRole.allCases, id: \.self) { r in Button(r.title) { m.setRole(b, r) } } }
            Pick("⋯", label: "More about \(b.name)") { Button("Give it a way in…") { m.hubPart = .ways; m.hubForm.keyBot = b.id; m.invite(b) }; if m.botInfo?.links?.contains(b.id) == true { Button("Take its key back") { Task { await m.tellBots(BotAsk(.unlink, b.id)) } } }; if b.role != .coordinator { Button("Remove from this hub…") { m.forget(b) } } }
        }.padding(.vertical, 5).overlay(alignment: .bottom) { p.faint.frame(height: p.hair) }.disabled(!m.online)
    }
}
struct HabitList: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let habits: [Habit]
    var body: some View {
        ForEach(habits) { h in
            let on = m.board?.has(h) == true
            HStack(alignment: .center, spacing: 9) {
                VStack(alignment: .leading, spacing: 0) { Name(h.title); Text(h.effect).font(.ui(11)).foregroundStyle(p.mu).lineLimit(2).fixedSize(horizontal: false, vertical: true) }.frame(maxWidth: .infinity, alignment: .leading)
                Button { m.setHabit(h, !on) } label: { Pill(on ? .good : .muted, on ? "on" : "off").contentShape(Rectangle()) }.buttonStyle(.plain).disabled(m.board == nil || !m.online).accessibilityLabel(h.title).accessibilityValue(on ? "on" : "off")
            }.padding(.vertical, 2)
        }
    }
}
struct WaysPage: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        let i = m.botInfo, c = i?.card, bots = m.roster?.bots ?? []
        Halves("ways in", 0.42) {
            Panel("A · HUB CONNECTOR", c?.connector == true ? "on" : "off") {
                Setting("Bots may use the hub's own tools") { toggle("Hub connector", c?.connector == true) { m.setAccess(connector: !(c?.connector == true)) } }
                Para("Messages, bots, projects and records only. No shell, no other files. It listens on \(HubNames.machine) itself and on its Tailscale address, never on the open network.")
                Pair("Address", i?.address ?? "—").textSelection(.enabled)
                Setting("Way in for") { Pick((bots.first { $0.id == m.hubForm.keyBot }?.name ?? "Choose a bot") + " ▾", label: "Bot") { ForEach(bots) { b in Button(b.name) { m.hubForm.keyBot = b.id; m.hubTask.invite = nil } } }; Btn(i?.links?.contains(m.hubForm.keyBot) == true ? "New key" : "Make key", .primary) { if let b = bots.first(where: { $0.id == m.hubForm.keyBot }) { m.invite(b) } }.disabled(!bots.contains { $0.id == m.hubForm.keyBot } || c?.connector != true) }
                Pair("Bots with a key", (i?.links ?? []).map { k in bots.first { $0.id == k }?.name ?? k }.joined(separator: ", ").or("none"))
            }
            Panel("B · FULL SHELL", c?.shell == true ? "on" : "off", fill: true) {
                Setting("Bots with a key may log in here") { toggle("Full shell", c?.shell == true) { m.setAccess(shell: !(c?.shell == true)) } }
                Para("A shell can do whatever the hub's account can. It is off on a new hub.")
                if c?.shell == true {
                    HStack(spacing: 8) { Field("The bot's public key: ssh-ed25519 …", $m.hubForm.key) { m.addShellKey() }; Btn("Add key") { m.addShellKey() }.disabled(m.hubForm.key.isEmpty || !bots.contains { $0.id == m.hubForm.keyBot }) }
                    ForEach(i?.shellKeys ?? [], id: \.self) { k in HStack { Name(bots.first { $0.id == k }?.name ?? k); Spacer(); Btn("Remove") { Task { await m.tellBots(BotAsk(.dropKey, k)) } } } }
                }
                if let n = i?.otherKeys, n > 0 { Note("\(n) more key\(n == 1 ? "" : "s") can log in there. Hubvessa did not add \(n == 1 ? "it" : "them") and never changes \(n == 1 ? "it" : "them").", .warn, size: 11.5, wraps: true) }
            }
        } right: {
            if let t = m.hubTask.invite { Panel("FOR THE BOT", "shown once", chosen: true) { ScrollView { Text(t).font(p.label(11)).foregroundStyle(p.tx).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 190); HStack(spacing: 9) { Spacer(); Btn("Hide") { m.hubTask.invite = nil }; Btn("Copy", .primary) { m.copyInvite() } } } }
            Panel("WAKE ON NEW MESSAGES", i?.wakes == nil ? "off" : "on", fill: true) {
                if let h = i?.wakes { Pair("Webhook", h); Pair("State", m.wake.map { $0.rawValue } ?? "—"); Para("Each new message from you, also one with only files, is sent there once, with a signature. At most 150 an hour."); HStack { Spacer(); Btn("Turn off") { m.setWake(on: false) } } }
                else { Para("Give the Coordinator's webhook, and it wakes when you write. Without one it looks for messages by itself."); Field("https:// address", $m.hubForm.webhook); SecureLine("Key of the webhook", $m.hubForm.secret); Setting("Send the key as") { Segments(["Signature", "Bearer"], m.hubForm.bearer ? 1 : 0) { m.hubForm.bearer = $0 == 1 } }; HStack { Spacer(); Btn("Turn on", .primary) { m.setWake(on: true) }.disabled(m.hubForm.webhook.isEmpty || m.hubForm.secret.isEmpty) } }
                if let t = m.hubTask.problem { Note(t, .bad, wraps: true) }
            }
        }.disabled(!m.online || !m.hubIsNew)
    }
    func toggle(_ n: String, _ on: Bool, _ f: @escaping () -> Void) -> some View { Button(action: f) { Pill(on ? .good : .muted, on ? "on" : "off").contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(n).accessibilityValue(on ? "on" : "off") }
}
/// A field whose text is not shown.
struct SecureLine: View {
    @Environment(\.pal) private var p
    let hint: String
    @Binding var text: String
    init(_ h: String, _ t: Binding<String>) { hint = h; _text = t }
    var body: some View { SecureField("", text: $text, prompt: Text(hint).foregroundStyle(p.mu)).textFieldStyle(.plain).font(p.label(12)).foregroundStyle(p.tx).accessibilityLabel(hint).padding(.horizontal, 10).frame(height: 28).background(RoundedRectangle(cornerRadius: p.native ? 7 : 5).fill(p.field)).overlay(RoundedRectangle(cornerRadius: p.native ? 7 : 5).strokeBorder(p.native ? p.bd : p.bs, lineWidth: p.hair)) }
}
struct MovePage: View {
    @ObservedObject var m: AppModel
    var body: some View {
        let j = m.move, e = m.ends
        Halves("move", 0.46) {
            Panel("MOVE HUB", "from \(HubNames.machine)") {
                Setting("To") { Segments(["This Mac", "Another Mac"], m.hubForm.moveHere ? 0 : 1) { m.hubForm.moveHere = $0 == 0 } }
                if !m.hubForm.moveHere { Setting("Address, account") { Field("name.local or address", $m.hubForm.moveHost).frame(width: 176); Field("same account", $m.hubForm.moveAccount).frame(width: 116) } }
                Setting("Keep the old hub, read-only") { Segments(["14 days", "30 days", "90 days"], [14, 30, 90].firstIndex(of: m.hubForm.days) ?? 0) { m.hubForm.days = [14, 30, 90][$0] } }
                Setting("Take project folders along") { Button { m.hubForm.carry.toggle() } label: { Pill(m.hubForm.carry ? .good : .muted, m.hubForm.carry ? "yes" : "no").contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Take project folders along").accessibilityValue(m.hubForm.carry ? "yes" : "no") }
                HStack { Spacer(); Btn(m.isBusy ? "Working…" : "Move hub…", .primary) { m.askToMove() }.disabled(m.isBusy || !m.online || !m.hubIsNew || (j != nil && j?.phase != .done)) }
            }
            Panel("LAST MOVE", j.map { When.date($0.started) } ?? "none", fill: true) {
                if let j, let e {
                    Pair("From, to", "\(e.from.name) → \(e.to.name)"); Pair("Files", "\(j.files), \(When.size(j.bytes))"); Pair("SHA-256 of the list", j.seal.isEmpty ? "—" : "\(j.seal.prefix(16))…")
                    if j.phase == .done { Pair("Old hub kept until", j.keepUntil.map { When.date($0) } ?? "—"); Para("Going back at once works while the new hub has nothing new. After that, move it back the same way."); HStack { Spacer(); Btn("Go back") { m.dialog = Dialog(title: "Go back to \(e.from.name)?", text: "\(e.from.name) becomes the hub again and \(e.to.name) keeps a read-only copy.", ok: "Go back") { Task { await m.undoMove() } } }.disabled(m.isBusy) } }
                    else { HStack(alignment: .top, spacing: 8) { Dot(.warn).padding(.top, 4); Para("This move was cut off. Hubvessa finishes it or goes back to \(e.from.name), so that one hub is in use.") }; HStack { Spacer(); Btn("Put it right", .primary) { Task { await m.finishMove() } }.disabled(m.isBusy) } }
                } else { Vacant("The hub has not moved", "It stays where it is until you move it.") }
            }
        } right: { Panel("STEPS", m.isBusy ? "under way" : "", fill: true) { TaskView(m: m, empty: "1. The hub is paused.\n2. Everything is copied, and every file is read again and compared by SHA-256.\n3. The other Mac becomes the hub and is tested with a message and a file.\n4. The old hub stays as a read-only copy.\n\nIf anything stops half way, one hub stays in use.") } }
    }
}
