// The Terminal tab's sessions, and what other parts of the window ask of them.
import SwiftUI
import HubvessaCore

@MainActor final class TerminalDesk: ObservableObject {
    /// Every session with its name, in the order of the side list. Kept in terminals.json.
    @Published private(set) var list: TerminalList
    @Published private(set) var chosen = TerminalInfo.ID.local
    /// Goes up when the terminal should have the keyboard.
    @Published private(set) var asked = 0
    /// The terminal has the keyboard, so ⌘K clears it.
    @Published var focused = false
    /// The session whose name is being typed, what is typed, and why it can't be used.
    @Published private(set) var renaming: TerminalInfo.ID?
    @Published var newName = "" { didSet { if newName != oldValue, nameProblem != nil { nameProblem = nil } } }
    @Published private(set) var nameProblem: String?
    /// The fields for another ssh session, while they are open.
    @Published var form: SSHForm?
    private(set) var sessions: [TerminalInfo.ID: TerminalSession] = [:]
    var live = false
    /// How a session that is added starts.
    var launch: (TerminalInfo) throws -> TerminalLaunch
    private let files: LocalFiles?

    init(files: LocalFiles? = nil, launch: @escaping (TerminalInfo) throws -> TerminalLaunch) {
        self.files = files; self.launch = launch; list = files?.load(TerminalList.file, TerminalList()) ?? TerminalList()
        for i in list.all { sessions[i.id] = make(i) }
    }
    private func make(_ i: TerminalInfo) -> TerminalSession { TerminalSession(i, live: { [weak self] in self?.live ?? false }, launch: launch) }
    var session: TerminalSession { sessions[chosen]! }
    func name(_ id: TerminalInfo.ID) -> String { list[id]?.name ?? "" }

    func focus() { asked += 1 }
    /// One shell runs at a time: the one that is left is ended. A block that has not been run goes along to the new prompt.
    func change(to k: TerminalInfo.ID) {
        guard sessions[k] != nil, k != chosen else { focus(); return }
        let block = session.staged; session.end(); chosen = k
        if let block { session.stage(block) }
        focus()
    }
    func close() { live = false; for s in sessions.values { s.endAndWait() } }

    // MARK: Adding, renaming and deleting

    /// Nothing changes here when the list can't be kept.
    private func keep(_ l: TerminalList) throws { try files?.save(TerminalList.file, l); list = l }
    @discardableResult func add(_ kind: TerminalInfo.Kind, name: String = "", host: String = "", account: String = "") throws -> TerminalInfo.ID {
        var l = list; let i = try l.add(kind, name: name, host: host, account: account); try keep(l); sessions[i.id] = make(i); return i.id
    }
    func rename(_ id: TerminalInfo.ID, _ name: String) throws { var l = list; try l.rename(id, name); try keep(l); sessions[id]!.info = l[id]! }
    /// Ends the shell and what runs in it, waits until they are gone, and forgets the session. The list refuses the two that are built in.
    func remove(_ id: TerminalInfo.ID) throws {
        var l = list; let at = l.all.firstIndex { $0.id == id } ?? 0; try l.remove(id); try keep(l)
        if renaming == id { renaming = nil }
        let s = sessions[id]!, block = s.staged; s.endAndWait()
        if chosen == id { chosen = l.all[max(0, at - 1)].id; if let block { session.stage(block) }; focus() }
        sessions[id] = nil
    }
    func startRenaming(_ id: TerminalInfo.ID) { guard list[id] != nil else { return }; newName = name(id); nameProblem = nil; renaming = id }
    /// Return keeps the name. One that can't be used stays in its field with the reason.
    func finishRenaming() { guard let id = renaming else { return }; do { try rename(id, newName); renaming = nil; focus() } catch { nameProblem = error.localizedDescription } }
    /// Esc leaves the old name.
    func stopRenaming() { guard renaming != nil else { return }; renaming = nil; nameProblem = nil; focus() }
}
/// What is typed for another ssh session.
struct SSHForm: Equatable { var name = "", host = "", account = "", problem: String? }
/// Lets a code card send its block, without drawing the message again when something else changes.
struct Handoff: Equatable {
    let model: AppModel, message: Message?, script: HubScript?
    init(model: AppModel, message: Message) { self.model = model; self.message = message; self.script = nil }
    init(model: AppModel, script: HubScript) { self.model = model; self.message = nil; self.script = script }
    @MainActor func send(_ c: CodeBlock) {
        if let message { model.sendToTerminal(c, from: message) }
        else if let script { model.sendToTerminal(c, from: script) }
    }
    nonisolated static func == (a: Handoff, b: Handoff) -> Bool { a.model === b.model && a.message?.id == b.message?.id && a.script?.id == b.script?.id }
}
private struct HandoffKey: EnvironmentKey { static let defaultValue: Handoff? = nil }
extension EnvironmentValues { var handoff: Handoff? { get { self[HandoffKey.self] } set { self[HandoffKey.self] = newValue } } }

