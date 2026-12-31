// Building a hub, moving it, and what bots may do there. Everything here is started by the owner.
import SwiftUI
import AppKit
import HubvessaCore

enum HubPart: Int, CaseIterable { case hub, bots, ways, move; var title: String { switch self { case .hub: "Hub"; case .bots: "Bots"; case .ways: "Ways in"; case .move: "Move" } } }
/// What is under way, or how the last step ended.
struct HubTask { var doing: String?, steps: [SetupStep] = [], problem: String?, invite: String?, progress: MoveProgress? }
struct HubForm { var here = true, host = "", account = "", machine = "", coordinator = "", newBot = "", key = "", keyBot = "", webhook = "", secret = "", bearer = false, moveHere = false, moveHost = "", moveAccount = "", days = 14, carry = false }
enum Welcome: Equatable { case choose, form, connect, machines }
/// Where a hub is, in the form both ends of a move are remembered.
struct HubPlaceInfo: Codable, Equatable {
    var way: Preferences.Way, host: String, account: String, helper: String, name: String
    var fallbacks: [String]? = nil, identity: String? = nil, hostKeyAlias: String? = nil
    init(way: Preferences.Way, host: String, account: String, helper: String, name: String, fallbacks: [String]? = nil, identity: String? = nil, hostKeyAlias: String? = nil) {
        self.way = way; self.host = host; self.account = account; self.helper = helper; self.name = name
        self.fallbacks = fallbacks; self.identity = identity; self.hostKeyAlias = hostKeyAlias
    }
    var address: Address {
        if way == .mac { return .onThisMac(helper) }
        let profile = HubProfile.edition()
        let known = (HubNames.current.machineConfig(at: host) ?? profile.machineConfig(at: host))
        let isConfigured = fallbacks != nil || identity != nil || hostKeyAlias != nil
        if isConfigured {
            return Address(host: host, account: account, helper: helper, fallbacks: fallbacks ?? [], identity: identity ?? "", hostKeyAlias: hostKeyAlias ?? "")
        }
        return Address(host: host, account: account, helper: helper, fallbacks: (known?.addresses ?? []).filter { HubProfile.normalHost($0) != HubProfile.normalHost(host) }, identity: known?.identity ?? "", hostKeyAlias: known?.hostKeyAlias ?? "")
    }
    func sameHub(as other: HubPlaceInfo) -> Bool {
        way == other.way && HubProfile.normalHost(host) == HubProfile.normalHost(other.host) && account == other.account && helper == other.helper
    }
}
struct MoveEnds: Codable, Equatable { var from: HubPlaceInfo, to: HubPlaceInfo }

extension AppModel {
    static let hubSection = "Hub & Bots"
    var isBusy: Bool { hubTask.doing != nil }
    /// Helpers before 2.0.0 know nothing of this page. They have to be brought up to date first.
    var hubIsNew: Bool { helperVersion.map { $0.compare("2.0.0", options: .numeric) != .orderedAscending } ?? false }
    var place: HubPlaceInfo {
        var h = HubPlaceInfo(way: prefs.way, host: prefs.way == .local ? prefs.localHost : prefs.way == .ssh ? prefs.sshHost : "", account: prefs.account, helper: prefs.helper, name: HubNames.machine)
        if prefs.way != .mac && !prefs.profileConnection.isEmpty {
            h.fallbacks = prefs.fallbacks; h.identity = prefs.identity; h.hostKeyAlias = prefs.hostKeyAlias
        } else if prefs.way != .mac {
            h.fallbacks = prefs.fallbacks.isEmpty ? nil : prefs.fallbacks
            h.identity = prefs.identity.isEmpty ? nil : prefs.identity
            h.hostKeyAlias = prefs.hostKeyAlias.isEmpty ? nil : prefs.hostKeyAlias
        }
        return h
    }
    func use(_ h: HubPlaceInfo) {
        prefs.way = h.way; if h.way == .local { prefs.localHost = h.host } else if h.way == .ssh { prefs.sshHost = h.host }
        if h.way != .mac {
            let a = h.address
            prefs.account = h.account; prefs.fallbacks = a.fallbacks; prefs.identity = a.identity; prefs.hostKeyAlias = a.hostKeyAlias
        }
        prefs.helper = h.helper; reconnect()
    }
    static func info(here: Bool, host: String, account: String, helper: String, name: String) -> HubPlaceInfo {
        let h = host.trimmingCharacters(in: .whitespaces); return HubPlaceInfo(way: here ? .mac : h.hasSuffix(".local") ? .local : .ssh, host: here ? "" : h, account: here ? "" : account.trimmingCharacters(in: .whitespaces), helper: helper, name: name)
    }

