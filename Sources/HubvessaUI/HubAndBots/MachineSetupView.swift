// Adding the person's own Macs, at the first start and later in Settings.
import SwiftUI
import HubvessaCore

extension AppModel {
    var hubLink: HubLink? { MonitoredHub.link(hub) }
    static let machinesSection = "Macs"

    func persistMachines(_ next: MachineSetup) throws {
        let url = files.folder.appending(path: MachineSetup.file)
        if FileManager.default.fileExists(atPath: url.path) {
            do { _ = try JSONDecoder().decode(MachineSetup.self, from: Data(contentsOf: url)) }
            catch { throw HubError("The saved list of Macs could not be read, so it was not changed.") }
        }
        try files.save(MachineSetup.file, next)
        machineSetup = next
        access.monitoring = next.monitorsOnly(mac: mac)
        HubNames.current = next.apply(to: HubNames.current)
        if next.configured && !(hub is MonitoredHub) { hub = MonitoredHub(hub, access: access) }
        objectWillChange.send()
    }

    func activeHubMatches(_ m: MachineConfig, in setup: MachineSetup) -> Bool {
        let a = prefs.address, b = setup.address(of: m)
        if a.here || b.here { return a.here && b.here && MachineSetup.same(setup.activeHub, m.name) }
        return MachineSetup.same(setup.activeHub, m.name) && a.hosts == b.hosts && a.account == b.account
    }

    func saveMachine(_ draft: MachineConfig, replacing old: String? = nil, here: Bool = false) throws {
        var next = machineSetup
        try next.put(draft, replacing: old, here: here)
        let saved = next.machine(draft.name.trimmingCharacters(in: .whitespacesAndNewlines))!
        let previous = old.flatMap { machineSetup.machine($0) }
        let wasActive = previous.map { activeHubMatches($0, in: machineSetup) } ?? false
        let initial = prefs.way != .mac && prefs.address.hosts.isEmpty
        let use = saved.role == MachineRole.hub.rawValue && (wasActive || initial)
        if use { next.activeHub = saved.name }
        try persistMachines(next)
        if use { point(at: saved, reconnectNow: true) }
        else if wasActive { disconnectRemovedHub() }
    }

    func connectMachine(_ name: String) throws {
        guard let m = machineSetup.machine(name), m.role == MachineRole.hub.rawValue else { throw HubError("Choose a Mac whose role is Hub.") }
        var next = machineSetup
        next.activeHub = m.name
        try persistMachines(next)
        point(at: m, reconnectNow: true)
    }

    private func point(at m: MachineConfig, reconnectNow: Bool) {
        let a = machineSetup.address(of: m, helper: prefs.helper)
        if a.here {
            prefs.way = .mac
        } else {
            prefs.way = a.host.lowercased().hasSuffix(".local") ? .local : .ssh
            prefs.localHost = prefs.way == .local ? a.host : ""
            prefs.sshHost = prefs.way == .ssh ? a.host : ""
            prefs.fallbacks = a.fallbacks
            prefs.account = a.account
            prefs.identity = a.identity
            prefs.hostKeyAlias = a.hostKeyAlias
        }
        var n = HubNames.current
        n.machine = m.name
        n.role = m.role
        n.addresses = a.here ? [] : a.hosts
        n.account = a.here ? "" : a.account
        n.identity = a.identity
        n.hostKeyAlias = a.hostKeyAlias
        HubNames.current = machineSetup.apply(to: n)
        if reconnectNow { reconnect() } else { savePrefs() }
    }

    func removeMachine(_ name: String) throws {
        guard let m = machineSetup.machine(name) else { return }
        let wasActive = activeHubMatches(m, in: machineSetup)
        var next = machineSetup
        next.remove(name)
        try persistMachines(next)
        if wasActive { disconnectRemovedHub() }
    }

    private func disconnectRemovedHub() {
        prefs.way = .local; prefs.localHost = ""; prefs.sshHost = ""; prefs.account = ""
        prefs.fallbacks = []; prefs.identity = ""; prefs.hostKeyAlias = ""
        reconnect()
    }
}

struct MachineDraftAddress: Identifiable, Equatable {
    let id = UUID()
    var text: String
    init(_ text: String = "") { self.text = text }
}