extension AppModel {
    /// ssh as Settings, Connection says, with the key the app's own connection uses, unless the session names another host or account.
    func terminalLaunch(_ i: TerminalInfo) throws -> TerminalLaunch {
        guard i.kind == .remote else { return .local() }
        if access.monitoring { throw HubError("This Mac is a read-only monitor and does not open remote terminal sessions.") }
        var a = prefs.address; if a.here { if i.host.isEmpty { return .local() }; a = Address() }
        if !i.host.isEmpty {
            if !a.hosts.contains(where: { HubProfile.normalHost($0) == HubProfile.normalHost(i.host) }) {
                // Another machine has its own SSH settings; never carry the hub's host-key alias or fallback addresses to it.
                let m = machineSetup.machines.first { MachineSetup.same($0.name, i.host) || $0.addresses.contains { HubProfile.normalHost($0) == HubProfile.normalHost(i.host) } } ?? HubNames.current.machineConfig(at: i.host) ?? HubProfile.edition().machineConfig(at: i.host)
                a.fallbacks = []; a.identity = m?.identity ?? ""; a.hostKeyAlias = m?.hostKeyAlias ?? ""
                if let m, HubProfile.normalHost(m.name) == HubProfile.normalHost(i.host), let first = m.addresses.first {
                    a.host = first
                    a.account = i.account.isEmpty && machineSetup.machine(m.name) != nil ? m.account : i.account
                    return try .remote(a, key: nil, keys: ThisMac.keys())
                }
            }
            a.host = i.host; a.account = i.account
        } else if !i.account.isEmpty { a.account = i.account }
        return try .remote(a, key: a == prefs.address ? hubLink?.key : nil, keys: ThisMac.keys())
    }
    /// Opens Terminal with the block at the prompt. Nothing is run until Return is pressed there.
    func sendToTerminal(_ c: CodeBlock, from x: Message) {
        guard let p = TerminalPaste(c.code) else { say("There is nothing in that block to send"); return }
        let title = snap.threads.first { $0.id == x.thread }?.title ?? x.thread.capitalized
        desk.session.stage(StagedBlock(paste: p, origin: TerminalOrigin(message: x.id, thread: x.thread, title: title, name: x.name, sent: x.sent), language: c.language.title))
        drawerOpen = true; desk.focus()
    }
    func showTerminal() { drawerOpen = true; desk.focus() }
    func sendToTerminal(_ c: CodeBlock, from s: HubScript) {
        guard let p = TerminalPaste(c.code) else { say("There is nothing in that script to send"); return }
        desk.session.stage(StagedBlock(paste: p, origin: TerminalOrigin(message: "", thread: "", title: s.path, name: s.name, sent: s.changed), language: c.language.title))
        drawerOpen = true; desk.focus()
    }
    func backToMessage() {
        guard let o = desk.session.staged?.origin else { return }
        if !o.message.isEmpty { reveal(o.message, in: o.thread) }
        else if !o.title.isEmpty { openKnowledge(.scripts); scriptsPick.chosen = o.title }
    }
    /// Asks first when a command still runs, because it would end with its shell.
    func pickSession(_ k: TerminalInfo.ID) {
        guard k != desk.chosen, desk.session.busy else { desk.change(to: k); return }
        let from = desk.name(desk.chosen), to = desk.name(k)
        dialog = Dialog(title: "End what runs in \(from)?", text: "A command is still running there. Changing to \(to) ends it.", ok: "End and Change", bad: true) { self.desk.change(to: k) }
    }
    func addLocalSession() { do { pickSession(try desk.add(.local)) } catch { say(error.localizedDescription) } }
    func askForSSHSession() { drawerOpen = true; if desk.form == nil { desk.form = SSHForm() } }
    func addSSHSession() {
        guard let f = desk.form else { return }
        do { let id = try desk.add(.remote, name: f.name, host: f.host, account: f.account); desk.form = nil; pickSession(id) } catch { desk.form?.problem = error.localizedDescription }
    }
    /// Deletes a session that was added. Asks first when a command still runs in it. The two built-in ones are refused here and again by the list.
    func deleteSession(_ id: TerminalInfo.ID) {
        guard let i = desk.list[id], let s = desk.sessions[id] else { return }
        let go = { do { try self.desk.remove(id) } catch { self.say(error.localizedDescription) } }
        guard !i.isBuiltIn, s.busy else { go(); return }
        dialog = Dialog(title: "Delete \(i.name)?", text: "A command is still running there. Deleting the session ends it.", ok: "End and Delete", bad: true) { go() }
    }
}
