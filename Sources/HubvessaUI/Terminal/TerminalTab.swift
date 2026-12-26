// The Terminal tab: sessions at the side, the controls, the block that came from Messages, and the terminal itself.
import SwiftUI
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
struct TerminalSide: View {
    @ObservedObject var m: AppModel
    var body: some View { TerminalSideList(m: m, desk: m.desk, session: m.desk.session) }
}
/// Follows the desk and the chosen session, which change without the rest of the window.
private struct TerminalSideList: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    @ObservedObject var desk: TerminalDesk
    @ObservedObject var session: TerminalSession
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Head("SESSIONS · \(TerminalSession.Kind.allCases.count)")
            ForEach(TerminalSession.Kind.allCases, id: \.self) { k in
                SideRow(lit: k == desk.chosen) { m.pickSession(k) } _: { Dot(k == .local ? .good : .cyan); Name(TerminalDesk.name(k)); Spacer(minLength: 4); Note(k == .local ? "this Mac" : "remote") }
            }
            if let b = session.staged {
                Panel("STAGED FROM MESSAGES") {
                    Text("\(b.origin.title) · \(When.time(b.origin.sent))").font(.ui(12.5, .semibold)).foregroundStyle(p.tx).lineLimit(1)
                    Para("\(b.paste.lines) \(b.paste.lines == 1 ? "line" : "lines"), \(b.language)")
                    if b.paste.removed > 0 { Para("\(b.paste.removed) hidden control \(b.paste.removed == 1 ? "character was" : "characters were") left out.", .warn) }
                    Btn("← Back to message") { m.backToMessage() }.padding(.top, 3)
                }.padding(.top, 6)
            }
            Spacer(minLength: 0)
            Panel("REVIEW & SAFETY") {
                Para("Code sent from Messages is put at the prompt as a paste, without Return. Nothing runs until you press Return.")
                Wrap { Pill(.good, "no auto-run"); Pill(.accent, "theme synced"); Pill(.warn, desk.chosen == .local ? "local PTY" : "ssh PTY") }.padding(.top, 2)
            }
        }
    }
}
struct TerminalStrip: View {
    @ObservedObject var m: AppModel
    var body: some View { TerminalControls(m: m, desk: m.desk, session: m.desk.session) }
}
private struct TerminalControls: View {
    @ObservedObject var m: AppModel
    @ObservedObject var desk: TerminalDesk
    @ObservedObject var session: TerminalSession
    var body: some View {
        let s = Status(session), name = "SESSION · " + TerminalDesk.name(desk.chosen).uppercased()
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) { Pill(.accent, name); if session.staged != nil { Pill(.good, "STAGED FROM MESSAGES") }; Pill(s.tone, s.text) }
            HStack(spacing: 9) { Pill(.accent, name); Pill(s.tone, s.text) }
            Pill(s.tone, s.text)
        }
        Spacer(minLength: 0)
        Segments(TerminalSession.Kind.allCases.map(TerminalDesk.name), desk.chosen == .local ? 0 : 1) { m.pickSession($0 == 0 ? .local : .remote) }
        Btn("⌃C") { session.interrupt(); desk.focus() }.disabled(session.pty == nil).help("Interrupt what is running").accessibilityLabel("Interrupt")
        Btn("Clear") { session.clear(); desk.focus() }.help("Clear the terminal, ⌘K while it has the keyboard")
        Btn("Reset Shell") { session.reset(); desk.focus() }.help("End this shell and start a new one")
    }
}
struct TerminalTab: View {
    @ObservedObject var m: AppModel
    var body: some View { TerminalPane(m: m, desk: m.desk, session: m.desk.session) }
}
private struct TerminalPane: View {
    @Environment(\.pal) private var p
    @Environment(\.awake) private var awake
    @ObservedObject var m: AppModel
    @ObservedObject var desk: TerminalDesk
    @ObservedObject var session: TerminalSession
    var body: some View {
        let t = TerminalTheme(p)
        VStack(spacing: 0) {
            if let b = session.staged { StagedBanner(m: m, session: session, block: b); p.bd.frame(height: p.hair) }
            ZStack {
                TerminalSurface(desk: desk, session: session, theme: t, accepting: m.dialog == nil && m.switcher == nil && m.lightbox == nil, bright: awake) { m.toggleSwitcher() }.id(session.id)
                if case .blocked(let why) = session.state { notSetUp(why).background(t.color(t.back)) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            if case .ended(let c) = session.state {
                HStack(spacing: 9) { Dot(c == 0 ? .muted : .bad); Note(c == 0 ? "The shell has ended." : session.kind == .remote ? "ssh has ended with status \(c). What it said is above." : "The shell has ended with status \(c)."); Spacer(minLength: 8); Btn("Start Again") { session.reset(); desk.focus() } }.padding(.horizontal, 12).frame(height: 40)
            }
            p.bd.frame(height: p.hair)
            HStack(spacing: 8) { Note(foot, .muted, size: 11).truncationMode(.middle); Spacer(minLength: 8); Note("⌘K Clear · ⌃C Interrupt · ⌘1 Messages · ⌘2 Terminal", .muted, size: 11).fixedSize() }.padding(.horizontal, 12).frame(height: 27)
        }
        .background(t.color(t.back)).clipShape(RoundedRectangle(cornerRadius: p.corner)).overlay(RoundedRectangle(cornerRadius: p.corner).strokeBorder(p.bd, lineWidth: p.hair))
        .overlay { if !p.native { Corners().fill(p.ac).allowsHitTesting(false) } }
        .accessibilityElement(children: .contain)
    }
    private var foot: String {
        let what = session.kind == .local ? "PTY: /bin/zsh -l" : "PTY: ssh " + (m.prefs.address.problem == nil ? m.prefs.address.host.trimmingCharacters(in: .whitespaces) : "not set up")
        return what + " · UTF-8" + (session.state == .prompt ? " · Bracketed paste on" : "")
    }
    private func notSetUp(_ why: String) -> some View {
        VStack(spacing: 12) {
            VStack(spacing: 8) { Text("\(TerminalDesk.name(session.kind)) can't start yet").font(.ui(15, .semibold)).foregroundStyle(p.tx); Text(why).font(.ui(13)).foregroundStyle(p.t2).multilineTextAlignment(.center).frame(maxWidth: 440) }
            HStack(spacing: 9) { if session.kind == .remote { Btn("Open Connection Settings", .primary) { m.tab = .settings; m.section = "Connection" } }; Btn("Try Again") { session.looked(); desk.focus() } }
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .padding(.leading, 12).padding(.trailing, 7).frame(height: 38).background(p.ac.opacity(p.dark ? 0.15 : 0.09)).accessibilityElement(children: .contain).accessibilityLabel("Staged from Messages")
    }
    private var waiting: String { switch session.state { case .running: session.screen.prompts == 0 ? " — waits for a prompt that takes pastes as text" : " — waits until the command that is running ends"; case .ended, .blocked: " — waits for a shell"; default: " — waits for the prompt" } }
}
