// The Settings tab: only what messaging needs. Rows about later parts say so.
import SwiftUI
import HubvessaCore

struct SettingsSide: View {
    @ObservedObject var m: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Head("SECTIONS")
            ForEach(AppModel.sections, id: \.self) { s in SideRow(lit: m.section == s) { m.section = s } _: { Name(s) } }
            Spacer(minLength: 0)
        }
    }
}
struct SettingsStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        if m.section == AppModel.librarySection { LibraryStrip(m: m) }
        else if m.section == AppModel.hubSection { HubStrip(m: m) }
        else { usual }
        InfoButton("settings", label: "Settings", m: m) {
            InfoSection("STORAGE") {
                Para("Settings live on this Mac. Messages and attachments live on \(HubNames.machine). An export is a copy you keep.")
            }
            Divider()
            InfoSection("ACCESS") {
                VStack(spacing: 0) {
                    Pair("Messages", "read and send")
                    Pair("Roadmap", "read-only")
                    Pair("Today", "read-only")
                    Pair("History", "read-only")
                    Pair("Files", "read-only, download")
                    Pair("Edits", "only with your approval")
                }
            }
            Divider()
            InfoSection("PRIVACY AND RULES") {
                infoLine(.bad, "No local models on \(HubNames.machine), ever.")
                infoLine(.good, "Search over messages is plain full-text search.")
                infoLine(.good, "No browser window is needed on the desk Macs.")
                infoLine(.good, "No outside API keys. There are none to turn on.")
                Pair("Version", "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? HelperVersion.current) (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "source"))")
            }
        }
    }
    @ViewBuilder private var usual: some View {
        Pill(.accent, "THIS MAC · \(m.mac.uppercased())")
        switch m.link { case .online: Pill(.good, "\(HubNames.machine.uppercased()) REACHABLE"); case .looking: Pill(.warn, "CONNECTING"); case .offline: Pill(.bad, "\(HubNames.machine.uppercased()) NOT CONNECTED") }
        Spacer()
        Btn(m.link == .looking ? "Testing…" : "Test connection") { m.reconnect() }.disabled(m.link == .looking || m.sending != nil)
    }
    private func infoLine(_ t: Tone, _ s: String) -> some View { HStack(alignment: .firstTextBaseline, spacing: 6) { Dot(t); Para(s) } }
}
struct SettingsTab: View {
    @ObservedObject var m: AppModel
    var body: some View { if m.section == AppModel.librarySection { LibraryPage(m: m) } else if m.section == AppModel.hubSection { HubPage(m: m) } else if m.section == AppModel.machinesSection { MachineSetupView(m: m).frame(maxWidth: 720).frame(maxWidth: .infinity, alignment: .topLeading) } else { usual } }
    private var usual: some View {
        GeometryReader { g in
            HStack(spacing: 12) {
                Fits("settings, left") { VStack(spacing: 12) {
                    Panel("APPEARANCE", chosen: m.section == "Appearance") {
                        Setting("Theme") { Segments(Preferences.Look.allCases.map(\.title), Preferences.Look.allCases.firstIndex(of: m.prefs.look)!) { m.setLook(Preferences.Look.allCases[$0]) } }
                        Para("System, the default, follows macOS. HUDdy and HUDdy Slate are optional.")
                        Pair("Text size", "default")
                    }
                    ConnectionCard(m: m)
                    Spacer(minLength: 0)
                } }.frame(width: (g.size.width - 12) * 0.545)
                Fits("settings, right") { VStack(spacing: 12) {
                    Panel("MESSAGES", chosen: m.section == "Messages") {
                        Setting("Notify me of new replies") { Button { m.toggleNotify() } label: { Pill(m.prefs.notify ? .good : .muted, m.prefs.notify ? "on" : "off").contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Notify me of new replies").accessibilityValue(m.prefs.notify ? "on" : "off") }
                        Setting("Your name in messages") { Field(m.me, Binding(get: { m.prefs.name }, set: { m.prefs.name = $0; m.savePrefs() }), mono: false).frame(width: 200) }
                        Pair("Show delivery state", "sent · stored · read · replied")
                        Pair("Keep attachments", "on \(HubNames.machine)")
                    }
                    Panel("DOWNLOADS", fill: true, chosen: m.section == "Downloads") {
                        Setting("Save to") { Btn(m.folderName) { m.chooseFolder() } }
                        Pair("Verify SHA-256 after download", "on"); Pair("Ask before replacing a file", "on")
                    }
                } }
            }
        }.onAppear { m.look() }
    }
    func line(_ t: Tone, _ s: String) -> some View { HStack(alignment: .firstTextBaseline, spacing: 6) { Dot(t); Para(s) } }
}
struct Setting<C: View>: View {
    @Environment(\.pal) private var p
    let name: String
    @ViewBuilder var control: C
    init(_ n: String, @ViewBuilder _ c: () -> C) { name = n; control = c() }
    var body: some View { HStack(spacing: 10) { Text(name).font(.ui(13.5)).foregroundStyle(p.tx).lineLimit(1).fixedSize(); Spacer(minLength: 8); control }.frame(minHeight: 25) }
}
struct ConnectionCard: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        let local = m.prefs.way == .local
        if m.prefs.way == .mac { Panel("CONNECTION", "to \(HubNames.machine)", chosen: m.section == "Connection") {
            Setting("The hub is") { Segments(["This Mac", "Local network", "SSH"], 0) { if $0 > 0 { m.setWay($0 == 1 ? .local : .ssh) } } }
            Pair("Helper", m.prefs.helper); Pair("SSH key", "not needed on this Mac"); state
            if let note = m.helperNotice {
                Para(note)
                HStack { Spacer(); Btn(m.isBusy ? "Working…" : "Update helper", .primary) { Task { await m.updateHubHelper() } }.disabled(m.isBusy) }
            }
        } } else { Panel("CONNECTION", "to \(HubNames.machine)", chosen: m.section == "Connection") {
            Setting("Reach \(HubNames.machine) over") { Segments(["Local network", "SSH"], local ? 0 : 1) { m.setWay($0 == 0 ? .local : .ssh) } }
            Setting(local ? "\(HubNames.machine) address" : "SSH name or address") {
                if local { Pick("Find ▾", label: "Find Macs on this network") { if m.nearby.isEmpty { Text("No Macs with Remote Login found yet") }; ForEach(m.nearby, id: \.self) { h in Button(h) { m.pickNearby(h) } } } }
                Field(local ? "name.local" : "name, address or ssh alias", local ? $m.prefs.localHost : $m.prefs.sshHost) { m.reconnect() }.frame(width: 200)
            }
            Setting("Fallback addresses") {
                Field("backup.example.ts.net, …", Binding(
                    get: { m.prefs.fallbacks.joined(separator: ", ") },
                    set: { m.prefs.fallbacks = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
                )) { m.reconnect() }.frame(width: 210).help("Ordered backup addresses tried if the first cannot be reached")
            }
            Setting("Account, helper") {
                Pick("▾", label: "Choose account") {
                    Button("Same account") { m.prefs.account = ""; m.reconnect() }
                    ForEach(Array(NSOrderedSet(array: ([HubNames.current.account] + HubNames.current.machines.map(\MachineConfig.account)).filter { !$0.isEmpty })) as? [String] ?? [], id: \.self) { acct in
                        Button(acct) { m.prefs.account = acct; m.reconnect() }
                    }
                }
                Field("same account", $m.prefs.account) { m.reconnect() }.frame(width: 82)
                Field(Address.usualHelper, $m.prefs.helper) { m.reconnect() }.frame(width: 164).help("Where hubvessactl is on \(HubNames.machine)")
            }
            Setting("SSH identity, alias") {
                Field("~/.ssh/config default", $m.prefs.identity) { m.reconnect() }.frame(width: 132).help("Optional identity file; leave empty to use ~/.ssh/config")
                Field("HostKeyAlias", $m.prefs.hostKeyAlias) { m.reconnect() }.frame(width: 108).help("Optional SSH HostKeyAlias; leave empty to use ~/.ssh/config")
            }
            // The reason for a failed connection can take three lines, so it takes the key row's place.
            if case .offline = m.link {} else { Pair("SSH key", "this Mac's own key, no password prompts") }
            state
            if let note = m.helperNotice {
                Para(note)
                HStack { Spacer(); Btn(m.isBusy ? "Working…" : "Update helper", .primary) { Task { await m.updateHubHelper() } }.disabled(m.isBusy) }
            }
        } }
    }
    @ViewBuilder private var state: some View {
        switch m.link { case .online: Pair("Status", "connected", .good); case .looking: Pair("Status", "connecting", .warn)
        case .offline(let t): Text(t).font(.ui(12.5)).foregroundStyle(p.rd).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
    }
}
