// Answers what the Hub & Bots page asks: the bot list, their keys, both ways in, the wake bridge and the setup checks.
import Foundation

public struct BotDesk: Sendable {
    let base: URL, services: HubServices, shell: ShellAccess
    public init(_ base: URL, services: HubServices? = nil, shell: ShellAccess? = nil) { self.base = base; self.services = services ?? HubServices(base); self.shell = shell ?? ShellAccess(base) }

    public func answer(_ q: BotAsk) throws -> BotAnswer {
        var r = BotAnswer(); let f = RosterFile(base), links = BotLinks(base)
        func card(_ c: (inout HubCard) -> Void) throws { try HubCard.mayChange(base); guard var k = HubCard.read(base) else { throw HubError("Set the hub up first.") }; c(&k); try k.write(base) }
        switch q.step {
        case .list: break
        case .role: guard let x = q.role else { throw HubError("Which role?") }; let r = try f.setRole(q.bot, x, replace: q.replace == true); if x == .coordinator, let c = r.coordinator { try MessageStore(base.appending(path: "store")).lead(c.name) }
        case .trust:
            guard let t = q.trust else { throw HubError("Which step?") }; let b = try BoardFile(base).read(), r = try f.read(); guard let x = r.bots.first(where: { $0.id == q.bot }) else { throw HubError("That bot is not on the list.") }
            if b.has(.trust) { let n = b.proved(x.name); if t == .save, x.trust == .correct, n < 1 { throw HubError("\(x.name) needs one checked project first.") }; if t == .letGo, x.trust != .letGo { guard x.trust == .save else { throw HubError("One step at a time: Save comes before Let go.") }; guard n >= 3 else { throw HubError("\(x.name) has \(n) of 3 checked projects.") } } }
            _ = try f.setTrust(q.bot, t)
        case .confirm: _ = try f.confirm()
        case .add: _ = try f.add(q.text ?? "", q.role ?? .specialist)
        case .forget: _ = try f.forget(q.bot); try links.remove(q.bot); try shell.remove(q.bot)
        case .link: let b = try f.read().bots.first { $0.id == q.bot }; guard let b else { throw HubError("That bot is not on the list.") }; r.key = try links.make(b.name); r.text = Self.invite(b, machine: HubNames.machine, address: address, key: r.key!)
        case .unlink: try links.remove(q.bot)
        case .access: try card { k in if let c = q.connector { k.connector = c }; if let s = q.shell { k.shell = s } }; try shell.match(); r.steps = try services.match()
        case .addKey: let n = try f.read().bots.first { $0.id == q.bot }?.name ?? q.bot; try shell.add(Bot.id(n), q.text ?? "")
        case .dropKey: try shell.remove(q.bot)
        case .wake:
            if let u = q.url, !u.isEmpty { try WakeConfig(url: u, secret: q.text ?? "", style: q.style ?? .hmac).write(base); try WakeRun(base).begin() } else { try HubCard.mayChange(base); services.stop(.wake); try? FileManager.default.removeItem(at: base.appending(path: WakeConfig.file)) }
            r.steps = try services.match()
        case .setup: r.steps = try HubSetup(base).create() + services.match(); try shell.match()
        case .settle: r.steps = try services.match(); try shell.match()
        case .check: r.steps = HubSetup(base).check()
        case .soak: try HubTemplates.renewSoak(base)
        case .guide: r.text = Self.first(machine: HubNames.machine, address: address)
        }
        r.roster = try f.read(); r.card = HubCard.read(base); r.links = links.all.map(\.bot); r.shellKeys = shell.keys.map(\.bot); r.otherKeys = shell.others; r.address = address; r.oldSoak = HubTemplates.hasOldSoak(base); r.wakes = WakeConfig.read(base).flatMap { URLComponents(string: $0.url)?.host }
        return r
    }
    /// The Tailscale address when this Mac has one. Without it the connector can be used on this Mac only.
    var address: String { "http://\(Connector.places().last ?? "127.0.0.1"):\(HubCard.read(base)?.port ?? Connector.port)/mcp" }

    static func first(machine: String, address: String) -> String { """
        You are the Coordinator of my Hubvessa hub on \(machine).

        1. Report every bot that is active for me now: name, what it does, and the role you suggest (coordinator, builder, researcher, reviewer, ops or specialist). Exactly one is the Coordinator, and that is you.
        2. I confirm or change the roles in Hubvessa.
        3. Then read the guide hub/guides/coordinator.md on the hub and send me one message there.

        Change nothing else before I say go.
        """ }
    static func invite(_ b: Bot, machine: String, address: String, key: String) -> String { """
        Connect to my Hubvessa hub on \(machine) with this MCP server.

        Name: Hubvessa
        Address: \(address)
        Header: Authorization: Bearer \(key)

        The key is yours alone, \(b.name). Keep it in your secrets, not in a chat or a file. If the address starts with http://100., reach it over my Tailscale network.
        \(b.role == .coordinator ? "Then call report_bots with every bot that is active for me: name, what it does and the role you suggest. I confirm the roles in Hubvessa. After that, call hub_status, read hub/guides/coordinator.md and send me one message." : "Then call hub_status and read hub/guides/ways-in.md.")
        """ }
}