struct MachineSetupView: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var firstRun = false
    @State private var name = ""
    @State private var role = MachineRole.hub
    @State private var account = ""
    @State private var addresses: [MachineDraftAddress] = [MachineDraftAddress()]
    @State private var here = false
    @State private var editing: String?
    @State private var problem: String?

    private var accounts: [String] {
        var out: [String] = []
        for a in [ThisMac.account, m.prefs.account] + m.machineSetup.machines.map(\.account) where !a.isEmpty && !out.contains(a) { out.append(a) }
        return out
    }
    private var others: [MachineConfig] {
        HubProfile.edition().machines.filter { e in !m.machineSetup.machines.contains { MachineSetup.same($0.name, e.name) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if firstRun {
                Text("Add your Macs").font(.ui(18, .bold)).foregroundStyle(p.tx)
                Para("Add your hub and any other Macs. Your choices are saved only on this Mac.")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Panel("YOUR MACS") {
                        if m.machineSetup.machines.isEmpty && others.isEmpty {
                            Para("No Macs added yet. Add one below.")
                        }
                        ForEach(m.machineSetup.machines) { item in row(item) }
                        ForEach(others) { item in
                            Pair(item.name, item.role.isEmpty ? "from this edition" : item.role)
                        }
                    }
                    Panel(editing == nil ? "ADD A MAC" : "EDIT MAC") {
                        Setting("Name or address") { Field("HubMachine or hub.local", $name, mono: false).frame(width: 270) }
                        Setting("Role") {
                            Pick(role.title, label: "Role") {
                                ForEach(MachineRole.allCases, id: \.self) { r in
                                    Button(r.title) { role = r }
                                }
                            }
                        }
                        if role == .hub {
                            Toggle("This hub runs on this Mac", isOn: $here).font(.ui(12.5)).toggleStyle(.checkbox)
                        } else {
                            Toggle("This is the Mac running Hubvessa", isOn: Binding(get: { here }, set: { here = $0 })).font(.ui(12.5)).toggleStyle(.checkbox)
                        }
                        if !here {
                            Setting(role == .hub ? "Account on this hub" : "Account") {
                                Pick("Choose ▾", label: "Choose account") {
                                    Button("Same account as this Mac") { account = "" }
                                    ForEach(accounts, id: \.self) { a in Button(a) { account = a } }
                                }
                                Field("same account as this Mac", $account).frame(width: 180)
                            }
                            Head("ADDRESSES, IN THE ORDER TO TRY")
                            ForEach(Array(addresses.enumerated()), id: \.element.id) { i, entry in
                                HStack(spacing: 6) {
                                    Note("\(i + 1).")
                                    Field(i == 0 ? "Tailscale name, local name or IP address" : "Fallback address", Binding(
                                        get: { addresses.first(where: { $0.id == entry.id })?.text ?? "" },
                                        set: { v in if let j = addresses.firstIndex(where: { $0.id == entry.id }) { addresses[j].text = v } }
                                    ))
                                    Btn("Up") { move(i, -1) }.disabled(i == 0)
                                    Btn("Down") { move(i, 1) }.disabled(i == addresses.count - 1)
                                    if addresses.count > 1 { Btn("Remove") { addresses.removeAll { $0.id == entry.id } } }
                                }
                            }
                            HStack {
                                Btn("Add address") { addresses.append(MachineDraftAddress()) }
                                Spacer()
                            }
                            Para("Leave the address empty to use the name above. Tailscale and local network addresses can be mixed.")
                        }
                        if role == .readOnlyMonitor {
                            Para("If this is the Mac running Hubvessa, it will read the hub without changing messages, files or the helper.")
                        }
                        if let problem { Para(problem, .bad) }
                        HStack {
                            if editing != nil { Btn("Cancel") { reset() } }
                            Spacer()
                            Btn(editing == nil ? "Add Mac" : "Save changes", .primary) { save() }
                        }
                    }
                }
            }
            if firstRun {
                HStack {
                    Btn("Back") { m.welcome = .choose }
                    Spacer()
                    Btn("Done", .primary) {
                        m.leaveWelcome()
                        m.tab = m.machineSetup.activeHub.isEmpty ? .settings : .messages
                        if m.tab == .settings { m.section = AppModel.machinesSection }
                    }
                }
            }
        }
        .frame(height: firstRun ? 570 : nil)
    }

    @ViewBuilder private func row(_ item: MachineConfig) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Name(item.name)
                Note((MachineRole(rawValue: item.role)?.title ?? item.role) + " · " +
                     (m.machineSetup.local(item) ? "this Mac" : (item.account.isEmpty ? "" : item.account + "@") + item.addresses.joined(separator: " → ")), wraps: true)
            }
            Spacer(minLength: 4)
            if item.role == MachineRole.hub.rawValue {
                if m.activeHubMatches(item, in: m.machineSetup) { Pill(.good, "in use") }
                else { Btn("Connect") { do { try m.connectMachine(item.name) } catch { problem = error.localizedDescription } } }
            }
            Btn("Edit") { edit(item) }
            Btn("Remove") {
                do {
                    try m.removeMachine(item.name)
                    if editing.map({ MachineSetup.same($0, item.name) }) == true { reset() }
                    problem = nil
                } catch { problem = error.localizedDescription }
            }
        }.padding(.vertical, 3)
    }

    private func move(_ i: Int, _ by: Int) {
        let j = i + by
        guard addresses.indices.contains(i), addresses.indices.contains(j) else { return }
        addresses.swapAt(i, j)
    }
    private func edit(_ item: MachineConfig) {
        editing = item.name; name = item.name
        role = MachineRole(rawValue: item.role) ?? .deskClient
        account = item.account; here = m.machineSetup.local(item)
        addresses = item.addresses.isEmpty ? [MachineDraftAddress()] : item.addresses.map { MachineDraftAddress($0) }
        problem = nil
    }
    private func reset() {
        editing = nil; name = ""; account = ""; addresses = [MachineDraftAddress()]; here = false; problem = nil
        role = m.machineSetup.machines.contains(where: { $0.role == MachineRole.hub.rawValue }) ? .deskClient : .hub
    }
    private func save() {
        do {
            var draft = editing.flatMap { m.machineSetup.machine($0) } ?? MachineConfig(name: name)
            draft.name = name; draft.role = role.rawValue
            draft.account = here ? "" : account
            draft.addresses = here ? [] : addresses.map(\.text)
            try m.saveMachine(draft, replacing: editing, here: here)
            reset()
        } catch { problem = error.localizedDescription }
    }
}
