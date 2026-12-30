// The window: title bar, 7 top-level tabs, side list, action row, the chosen tab, the bottom Terminal Drawer and the status bar.
import SwiftUI
import AppKit
import HubvessaCore

public struct RootView: View {
    @ObservedObject var m: AppModel
    var lights = false   // pictures draw the window buttons that a real window already has
    public init(_ m: AppModel, lights: Bool = false) { self.m = m; self.lights = lights }
    public var body: some View {
        let p = m.palette
        GeometryReader { win in
            VStack(spacing: 0) {
                VStack(spacing: 0) { TitleBar(m: m, lights: lights); Header(m: m) }.background { if p.native { Backing(surface: .bar) } }
                HStack(spacing: 0) {
                    Group {
                        switch m.tab {
                        case .messages: MessagesSide(m: m)
                        case .plan: PlanSide(m: m)
                        case .projects: ProjectsSide(m: m)
                        case .records: RecordsSide(m: m)
                        case .fleet: FleetSide(m: m)
                        case .knowledge: KnowledgeSide(m: m)
                        case .settings: SettingsSide(m: m)
                        }
                    }.padding(.horizontal, 12).padding(.vertical, 11).frame(width: 249).frame(maxHeight: .infinity, alignment: .top).background(Backing(surface: .side))
                    p.bd.frame(width: p.hair)
                    VStack(spacing: 0) {
                        HStack(spacing: 9) {
                            switch m.tab {
                            case .messages: MessagesStrip(m: m)
                            case .plan: PlanStrip(m: m)
                            case .projects: ProjectsStrip(m: m)
                            case .records: RecordsStrip(m: m)
                            case .fleet: FleetStrip(m: m)
                            case .knowledge: KnowledgeStrip(m: m)
                            case .settings: SettingsStrip(m: m)
                            }
                        }.padding(.horizontal, 13).frame(height: 41)
                        p.bd.frame(height: p.hair)
                        if let notice = m.linkNotice { DeepLinkNotice(m: m, text: notice); p.bd.frame(height: p.hair) }
                        Group {
                            switch m.tab {
                            case .messages: MessagesTab(m: m)
                            case .plan: PlanTab(m: m)
                            case .projects: ProjectsTab(m: m)
                            case .records: RecordsTab(m: m)
                            case .fleet: FleetTab(m: m)
                            case .knowledge: KnowledgeTab(m: m)
                            case .settings: SettingsTab(m: m)
                            }
                        }.padding(.horizontal, 13).padding(.vertical, 12).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if m.drawerOpen {
                    TerminalDrawer(m: m, maxHeight: win.size.height * 0.55)
                }
                StatusBar(m: m)
            }
        }
        .background(Backing(surface: .window)).background(WindowLook(dark: p.dark))
        .overlay { if let b = m.lightbox { LightboxView(m: m, box: b) } }
        .overlay { if m.switcher != nil { SwitcherView(m: m) } }
        .overlay { if m.welcome != nil { WelcomeView(m: m) } }
        .overlay { if let d = m.dialog { DialogView(m: m, d: d) } }
        .modifier(DeepLinks(m: m))
        .environment(\.pal, p).foregroundStyle(p.tx).tint(p.ac).environment(\.colorScheme, p.dark ? .dark : .light).environment(\.awake, lights)
    }
}
struct TitleBar: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let lights: Bool
    var body: some View {
        ZStack {
            if !p.native { p.bar }
            Text("Hubvessa — \(m.tab.title)").font(.ui(13, .semibold)).foregroundStyle(p.t2)
            if lights { HStack(spacing: 8) { ForEach([0xff5f57, 0xfebc2e, 0x28c840], id: \.self) { c in Circle().fill(Color(red: Double(c >> 16) / 255, green: Double(c >> 8 & 255) / 255, blue: Double(c & 255) / 255)).frame(width: 12, height: 12) }; Spacer() }.padding(.leading, 16) }
        }.frame(height: 31).overlay(alignment: .bottom) { if !p.native { p.bd.frame(height: 1).offset(y: 1) } }.padding(.bottom, 1)
    }
}
/// The app icon's hub, drawn small.
struct Mark: View {
    @Environment(\.pal) private var p
    var body: some View {
        if p.native {
            Canvas { c, s in
                c.scaleBy(x: s.width / 880, y: s.height / 880); c.translateBy(x: -72, y: -72)
                func rgb(_ h: Int) -> Color { Color(.sRGB, red: Double(h >> 16) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255) }
                func disc(_ x: Double, _ y: Double, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
                let blue = rgb(0x38bdf8), back = rgb(0x070f1c)
                c.fill(Path(roundedRect: CGRect(x: 72, y: 72, width: 880, height: 880), cornerRadius: 205), with: .color(back)); c.stroke(disc(512, 520, 286), with: .color(blue), lineWidth: 34)
                for (x, y, k) in [(422.0, 352.0, 0x3b82f6), (336, 598, 0xc084fc), (688, 598, 0x34d399)] { var q = Path(); q.move(to: CGPoint(x: 512, y: 520)); q.addLine(to: CGPoint(x: x, y: y)); c.stroke(q, with: .color(blue), lineWidth: 28); c.fill(disc(x, y, 56), with: .color(rgb(k))) }
                c.fill(disc(512, 520, 78), with: .color(blue)); c.fill(disc(512, 520, 50), with: .color(back)); c.fill(disc(512, 520, 30), with: .color(rgb(0xfbbf24)))
            }.frame(width: 30, height: 30).accessibilityHidden(true)
        } else { Text("H").font(p.label(15, .bold)).foregroundStyle(p.ac).frame(width: 30, height: 30).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(p.ac, lineWidth: 1.5)).accessibilityHidden(true) }
    }
}
struct Header: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        HStack(spacing: 11) {
            Mark()
            VStack(alignment: .leading, spacing: 0) { Text("Hubvessa").font(.ui(20, .bold)).kerning(-0.4); Note("messages by \(HubNames.machine)", .muted, size: 10.5) }.fixedSize()
            Spacer(minLength: 4)
            ViewThatFits(in: .horizontal) { tabs(12.5, 16); tabs(12.5, 11, 8); tabs(11.5, 9, 7); tabs(11, 6, 5) }
            Spacer(minLength: 4)
            Button { m.toggleDrawer() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "terminal").font(.system(size: 11.5, weight: .semibold))
                    Text(m.drawerOpen ? "Hide Terminal" : "Terminal Drawer").font(p.native ? .ui(12, .semibold) : p.label(11.5, .semibold))
                }
                .foregroundStyle(m.drawerOpen ? (p.native ? .white : p.ac) : p.t2)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background {
                    if m.drawerOpen {
                        RoundedRectangle(cornerRadius: p.native ? 7 : 3).fill(p.native ? p.ac : p.ac.opacity(0.14))
                    } else {
                        RoundedRectangle(cornerRadius: p.native ? 7 : 3).fill(p.tx.opacity(p.dark ? 0.06 : 0.04))
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: p.native ? 7 : 3).strokeBorder(m.drawerOpen ? p.ac : p.bd, lineWidth: p.hair))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help(m.drawerOpen ? "Hide Terminal Drawer (⌘J)" : "Show Terminal Drawer (⌘J)")
            .accessibilityLabel(m.drawerOpen ? "Hide Terminal" : "Terminal Drawer")
            VStack(alignment: .trailing, spacing: 3) {
                HStack(spacing: 7) { Dot(m.online ? .good : m.link == .looking ? .warn : .bad); Note("\(HubNames.machine.uppercased()) · \(state.uppercased())", size: 11) }
                Note("THIS MAC · \(String(m.mac.uppercased().prefix(18)))", size: 11)
            }.fixedSize()
        }.padding(.horizontal, 16).frame(height: 55).overlay(alignment: .bottom) { p.bd.frame(height: p.hair).offset(y: 1) }.padding(.bottom, 1)
    }
    var state: String { switch m.link { case .online: "hub online"; case .looking: "connecting"; case .offline: "not connected" } }
    func tabs(_ size: CGFloat, _ gap: CGFloat, _ pad: CGFloat = 10) -> some View {
        HStack(spacing: p.native ? (pad < 6 ? 2 : 5) : gap) { ForEach(Tab.allCases, id: \.self) { t in
            let on = t == m.tab
            Button { m.tab = t } label: {
                if p.native {
                    Text(t.title).font(.ui(size, on ? .semibold : .medium)).foregroundStyle(on ? .white : p.t2).fixedSize().padding(.horizontal, pad).padding(.vertical, 5).background { if on { RoundedRectangle(cornerRadius: 7).fill(p.ac) } }.contentShape(Rectangle())
                } else { Text(t.title.uppercased()).font(p.label(size, .semibold)).kerning(0.3).foregroundStyle(on ? p.ac : p.t2).fixedSize().padding(.horizontal, 2).padding(.vertical, 8)
                    .overlay(alignment: .bottom) { if on { p.ac.frame(height: 3) } }.contentShape(Rectangle()) }
            }.buttonStyle(.plain).help(t.title).accessibilityLabel(t.title).accessibilityAddTraits(on ? .isSelected : [])
        } }
    }
}
struct StatusBar: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        HStack(spacing: 16) {
            item("HUB", m.online ? "online" : m.link == .looking ? "connecting" : "not connected"); item("LINK", m.prefs.way == .mac ? "this Mac" : m.prefs.way == .local ? "local network" : "SSH"); item("UNREAD", "\(m.unread)"); if !m.outbox.items.isEmpty { item("QUEUED", "\(m.outbox.items.count)") }; if m.tab == .plan && m.planSegment == .planning { item("ACCESS", "writes wait for your approval") } else if m.tab == .projects { item("ACCESS", "you agree and finish") } else if m.tab.reads { item("ACCESS", "read-only") }; item("MODELS ON \(HubNames.machine.uppercased())", "none")
            if let s = m.said { Text(s).font(p.label(11.5)).foregroundStyle(p.gn).lineLimit(1).truncationMode(.middle) }
            Spacer(minLength: 0)
            item("THEME", m.themeName)
        }.padding(.horizontal, 14).frame(height: 29).background(Backing(surface: .bar)).overlay(alignment: .top) { p.bd.frame(height: p.hair).offset(y: -1) }.padding(.top, 1)
    }
    func item(_ a: String, _ b: String) -> some View { HStack(spacing: 5) { Text(a).font(p.label(11.5, .bold)).foregroundStyle(p.native ? p.t2 : p.ac); Note(b, p.native ? .muted : .plain, size: 11.5) }.fixedSize() }
}
struct DialogView: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let d: Dialog
    var body: some View {
        ZStack {
            Color.black.opacity(0.55).contentShape(Rectangle()).onTapGesture {}
            VStack(alignment: .leading, spacing: 13) {
                Text(d.title).font(.ui(16, .bold)).foregroundStyle(p.tx).fixedSize(horizontal: false, vertical: true)
                Text(d.text).font(.ui(13)).foregroundStyle(p.t2).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 9) { Spacer(); if !d.single { Btn("Cancel") { m.dialog = nil }.keyboardShortcut(.cancelAction) }; Btn(d.ok, d.bad ? .bad : .primary) { m.dialog = nil; d.action?() } }
            }.padding(18).frame(width: 440).background(RoundedRectangle(cornerRadius: p.corner).fill(p.card)).overlay(RoundedRectangle(cornerRadius: p.corner).strokeBorder(p.bs, lineWidth: p.hair)).overlay { if !p.native { Corners().fill(p.ac).allowsHitTesting(false) } }.accessibilityAddTraits(.isModal)
        }
    }
}
public struct HubvessaCommands: Commands {
    @ObservedObject var m: AppModel
    @ObservedObject var desk: TerminalDesk
    public init(_ m: AppModel) { self.m = m; desk = m.desk }
    public var body: some Commands {
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .appSettings) { Button("Settings…") { m.tab = .settings }.keyboardShortcut(",") }
        CommandGroup(after: .importExport) { Button("Export Library…") { m.askToExport() }.keyboardShortcut("e", modifiers: [.command, .shift]) }
        CommandMenu("Go") {
            // ⌘K clears the terminal while it has the keyboard, and the switcher is then ⇧⌘K.
            Button("Quick Switcher…") { m.toggleSwitcher() }.keyboardShortcut("k", modifiers: desk.focused ? [.command, .shift] : .command)
            Button("Next Pinned Message") { m.nextPinned() }.keyboardShortcut("p", modifiers: [.command, .shift])
            Divider()
            Button("Messages") { m.tab = .messages }
            Button("Plan") { m.tab = .plan }.keyboardShortcut("3")
            Button("Projects") { m.tab = .projects }.keyboardShortcut("4")
            Button("Records") { m.tab = .records }.keyboardShortcut("5")
            Button("Fleet") { m.tab = .fleet }.keyboardShortcut("6")
            Button("Knowledge") { m.tab = .knowledge }.keyboardShortcut("7")
        }
        CommandMenu("Messages") {
            Button("Search Messages…") { m.askToSearch() }.keyboardShortcut("f")
            Button("Show Messages") { m.tab = .messages }.keyboardShortcut("1")
            Button("Attach Files…") { m.tab = .messages; m.chooseFiles() }.keyboardShortcut("a", modifiers: [.command, .shift])
            Button("Attach from Clipboard") { m.tab = .messages; m.paste() }
            Button("Mark Read") { m.markRead() }.keyboardShortcut("u", modifiers: [.command, .shift])
            Divider()
            Button("Show Downloads") { m.showDownloads() }
        }
        CommandMenu("Terminal") {
            Button(m.drawerOpen ? "Hide Terminal Drawer" : "Show Terminal Drawer") { m.toggleDrawer() }.keyboardShortcut("j")
            Button("Show Terminal") { m.showTerminal() }.keyboardShortcut("2")
            ForEach(desk.list.all) { i in Button(i.name) { m.showTerminal(); m.pickSession(i.id) } }
            Divider()
            Button("New Local Session") { m.showTerminal(); m.addLocalSession() }
            Button("New SSH Session…") { m.askForSSHSession() }
            Button("Rename Session…") { m.showTerminal(); desk.startRenaming(desk.chosen) }
            Button("Delete Session") { m.deleteSession(desk.chosen) }.disabled(desk.list[desk.chosen]?.isBuiltIn != false)
            Divider()
            if desk.focused { Button("Clear") { desk.session.clear() }.keyboardShortcut("k") } else { Button("Clear") { desk.session.clear() } }
            Button("Interrupt") { desk.session.interrupt() }
            Button("Reset Shell") { desk.session.reset() }
        }
    }
}
/// Follows the Mac's own appearance for the System theme.
@MainActor public final class Appearance {
    private var watch: NSKeyValueObservation?
    public init(_ m: AppModel) {
        let read = { @MainActor in m.dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
        read(); watch = NSApp.observe(\.effectiveAppearance) { _, _ in Task { @MainActor in read() } }
    }
}