    // MARK: Asking

    /// One request for this page. What it answers is shown; a refusal is said in the hub's own words.
    @discardableResult func tellBots(_ q: BotAsk) async -> BotAnswer? {
        var r = Request(.bots); r.bot = q; let at = round; if q.step != .list { hubTask.problem = nil }
        do { guard let a = try await hub.call(r).bots, at == round else { return nil }; botInfo = a; roster = a.roster.flatMap { $0.bots.isEmpty ? nil : $0 }; if let s = a.steps { hubTask.steps = s }; if q.step == .role { await refresh() }; return a }
        catch { guard at == round else { return nil }; hubTask.problem = error.localizedDescription; return nil }
    }
    func loadBots() async { guard online, hubIsNew else { return }; await tellBots(BotAsk(.list)) }
    func setRole(_ b: Bot, _ r: BotRole) {
        var q = BotAsk(.role, b.id); q.role = r
        guard r == .coordinator, let c = roster?.coordinator, c.id != b.id else { Task { await tellBots(q) }; return }
        q.replace = true; dialog = Dialog(title: "Make \(b.name) the Coordinator?", text: "A hub has one Coordinator. \(c.name) becomes a specialist. Messages in the first conversation go to \(b.name) from now on, and what was said there stays.", ok: "Make Coordinator") { Task { await self.tellBots(q) } }
    }
    func forget(_ b: Bot) { dialog = Dialog(title: "Remove \(b.name) from this hub?", text: "Its keys for this hub stop working at once. The bot itself, its messages and its projects stay.", ok: "Remove", bad: true) { Task { await self.tellBots(BotAsk(.forget, b.id)) } } }
    func addBot() { let n = hubForm.newBot; var q = BotAsk(.add); q.text = n; q.role = .specialist; Task { if await tellBots(q) != nil { hubForm.newBot = "" } } }
    /// The key is shown once, inside the text for the bot. An earlier key of this bot ends.
    func invite(_ b: Bot) {
        let go = { Task { if let t = await self.tellBots(BotAsk(.link, b.id))?.text { self.hubTask.invite = t } } }
        if botInfo?.links?.contains(b.id) == true { dialog = Dialog(title: "Make a new key for \(b.name)?", text: "The key it has now stops working at once.", ok: "Make new key") { _ = go() } } else { _ = go() }
    }
    func copyInvite() { guard let t = hubTask.invite else { return }; let p = NSPasteboard.general; p.clearContents(); p.setString(t, forType: .string); p.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")); say("Copied. It holds a key, so paste it to that bot only") }
    func setAccess(connector: Bool? = nil, shell: Bool? = nil) {
        var q = BotAsk(.access); q.connector = connector; q.shell = shell
        guard shell == true else { Task { await tellBots(q) }; return }
        dialog = Dialog(title: "Turn on the full shell?", text: "A bot with a key can then do whatever the hub's account can do on \(HubNames.machine), not only hub work. Turn it on when a bot has to build software there.", ok: "Turn on", bad: true) { Task { await self.tellBots(q) } }
    }
    func addShellKey() { var q = BotAsk(.addKey, hubForm.keyBot); q.text = hubForm.key; Task { if await tellBots(q) != nil { hubForm.key = "" } } }
    func setWake(on: Bool) { var q = BotAsk(.wake); if on { q.url = hubForm.webhook; q.text = hubForm.secret; q.style = hubForm.bearer ? .bearer : .hmac }; Task { if await tellBots(q) != nil { hubForm.secret = ""; hubForm.webhook = "" } } }

    // MARK: Building a hub

    /// Puts the helper on that Mac and makes the hub there. What is already there stays as it is.
    func buildHub(at h: HubPlaceInfo, machine: String, coordinator: String) async -> Bool {
        if access.monitoring { hubTask.problem = "This Mac is a read-only monitor."; return false }
        guard !isBusy else { return false }; hubTask = HubTask(doing: "Checking \(h.way == .mac ? "this Mac" : h.host)")
        defer { hubTask.doing = nil }
        do {
            guard let u = HelperFile.inApp() else { throw HubError("The helper is missing from this copy of Hubvessa.") }
            let s = HubShell(h.address); let v = try await s.run("/usr/bin/uname -m; /usr/bin/sw_vers -productVersion").split(separator: "\n").map(String.init)
            guard v.first == "arm64" else { throw HubError("A hub needs a Mac with Apple Silicon.") }; guard let n = v.last?.split(separator: ".").first.flatMap({ Int($0) }), n >= 15 else { throw HubError("A hub needs macOS 15 or newer.") }
            hubTask.steps.append(SetupStep("Mac", "Apple Silicon, macOS \(v.last ?? "")")); hubTask.doing = "Placing the helper"
            let p = try await HelperFile(u).install(s, at: h.helper); hubTask.steps.append(SetupStep("Helper", "\(p.version), \(p.changed ? "placed and compared by SHA-256" : "already there")\(p.kept == nil ? "" : ", earlier one kept")")); hubTask.doing = "Making the hub"
            var c = HubShell.path(h.helper) + " setup"; if !machine.isEmpty { c += " --machine " + HubShell.quoted(machine) }; if !coordinator.isEmpty { c += " --coordinator " + HubShell.quoted(coordinator) }
            let out = try await s.run(c, within: 120); hubTask.steps += out.split(separator: "\n").map { l in SetupStep(String(l.dropFirst(4).prefix(16)).trimmingCharacters(in: .whitespaces), String(l.dropFirst(21)), l.hasPrefix("ok")) }
            use(h); await refresh(); await loadBots(); return true
        } catch { hubTask.problem = error.localizedDescription; return false }
    }
    /// Takes over the hub that is connected: the helper of this app is put there, and what an earlier hub is missing is added.
    func updateHub() { let h = place; Task { _ = await buildHub(at: h, machine: "", coordinator: "") } }
    func buildFromForm() async -> Bool {
        let f = hubForm, h = Self.info(here: f.here, host: f.host, account: f.account, helper: Address.usualHelper, name: f.machine)
        if !f.here, h.host.isEmpty { hubTask.problem = "Give the name or address of the other Mac."; return false }
        return await buildHub(at: h, machine: f.machine.trimmingCharacters(in: .whitespaces).isEmpty ? (f.here ? mac : f.host.split(separator: ".").first.map(String.init) ?? f.host) : f.machine, coordinator: f.coordinator.trimmingCharacters(in: .whitespaces))
    }
    func checkHub() { Task { hubTask.doing = "Checking"; await tellBots(BotAsk(.check)); hubTask.doing = nil } }

    // MARK: Moving it

    private var journal: URL { files.folder.appending(path: "move.json") }
    var move: MoveJournal? { HubMover.journal(journal) }
    var ends: MoveEnds? { files.load("move-ends.json", nil) }
    private func mover(_ e: MoveEnds) -> HubMover { let c = connect; return HubMover(from: { c(e.from.address) }, to: { c(e.to.address) }, names: (e.from.name, e.to.name), journal: journal) }
    func askToMove() {
        let f = hubForm, n = f.moveHere ? mac : f.moveHost.split(separator: ".").first.map(String.init) ?? "", t = Self.info(here: f.moveHere, host: f.moveHost, account: f.moveAccount, helper: Address.usualHelper, name: n)
        guard f.moveHere || !t.host.isEmpty else { hubTask.problem = "Give the name or address of the other Mac."; return }; guard !t.sameHub(as: place) else { hubTask.problem = "The hub is there already."; return }
        dialog = Dialog(title: "Move the hub to \(n)?", text: "\(HubNames.machine) is paused while everything is copied and every file is compared by SHA-256. Only then does \(n) become the hub. \(HubNames.machine) keeps a read-only copy for \(f.days) days.", ok: "Move hub") { Task { await self.moveHub(MoveEnds(from: self.place, to: t), days: f.days, carry: f.carry) } }
    }
    func moveHub(_ e: MoveEnds, days: Int, carry: Bool, helper: Bool = true) async {
        guard !isBusy else { return }; hubTask = HubTask(doing: "Preparing \(e.to.name)"); defer { hubTask.doing = nil; hubTask.progress = nil }
        do {
            if helper { guard let u = HelperFile.inApp() else { throw HubError("The helper is missing from this copy of Hubvessa.") }; let h = try HelperFile(u); _ = try await h.install(HubShell(e.to.address), at: e.to.helper) }
            var q = Request(.hub); q.ask = HubAsk(.state); let names = carry ? try await hub.call(q).hub?.state?.folders ?? [] : []; try files.save("move-ends.json", e)
            let j = try await mover(e).move(keepFor: days, folders: names) { p in Task { @MainActor in if self.isBusy { self.hubTask.progress = p; self.hubTask.doing = p.doing } } }
            await moved(j, e)
        } catch { hubTask.problem = error.localizedDescription }
    }
    private func moved(_ j: MoveJournal, _ e: MoveEnds) async {
        hubTask.steps = [SetupStep("Copied", "\(j.files) files, \(When.size(j.bytes))"), SetupStep("Compared", "every SHA-256 matches, \(j.seal.prefix(12))…"), SetupStep("In use", e.to.name), SetupStep("Kept", "\(e.from.name), read-only until \(j.keepUntil.map { When.date($0) } ?? "its time is over")")]
        if !j.missing.isEmpty { hubTask.steps.append(SetupStep("Not there yet", "\(j.missing.joined(separator: ", ")): these places are not on \(e.to.name)", false)) }
        // What ran by itself on the old hub ends there and starts on the new one.
        let old = connect(e.from.address); var q = Request(.bots); q.bot = BotAsk(.settle); _ = try? await old.call(q); (old as? HubLink)?.close()
        use(e.to); await refresh(); if let s = await tellBots(BotAsk(.settle))?.steps { hubTask.steps = hubTask.steps.isEmpty ? s : hubTask.steps + s.filter { !$0.ok } }
    }
    /// After a cut: one hub is in use again, the old or the new one.
    func finishMove() async {
        guard let e = ends, !isBusy else { return }; hubTask = HubTask(doing: "Looking at both Macs"); defer { hubTask.doing = nil }
        do { switch try await mover(e).recover() { case .newHub: if let j = move { await moved(j, e) }; case .oldHub: use(e.from); hubTask.steps = [SetupStep("In use", "\(e.from.name), as before the move")]; case .nothing: break } } catch { hubTask.problem = error.localizedDescription }
    }
    func undoMove() async {
        guard let e = ends, !isBusy else { return }; hubTask = HubTask(doing: "Going back"); defer { hubTask.doing = nil }
        do {
            guard try await mover(e).rollBack() else { hubTask.problem = "\(e.to.name) has new messages or changes, so going back at once would lose them. Move the hub back instead."; hubForm.moveHere = e.from.way == .mac; hubForm.moveHost = e.from.host; hubForm.moveAccount = e.from.account; return }
            let new = connect(e.to.address); var q = Request(.bots); q.bot = BotAsk(.settle); _ = try? await new.call(q); (new as? HubLink)?.close()
            use(e.from); await refresh(); await tellBots(BotAsk(.settle)); hubTask.steps = [SetupStep("In use", "\(e.from.name), as before the move")]
        } catch { hubTask.problem = error.localizedDescription }
    }

    // MARK: The first start

    /// Someone new to Hubvessa is asked where the hub is. A copy that has settings is never asked.
    public func greet() { guard !FileManager.default.fileExists(atPath: files.folder.appending(path: "settings.json").path), prefs.address.problem != nil || prefs.way == .mac else { return }; hubForm.machine = mac; welcome = .choose }
    func leaveWelcome() { welcome = nil; savePrefs() }
}
extension When { static func date(_ t: Double) -> String { Date(timeIntervalSince1970: t).formatted(Date.FormatStyle(locale: Locale(identifier: "en_US")).month(.abbreviated).day().year()) } }
