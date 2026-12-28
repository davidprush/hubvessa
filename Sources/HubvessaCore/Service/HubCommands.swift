// The part of hubvessactl that is about the hub itself: setting it up, checking it, bots, projects, and what runs by itself.
import Foundation

public enum HubCommands {
    static let verbs: Set<String> = ["setup", "check", "guard", "bots", "wake", "connector", "shell", "ask", "project", "correction", "routine", "script", "review", "remove-retired"]
    static var help: String { """

          setup [--machine NAME] [--coordinator NAME] [--no-connector]
                                            make this account's hub, or add what an earlier one is missing; nothing is replaced
          check                             the hub's health, with a round trip of a message and a file
          guard                             whether a build may start here now; ends with an error when it may not
          bots | bots report FILE           the bot list, or the Coordinator's report as JSON: [{"name":…,"role":…,"about":…}]
          wake [status|run|adopt|off]       tell a webhook about new messages; set it up in the app, or adopt the earlier script's settings
          wake set URL [--bearer]           the key is read from standard input
          connector [status|serve]          the MCP connector for bots, on this Mac and its Tailscale address only
          shell [status]                    whether bots may log in here, and which keys Hubvessa added
          ask THREAD TEXT --option A --option B [--detail TEXT] [--many] [--no-other]
                                            a question with choices, shown as a card
          project [list] | project propose NAME --goal T --done T [--problem T] [--limits T] [--bot NAME]
          project check NAME --name CHECK --proof TEXT --passed|--failed
          project not-checked NAME --name WHAT --because WHY
          correction MISTAKE --fix TEXT [--kind impossible|fails|tested|written]
          routine NAME --bot NAME --event WHAT | --minutes N
          script NAME --does TEXT           fixed steps that are a script now
          review --broke T --fixed T --noisy T --merge T --ask T      each may repeat; suggestions only
          remove-retired                    delete a moved hub's old copy once its time is over
        """ }
    static func run(_ args: [String], base: URL, input: () -> Data) throws -> String {
        var w: [String] = [], o: [String: [String]] = [:], i = 1; let flags: Set = ["--bearer", "--many", "--no-other", "--passed", "--failed", "--no-connector", "--json"]
        while i < args.count { let a = args[i]; if a.hasPrefix("--") { if flags.contains(a) { o[a] = [""] } else { i += 1; guard i < args.count else { throw HubError("\(a) needs a value.") }; o[a, default: []].append(args[i]) } } else { w.append(a) }; i += 1 }
        func one(_ k: String) -> String? { o[k]?.last }; func need(_ k: String) throws -> String { guard let v = one(k) else { throw HubError("\(k) is missing. Run hubvessactl help.") }; return v }
        func lines(_ s: [SetupStep]) -> String { s.map { "\($0.ok ? "ok  " : "NO  ") \($0.name.padding(toLength: 16, withPad: " ", startingAt: 0)) \($0.proof)" }.joined(separator: "\n") }
        func text(_ s: String) -> String { s == "-" ? String(decoding: input(), as: UTF8.self).trimmingCharacters(in: .newlines) : s }
        let verb = args[0], sub = w.first, me = HubNames.bot, board = BoardFile(base), services = HubServices(base)
        func did(_ q: BoardAsk, _ s: String) throws -> String { _ = try board.answer(q, owner: false, by: me); return s }
        if !["setup", "check", "guard", "remove-retired"].contains(verb) { _ = try MessageStore(base.appending(path: "store")) }
        switch verb {
        case "setup":
            var n = HubNames.current; if let m = one("--machine") { n.machine = m }; if let c = one("--coordinator") { n.bot = c; n.key = Self.key(c) }
            let s = try HubSetup(base).create(n, connector: o["--no-connector"] == nil) + services.match(); try ShellAccess(base).match(); return lines(s)
        case "check": let s = HubSetup(base).check(); guard s.allSatisfy(\.ok) else { throw HubError("Not everything is well.\n" + lines(s)) }; return lines(s)
        case "guard": let g = HubGuard.read(base); guard g.problems.isEmpty else { throw HubError(g.line) }; return g.line
        case "bots":
            if sub == "report" {
                guard w.count == 2 else { throw HubError("Use: hubvessactl bots report FILE, or - for standard input") }; let d = w[1] == "-" ? input() : try Data(contentsOf: URL(fileURLWithPath: (w[1] as NSString).expandingTildeInPath)); struct R: Decodable { var name: String, role: String, about: String? }
                guard let l = try? JSONDecoder().decode([R].self, from: d) else { throw HubError("The report is a JSON list of name, role and about.") }
                let r = try RosterFile(base).report(l.map { x in guard let k = BotRole(rawValue: x.role) else { throw HubError("\(x.role) is not a role. Use \(BotRole.allCases.map(\.rawValue).joined(separator: ", ")).") }; return Bot(x.name, suggested: k, about: x.about ?? "") }, by: me); return "\(l.count) bots reported, \(r.waiting.count) roles wait for the owner"
            }
            let r = try RosterFile(base).read(); if o["--json"] != nil { return try ShellCommands.encoded(r) }; let t = Date().timeIntervalSince1970; return r.bots.isEmpty ? "No bots reported yet." : r.bots.map { "\($0.name) · \($0.role?.title ?? "suggested \($0.suggested?.title ?? "nothing")") · \($0.trust.title) · \($0.presence(at: t))\($0.missing == true ? " · not in the last report" : "")" }.joined(separator: "\n")
        case "wake":
            switch sub ?? "status" {
            case "status": return Wake.read(base).line + (WakeConfig.read(base) == nil ? "\nno webhook is set" : "")
            case "run": let r = try WakeRun(base).run(); guard r.failed == 0 else { throw HubError(r.problem ?? "A message was not delivered.") }; return "told \(r.sent)\(r.waiting > 0 ? ", \(r.waiting) wait for the next hour" : "")"
            case "set": guard w.count == 2 else { throw HubError("Use: hubvessactl wake set URL, with the key on standard input") }; try WakeConfig(url: w[1], secret: String(decoding: input(), as: UTF8.self), style: o["--bearer"] == nil ? .hmac : .bearer).write(base); try WakeRun(base).begin(); return lines(try services.match())
            case "adopt": try WakeAdopt.take(base); return lines(try services.match())
            case "off": services.stop(.wake); try? FileManager.default.removeItem(at: base.appending(path: WakeConfig.file)); return "off"
            default: throw HubError("wake takes status, run, set, adopt or off.")
            }
        case "connector":
            guard sub == "serve" else { let c = HubCard.read(base); return "\(c?.connector == true ? "on" : "off"), \(services.isLoaded(.connector) ? "running" : "not running"), \(BotLinks(base).all.count) bots have a key\n\(BotDesk(base).address)" }
            guard HubCard.read(base)?.connector == true else { throw HubError("The connector is off.") }; let c = Connector(base); try c.start(); withExtendedLifetime(c) { dispatchMain() }
        case "shell": let a = ShellAccess(base); return "\(HubCard.read(base)?.shell == true ? "on" : "off")\n\(a.keys.count) keys added by Hubvessa\(a.keys.isEmpty ? "" : ": " + a.keys.map(\.bot).joined(separator: ", "))\n\(a.others) other keys that Hubvessa does not manage"
        case "ask":
            guard w.count >= 2 else { throw HubError("Use: hubvessactl ask THREAD TEXT --option A --option B") }; let d = o["--detail"] ?? [], t = text(w.dropFirst().joined(separator: " "))
            var m = Message(thread: w[0], from: .bot, name: me, body: t); m.questions = [Question(t, (o["--option"] ?? []).enumerated().map { .init($1, $0 < d.count ? d[$0] : nil) }, many: o["--many"] != nil, other: o["--no-other"] == nil)]; let k = try MessageStore(base.appending(path: "store")).add(m); return "asked \(k.id.prefix(8)) in \(k.thread)"
        case "project":
            switch sub ?? "list" {
            case "list": let b = try board.read(); if o["--json"] != nil { return try ShellCommands.encoded(b) }; return b.works.isEmpty ? "No projects yet." : b.works.map { x in "\(x.name) · \(x.stage.title)\(x.bot.isEmpty ? "" : " · \(x.bot)")\n  done when: \(x.done)" + x.checks.map { "\n  \($0.ok ? "passed" : "FAILED") \($0.name): \($0.proof)" }.joined() + x.unchecked.map { "\n  \($0.line)" }.joined() }.joined(separator: "\n")
            case "propose": guard w.count >= 2 else { throw HubError("Give the project a name.") }; var x = Work(id: "", name: w.dropFirst().joined(separator: " "), from: me, made: 0); x.goal = try need("--goal"); x.done = try need("--done"); x.problem = one("--problem") ?? ""; x.limits = one("--limits") ?? ""; x.bot = one("--bot") ?? ""; var q = BoardAsk(.propose); q.work = x; return try did(q, "written down")
            case "check": guard o["--passed"] != nil || o["--failed"] != nil else { throw HubError("Say --passed or --failed.") }; var q = BoardAsk(.check, w.dropFirst().joined(separator: " ")); q.name = try need("--name"); q.text = try need("--proof"); q.ok = o["--failed"] == nil; return try did(q, "recorded")
            case "not-checked": var q = BoardAsk(.unchecked, w.dropFirst().joined(separator: " ")); q.name = try need("--name"); q.text = try need("--because"); return try did(q, "recorded")
            default: throw HubError("project takes list, propose, check or not-checked.")
            }
        case "correction": var q = BoardAsk(.correct); q.name = w.joined(separator: " "); q.text = try need("--fix"); q.kind = try one("--kind").map { guard let k = FixKind(rawValue: $0) else { throw HubError("--kind takes \(FixKind.allCases.map(\.rawValue).joined(separator: ", ")).") }; return k }; return try did(q, "logged")
        case "routine": var q = BoardAsk(.routine); q.name = w.joined(separator: " "); q.bot = one("--bot"); q.event = one("--event"); q.minutes = one("--minutes").flatMap(Int.init); return try did(q, "noted")
        case "script": var q = BoardAsk(.script); q.name = w.joined(separator: " "); q.text = try need("--does"); return try did(q, "noted")
        case "review": var q = BoardAsk(.review); q.review = Review(at: 0, by: "", broke: o["--broke"] ?? [], fixed: o["--fixed"] ?? [], noisy: o["--noisy"] ?? [], merge: o["--merge"] ?? [], ask: o["--ask"] ?? []); return try did(q, "kept; nothing changes until the owner says so")
        default: try HubMoveDesk(base).removeRetired(); return "removed"
        }
    }
    /// "Chief of Staff" becomes chief-of-staff.
    public static func key(_ name: String) -> String { let k = Bot.id(name).unicodeScalars.map { $0.isASCII ? String($0) : "-" }.joined().split(separator: "-").joined(separator: "-"); return k.isEmpty || k == "owner" ? "coordinator" : String(k.prefix(40)) }
}
/// Takes the address, key and list of sent messages from the script that hubs before 2.0.0 used. The script's own files stay as they are.
enum WakeAdopt {
    static func take(_ base: URL) throws {
        func text(_ p: String) throws -> String { guard let t = try? String(contentsOf: base.appending(path: p), encoding: .utf8) else { throw HubError("The earlier wake script's \(p) is not here.") }; return t }
        let s = try text(Wake.script); guard let u = s.firstMatch(of: /WEBHOOK_URL\s*=\s*"([^"]+)"/)?.1 else { throw HubError("The earlier script has no webhook address.") }
        var c = try WakeConfig(url: String(u), secret: try text(".webhook-secret"), style: .hmac); if let n = s.firstMatch(of: /"source":\s*"([^"]{1,60})"/)?.1 { c.source = String(n) }
        let sent = (try? JSONDecoder().decode([String].self, from: Data(try text(".webhook-sent.json").utf8))) ?? [], m = try MessageStore(base.appending(path: "store")); try c.write(base)
        try m.locked { try m.sql.together { for i in sent where UUID(uuidString: i) != nil { try m.sql.run("INSERT OR IGNORE INTO wakes(message,delivery,done) VALUES(?,?,?)", [.text(i), .text("before"), .real(m.now())]) } } }
    }
}
