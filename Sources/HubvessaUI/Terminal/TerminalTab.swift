// The bottom Terminal Drawer: available beneath all 7 tabs, with resizable drag handle, session rail, staged banner, and ⓘ info popover.
import SwiftUI
import AppKit
import HubvessaCore

@MainActor private struct Status { let text: String, tone: Tone
    init(_ s: TerminalSession) {
        (text, tone) = switch s.state {
        case .idle: ("NOT STARTED", .muted)
        case .starting: (s.kind == .local ? "STARTING" : "CONNECTING", .warn)
        case .prompt: s.staged?.placed == true ? ("WAITING FOR RETURN", .plain) : ("READY", .good)
        case .running: s.kind == .remote && s.screen.prompts == 0 ? ("SSH OPEN", .accent) : ("RUNNING", .accent)
        case .ended(let c): (c == 0 ? "ENDED" : "ENDED · \(c)", c == 0 ? .muted : .bad)
        case .blocked: ("NOT SET UP", .warn)
        }
    }
}

/// Hands on the session that is chosen now as soon as another one is, without waiting for the rest of the window to change.
private struct Follow<C: View>: View {
    @ObservedObject var desk: TerminalDesk
    @ViewBuilder let content: () -> C
    var body: some View { content() }
}

/// Collapsible, resizable bottom Terminal Drawer rendered beneath all 7 tabs.
struct TerminalDrawer: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let maxHeight: CGFloat
    @State private var dragStart: CGFloat?

    var body: some View {
        let clamped = min(max(200, maxHeight), max(160, m.drawerHeight))
        VStack(spacing: 0) {
            // Drag handle to resize drawer height up to ~55% of window height
            ZStack {
                p.bd.frame(height: p.hair)
                Capsule().fill(p.t2.opacity(0.45)).frame(width: 38, height: 3.5)
            }
            .frame(maxWidth: .infinity).frame(height: 8)
            .background(Backing(surface: .bar))
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { v in
                        if dragStart == nil { dragStart = m.drawerHeight }
                        let next = (dragStart ?? m.drawerHeight) - v.translation.height
                        m.setDrawerHeight(next, max: maxHeight)
                    }
                    .onEnded { _ in
                        dragStart = nil
                        m.commitDrawerHeight()
                    }
            )
            .accessibilityLabel("Resize Terminal Drawer")

            Follow(desk: m.desk) {
                TerminalDrawerBody(m: m, desk: m.desk, session: m.desk.session)
            }
            .frame(height: clamped)
        }
        .background(Backing(surface: .window))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Terminal Drawer")
    }
}

private struct TerminalDrawerBody: View {
    @Environment(\.pal) private var p
    @Environment(\.awake) private var awake
    @ObservedObject var m: AppModel
    @ObservedObject var desk: TerminalDesk
    @ObservedObject var session: TerminalSession

