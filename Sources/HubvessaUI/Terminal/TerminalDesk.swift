// The Terminal tab's sessions, and what other parts of the window ask of them.
import SwiftUI
import HubvessaCore

@MainActor final class TerminalDesk: ObservableObject {
    @Published private(set) var chosen = TerminalSession.Kind.local
    /// Goes up when the terminal should have the keyboard.
    @Published private(set) var asked = 0
    /// The terminal has the keyboard, so ⌘K clears it.
    @Published var focused = false
    let sessions: [TerminalSession.Kind: TerminalSession]
    var live = false

    init(launch: @escaping (TerminalSession.Kind) throws -> TerminalLaunch) {
        final class Box { weak var desk: TerminalDesk? }; let box = Box()
        sessions = Dictionary(uniqueKeysWithValues: TerminalSession.Kind.allCases.map { ($0, TerminalSession($0, live: { box.desk?.live ?? false }, launch: launch)) })
        box.desk = self
    }
    var session: TerminalSession { sessions[chosen]! }
    static func name(_ k: TerminalSession.Kind) -> String { k == .local ? "Local zsh" : "HubMachine SSH" }

    func focus() { asked += 1 }
    /// One shell runs at a time: the one that is left is ended. A block that has not been run goes along to the new prompt.
    func change(to k: TerminalSession.Kind) {
        guard k != chosen else { focus(); return }
        let block = session.staged; session.end(); chosen = k
        if let block { session.stage(block) }
        focus()
    }
    func close() { live = false; for s in sessions.values { s.endAndWait() } }
}
/// Lets a code card send its block, without drawing the message again when something else changes.
struct Handoff: Equatable {
    let model: AppModel, message: Message
    nonisolated static func == (a: Handoff, b: Handoff) -> Bool { a.model === b.model && a.message.id == b.message.id }
}
private struct HandoffKey: EnvironmentKey { static let defaultValue: Handoff? = nil }
extension EnvironmentValues { var handoff: Handoff? { get { self[HandoffKey.self] } set { self[HandoffKey.self] = newValue } } }

extension AppModel {
    /// ssh as Settings, Connection says, with the key the app's own connection uses.
    func terminalLaunch(_ k: TerminalSession.Kind) throws -> TerminalLaunch {
        k == .local ? .local() : try .remote(prefs.address, key: (hub as? HubLink)?.key, keys: ThisMac.keys())
    }
    /// Opens Terminal with the block at the prompt. Nothing is run until Return is pressed there.
    func sendToTerminal(_ c: CodeBlock, from x: Message) {
        guard let p = TerminalPaste(c.code) else { say("There is nothing in that block to send"); return }
        let title = snap.threads.first { $0.id == x.thread }?.title ?? x.thread.capitalized
        desk.session.stage(StagedBlock(paste: p, origin: TerminalOrigin(message: x.id, thread: x.thread, title: title, name: x.name, sent: x.sent), language: c.language.title))
        tab = .terminal; desk.focus()
    }
    func showTerminal() { tab = .terminal; desk.focus() }
    func backToMessage() { if let o = desk.session.staged?.origin { reveal(o.message, in: o.thread) } }
    /// Asks first when a command still runs, because it would end with its shell.
    func pickSession(_ k: TerminalSession.Kind) {
        guard k != desk.chosen, desk.session.busy else { desk.change(to: k); return }
        let from = TerminalDesk.name(desk.chosen), to = TerminalDesk.name(k)
        dialog = Dialog(title: "End what runs in \(from)?", text: "A command is still running there. Changing to \(to) ends it.", ok: "End and Change", bad: true) { self.desk.change(to: k) }
    }
}
