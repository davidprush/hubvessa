// What someone new to Hubvessa sees first: where the hub is, building one, and connecting the Coordinator.
import SwiftUI
import HubvessaCore

struct WelcomeView: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        ZStack {
            Color.black.opacity(0.55).contentShape(Rectangle()).onTapGesture {}
            VStack(alignment: .leading, spacing: 13) {
                switch m.welcome {
                case .form: form
                case .connect: connect
                case .machines: MachineSetupView(m: m, firstRun: true)
                default: choose
                }
            }.padding(20).frame(width: 560).background(RoundedRectangle(cornerRadius: p.corner).fill(p.card)).overlay(RoundedRectangle(cornerRadius: p.corner).strokeBorder(p.bs, lineWidth: p.hair)).overlay { if !p.native { Corners().fill(p.ac).allowsHitTesting(false) } }.accessibilityAddTraits(.isModal)
        }
    }
    func title(_ t: String, _ s: String) -> some View { VStack(alignment: .leading, spacing: 5) { Text(t).font(.ui(18, .bold)).foregroundStyle(p.tx); Text(s).font(.ui(13)).foregroundStyle(p.t2).fixedSize(horizontal: false, vertical: true) } }
    @ViewBuilder var choose: some View {
        title("Welcome to Hubvessa", "You and your bots meet on a hub: one Mac that keeps messages, projects and records. Where should yours be?")
        option("On this Mac", "Nothing else is needed. You can move the hub to another Mac later.") { m.hubForm.here = true; m.hubForm.machine = m.mac; m.welcome = .form }
        option("On another Mac", "A Mac that is always on, reached over your network or Tailscale.") { m.hubForm.here = false; m.hubForm.machine = ""; m.welcome = .form }
        option("Add your own Macs", "Add a hub and other Macs, choose their accounts and roles, and put their addresses in order.") { m.welcome = .machines }
        option("I have a hub already", "Open Connection and give its address.") { m.leaveWelcome(); m.tab = .settings; m.section = "Connection" }
        HStack { Spacer(); Btn("Later") { m.leaveWelcome() } }
    }
    func option(_ t: String, _ s: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { HStack { VStack(alignment: .leading, spacing: 2) { Text(t).font(.ui(14, .semibold)).foregroundStyle(p.tx); Text(s).font(.ui(12)).foregroundStyle(p.t2) }; Spacer(); Text("›").font(.ui(18, .semibold)).foregroundStyle(p.ac) }.padding(12).background(RoundedRectangle(cornerRadius: p.control).fill(p.knob)).overlay(RoundedRectangle(cornerRadius: p.control).strokeBorder(p.bd, lineWidth: p.hair)).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(t).accessibilityHint(s)
    }
    @ViewBuilder var form: some View {
        title("Build your hub", "The Coordinator is the one bot you write to. Give it the name your bot has.")
        VStack(alignment: .leading, spacing: 4) { HubFormView(m: m) }
        if m.isBusy || m.hubTask.problem != nil || !m.hubTask.steps.isEmpty { TaskView(m: m, empty: "").frame(height: 150) }
        HStack(spacing: 9) { Btn("Back") { m.hubTask = HubTask(); m.welcome = .choose }.disabled(m.isBusy); Spacer(); Btn(m.isBusy ? "Working…" : "Build hub", .primary) { Task { if await m.buildFromForm() { m.welcome = .connect } } }.disabled(m.isBusy) }
    }
    @ViewBuilder var connect: some View {
        let c = m.roster?.coordinator
        title("Connect \(c?.name ?? HubNames.bot)", "The hub is ready. Paste this into a chat with your Coordinator in Grok Bot. It connects, reports your active bots, and sends you a first message here.")
        if let t = m.hubTask.invite { ScrollView { Text(t).font(p.label(11)).foregroundStyle(p.tx).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 210).padding(10).background(RoundedRectangle(cornerRadius: p.control).fill(p.field)) }
        else { Para("The text holds a key that only this bot uses. It is shown once."); if let t = m.hubTask.problem { Note(t, .bad, wraps: true) } }
        if m.botInfo?.address?.contains("127.0.0.1") == true { HStack(alignment: .top, spacing: 8) { Dot(.warn).padding(.top, 4); Para("This Mac has no Tailscale address, so only bots on this Mac can connect now. Install Tailscale, then make a new key in Settings, Hub & Bots.", .warn) } }
        HStack(spacing: 9) { Spacer(); if m.hubTask.invite == nil { Btn("Make the text", .primary) { if let c { m.invite(c) } }.disabled(c == nil) } else { Btn("Copy") { m.copyInvite() } }; Btn("Done", m.hubTask.invite == nil ? .plain : .primary) { m.hubTask = HubTask(); m.leaveWelcome(); m.tab = .messages } }
    }
}