    var body: some View {
        VStack(spacing: 0) {
            // Drawer header bar
            HStack(spacing: 8) {
                Image(systemName: "terminal").font(.system(size: 12, weight: .semibold)).foregroundStyle(p.ac)
                Text(session.name.uppercased()).font(p.label(12, .bold)).kerning(p.kern(0.4)).foregroundStyle(p.tx).lineLimit(1)
                let s = Status(session)
                Pill(s.tone, s.text)
                if session.kind == .remote { Pill(.plain, "SSH") }
                if let b = session.staged { Pill(.accent, "STAGED · \(b.paste.lines)L") }
                Spacer(minLength: 4)
                Btn("+ Local") { m.addLocalSession() }.help("Another zsh on this Mac")
                Btn("+ SSH") { m.askForSSHSession() }.help("Another ssh session, to \(HubNames.machine) or a host you name")
                Btn("Clear") { session.clear(); desk.focus() }.disabled(session.state == .idle)
                Btn("Interrupt") { session.interrupt(); desk.focus() }.disabled(session.state != .running)
                Btn("Reset") { session.reset(); desk.focus() }
                InfoButton("terminal", label: "Terminal Drawer", m: m, edge: .top) {
                    InfoSection("REVIEW & SAFETY") {
                        Para("Code sent from Messages is put at the prompt as a paste, without Return. Nothing runs until you press Return.")
                        Wrap {
                            Pill(.good, "no auto-run")
                            Pill(.accent, "theme synced")
                            Pill(.warn, session.kind == .local ? "local PTY" : "ssh PTY")
                        }.padding(.top, 2)
                    }
                    if let b = session.staged {
                        p.bd.frame(height: p.hair)
                        InfoSection("STAGED FROM MESSAGES", When.time(b.origin.sent)) {
                            Text("\(b.origin.title) · \(b.origin.name)").font(.ui(12.5, .semibold)).foregroundStyle(p.tx)
                            Para("\(b.paste.lines) \(b.paste.lines == 1 ? "line" : "lines"), \(b.language)")
                            if b.paste.removed > 0 {
                                Para("\(b.paste.removed) hidden control \(b.paste.removed == 1 ? "character was" : "characters were") left out.", .warn)
                            }
                            Btn("← Back to message") { m.openInfo = nil; m.backToMessage() }.padding(.top, 2)
                        }
                    } else {
                        p.bd.frame(height: p.hair)
                        InfoSection("STAGED FROM MESSAGES") {
                            Para("No code block is staged right now. Click Send to Terminal on any code card in Messages to stage it at the prompt here.")
                        }
                    }
                }
                Button { m.toggleDrawer() } label: {
                    Image(systemName: "chevron.down").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(p.t2).frame(width: 24, height: 24).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Hide Terminal Drawer (⌘J)").accessibilityLabel("Hide Terminal")
            }
            .padding(.horizontal, 12).frame(height: 36)
            .background(Backing(surface: .bar))
            p.bd.frame(height: p.hair)

            // Drawer content: compact left session rail + terminal canvas
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Head("SESSIONS · \(desk.list.all.count)")
                    SessionRows(m: m, desk: desk)
                    if desk.form != nil {
                        SSHFields(m: m, desk: desk).padding(.top, 2)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .frame(width: 214)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(Backing(surface: .side))

                p.bd.frame(width: p.hair)

                let t = TerminalTheme(p)
                VStack(spacing: 0) {
                    if let b = session.staged {
                        StagedBanner(m: m, session: session, block: b)
                        p.bd.frame(height: p.hair)
                    }
                    ZStack {
                        TerminalSurface(desk: desk, session: session, theme: t, accepting: m.dialog == nil && m.switcher == nil && m.lightbox == nil, bright: awake) { m.toggleSwitcher() }.id(session.id)
                        if case .blocked(let why) = session.state { notSetUp(why).background(t.color(t.back)) }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    if case .ended(let c) = session.state {
                        HStack(spacing: 9) { Dot(c == 0 ? .muted : .bad); Note(c == 0 ? "The shell has ended." : session.kind == .remote ? "ssh has ended with status \(c). What it said is above." : "The shell has ended with status \(c)."); Spacer(minLength: 8); Btn("Start Again") { session.reset(); desk.focus() } }.padding(.horizontal, 12).frame(height: 34)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(t.color(t.back))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { session.looked() }
        .onChange(of: session.id) { session.looked() }
    }

    private func notSetUp(_ why: String) -> some View {
        VStack(spacing: 10) {
            VStack(spacing: 6) {
                Text("\(session.name) can't start yet").font(.ui(14, .semibold)).foregroundStyle(p.tx)
                Text(why).font(.ui(12.5)).foregroundStyle(p.t2).multilineTextAlignment(.center).frame(maxWidth: 420)
            }
            HStack(spacing: 9) {
                if session.kind == .remote { Btn("Open Connection Settings", .primary) { m.tab = .settings; m.section = "Connection" } }
                Btn("Try Again") { session.looked(); desk.focus() }
            }
        }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The sessions. A lock marks the two that can't be deleted; the others have a bin. Both show a pencil.
private struct SessionRows: View {
    @ObservedObject var m: AppModel
    @ObservedObject var desk: TerminalDesk
    var body: some View {
        ScrollViewReader { r in
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(desk.list.all) { i in SessionRow(m: m, desk: desk, info: i).id(i.id) }
                }.padding(.horizontal, 6)
            }
            .padding(.horizontal, -6)
            .onAppear { r.scrollTo(desk.chosen) }
            .onChange(of: desk.chosen) { r.scrollTo(desk.chosen) }
        }
    }
}

private struct SessionRow: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    @ObservedObject var desk: TerminalDesk
    let info: TerminalInfo
    @State private var over = false
    @FocusState private var typing: Bool
    var body: some View {
        let lit = info.id == desk.chosen, dot = Dot(info.kind == .local ? .good : .cyan)
        if desk.renaming == info.id {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    dot
                    TextField("", text: $desk.newName).textFieldStyle(.plain).font(.ui(13)).foregroundStyle(p.tx).focused($typing).onSubmit { desk.finishRenaming() }.onExitCommand { desk.stopRenaming() }.accessibilityLabel("Name of the session")
                        .padding(.horizontal, 7).frame(height: 24).background(RoundedRectangle(cornerRadius: 5).fill(p.field)).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(desk.nameProblem == nil ? p.ac : p.rd, lineWidth: 1))
                }.padding(.leading, p.native ? 2 : 0).frame(height: 26)
                if let w = desk.nameProblem { Para(w, .bad) }
            }.onAppear { DispatchQueue.main.async { typing = true } }
        } else {
            let tools = lit || over
            SideRow(lit: lit) { m.pickSession(info.id) } _: { dot; Name(info.name).truncationMode(.tail); Spacer(minLength: 4); Note(info.kind == .local ? "zsh" : "ssh", size: 11).fixedSize().padding(.trailing, tools ? 44 : info.isBuiltIn ? 22 : 0) }
                .overlay(alignment: .trailing) { HStack(spacing: 0) {
                    if tools { icon("pencil", "Rename \(info.name)", lit) { desk.startRenaming(info.id) } }
                    if info.isBuiltIn { Image(systemName: "lock.fill").font(.system(size: 9)).foregroundStyle((lit ? p.selected : p).tone(.muted)).frame(width: 22, height: 22).help("Always here. It can be renamed, not deleted.").accessibilityElement().accessibilityLabel("\(info.name) can't be deleted") }
                    else if tools { icon("trash", "Delete \(info.name)", lit) { m.deleteSession(info.id) } }
                } }
                .onHover { over = $0 }
                .contextMenu { Button("Rename…") { desk.startRenaming(info.id) }; Button(info.isBuiltIn ? "Delete (always kept)" : "Delete") { m.deleteSession(info.id) }.disabled(info.isBuiltIn) }
        }
    }
    private func icon(_ n: String, _ label: String, _ lit: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: n).font(.system(size: 11, weight: .medium)).foregroundStyle((lit ? p.selected : p).tone(.text)).frame(width: 22, height: 22).contentShape(Rectangle()) }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}
private struct SSHFields: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    @ObservedObject var desk: TerminalDesk
    @FocusState private var first: Bool
    private func text(_ k: WritableKeyPath<SSHForm, String>) -> Binding<String> {
        Binding { desk.form?[keyPath: k] ?? "" } set: { if desk.form?[keyPath: k] != $0 { desk.form?[keyPath: k] = $0; desk.form?.problem = nil } }
    }
    var body: some View {
        Panel("NEW SSH SESSION") {
            VStack(alignment: .leading, spacing: 6) {
                Field("Name (optional)", text(\.name), mono: false, focus: $first) { m.addSSHSession() }
                Field("Host or ssh alias", text(\.host)) { m.addSSHSession() }
                Field("Account", text(\.account)) { m.addSSHSession() }
                if let w = desk.form?.problem { Para(w, .bad) } else { Para("Without a host it uses Settings, Connection.") }
                HStack(spacing: 8) { Btn("Add", .primary) { m.addSSHSession() }; Btn("Cancel") { desk.form = nil; desk.focus() } }
            }
        }.onExitCommand { desk.form = nil; desk.focus() }.onAppear { DispatchQueue.main.async { first = true } }
    }
}

struct StagedBanner: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    @ObservedObject var session: TerminalSession
    let block: StagedBlock
    var body: some View {
        HStack(spacing: 9) {
            (Text("Staged from ") + Text("Messages → \(block.origin.title)").fontWeight(.semibold) + Text(block.placed ? " — review and press " : waiting) + Text(block.placed ? "Return" : "").fontWeight(.semibold) + Text(block.placed ? " to run" : ""))
                .font(.ui(12.5)).foregroundStyle(p.tx).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            Btn("Clear Prompt") { session.clearPrompt(); m.desk.focus() }.help(block.placed ? "Take the block off the prompt. Nothing is run." : "Don't send the block")
            Btn("Back to message") { m.backToMessage() }.help("Go to the message this came from")
        }
        .padding(.leading, 12).padding(.trailing, 7).frame(height: 36).background(p.ac.opacity(p.dark ? 0.15 : 0.09))
        .accessibilityElement(children: .contain).accessibilityLabel("Staged from Messages")
    }
    private var waiting: String {
        switch session.state {
        case .running: session.screen.prompts == 0 ? " — waits for a prompt that takes pastes as text" : " — waits until the command that is running ends"
        case .ended, .blocked: " — waits for a shell"
        default: " — waits for the prompt"
        }
    }
}
