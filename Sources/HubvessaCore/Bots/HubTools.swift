// What a bot can do through the connector. Each tool works on the hub's own records; none runs a command or reaches another file of this Mac.
import Foundation

public struct HubTools: Sendable {
    let base: URL
    public init(_ base: URL) { self.base = base }
    private static func tool(_ n: String, _ d: String, _ p: [String: Any] = [:], needs: [String] = []) -> [String: Any] { ["name": n, "description": d, "inputSchema": ["type": "object", "properties": p, "required": needs, "additionalProperties": false]] }
    private static func s(_ d: String) -> [String: Any] { ["type": "string", "description": d] }
    private static func l(_ d: String) -> [String: Any] { ["type": "array", "description": d, "items": ["type": "string"]] }
    static var list: [[String: Any]] {
        let roles = BotRole.allCases.map(\.rawValue), q: [String: Any] = ["type": "array", "maxItems": Question.most, "description": "Questions shown as cards. The owner's reply answers them.", "items": ["type": "object", "properties": ["text": s("The question."), "options": ["type": "array", "maxItems": 6, "items": ["type": "object", "properties": ["label": s("The choice, short."), "detail": s("One line about it.")], "required": ["label"]]], "many": ["type": "boolean", "description": "More than one choice may be picked."], "other": ["type": "boolean", "description": "The owner may write an answer instead. True unless given."]], "required": ["text", "options"]] as [String: Any]]
        return [
            tool("hub_status", "What the hub is called, its bots, unread messages, habits that are on, open projects and whether a build may start on its Mac."),
            tool("report_bots", "Coordinator: report every bot that is active for the owner. Roles are suggestions; the owner confirms them.", ["bots": ["type": "array", "items": ["type": "object", "properties": ["name": s("The bot's name."), "role": ["type": "string", "enum": roles], "about": s("What it does, in one line.")], "required": ["name", "role"]] as [String: Any]]], needs: ["bots"]),
            tool("inbox", "Coordinator: messages from the owner not read yet. Other bots: the newest that name them with @. Looking marks nothing."),
            tool("read_conversation", "The newest messages of a conversation, oldest first.", ["thread": s("Its id. The Coordinator's unless given."), "limit": ["type": "integer", "minimum": 1, "maximum": 100]]),
            tool("send_message", "Write to the owner.", ["text": s("Markdown."), "thread": s("The Coordinator's conversation unless given."), "reply_to": s("Id of the message this answers."), "decision": ["type": "boolean"], "questions": q], needs: ["text"]),
            tool("mark_read", "Coordinator: mark messages as read when you act on them.", ["ids": l("Message ids.")], needs: ["ids"]),
            tool("set_activity", "Show what you are doing, for some minutes. Empty text ends it.", ["text": s("One line."), "minutes": ["type": "integer", "minimum": 1, "maximum": 1440]], needs: ["text"]),
            tool("search_messages", "Full-text search over messages.", ["words": s("All of them must be there.")], needs: ["words"]),
            tool("read_hub", "List a folder or read a text file of the hub's records, such as roadmap, plans, rules, skills or guides. Read-only.", ["path": s("For example guides/coordinator.md. Empty lists the top.")]),
            tool("get_attachment", "Part of a file sent with a message, as base64.", ["id": s("The attachment's id."), "offset": ["type": "integer", "minimum": 0]], needs: ["id"]),
            tool("list_projects", "Projects with their goal, limits, done line, checks and what was not checked. Corrections, routines and scripts too."),
            tool("propose_project", "Say the goal, problem and limits back, with one line that says when it is done. The owner agrees before work starts.", ["name": s("Short."), "goal": s("What the owner wants at the end."), "problem": s("Why."), "limits": s("What must not be touched or decided."), "done": s("One sentence that can be checked."), "bot": s("Who does the work."), "replaces": s("Name of the project this rewords.")], needs: ["name", "goal", "done"]),
            tool("record_check", "Record one check of a project with its proof.", ["project": s("Its name or id."), "check": s("What was checked."), "proof": s("Test result, link, file or number."), "passed": ["type": "boolean"]], needs: ["project", "check", "proof", "passed"]),
            tool("record_not_checked", "Say what was not opened or run, and why.", ["project": s("Its name or id."), "what": s("What."), "why": s("Because …")], needs: ["project", "what", "why"]),
            tool("log_correction", "Log a mistake and its fix. The second time, the fix belongs at the source.", ["mistake": s("The same words each time."), "fix": s("What was changed."), "kind": ["type": "string", "enum": FixKind.allCases.map(\.rawValue)]], needs: ["mistake", "fix"]),
            tool("report_routine", "Tell the hub about a routine: what wakes it, or how often it runs.", ["name": s("Its name."), "bot": s("The bot it runs in."), "event": s("What wakes it."), "minutes": ["type": "integer", "minimum": 1]], needs: ["name"]),
            tool("report_script", "Tell the hub that fixed steps are a script now.", ["name": s("Same name as the check it replaces."), "does": s("What it prints.")], needs: ["name", "does"]),
            tool("weekly_review", "One look over all bots a week. Suggestions only.", ["broke": l("What broke."), "fixed": l("What was fixed."), "noisy": l("What made noise."), "merge": l("What could be one."), "ask": l("What needs the owner.")]),
        ]
    }
    static let names = Set(list.compactMap { $0["name"] as? String })

    func call(_ n: String, _ a: [String: Any], as who: BotLink) throws -> String {
        func t(_ k: String) -> String? { a[k] as? String }; func need(_ k: String) throws -> String { guard let v = t(k) else { throw HubError("\(k) is missing.") }; return v }
        let f = RosterFile(base), roster = try f.read(), leads = roster.coordinator.map { $0.id == who.bot } ?? true, board = BoardFile(base)
        func lead() throws { guard leads else { throw HubError("\(roster.coordinator!.name) does this. You are \(who.name).") } }
        func say(_ s: String) throws -> String { try? f.heard(who.name); return s }
        func full(_ s: MessageStore, _ id: String) throws -> Message { let m = id.count >= 4 && id.allSatisfy({ $0.isASCII && $0.isHexDigit || $0 == "-" }) ? try s.locked { try s.messages("WHERE m.id LIKE ? LIMIT 2", [.text(id + "%")]) } : []; guard m.count == 1 else { throw HubError("No single message has the id \(id).") }; return m[0] }
        func did(_ q: BoardAsk, _ s: String) throws -> String { _ = try board.answer(q, owner: false, by: who.name); return try say(s) }
        // What a tool with a store needs. A move in progress refuses changes with its own words.
        func store() throws -> MessageStore { try MessageStore(base.appending(path: "store")) }
        switch n {
        case "hub_status":
            let s = try store(), b = try board.read(), g = HubGuard.read(base), c = HubCard.read(base)
            var o: [String] = ["Hub: \(HubNames.machine). You are \(who.name)\(leads ? ", the Coordinator" : "")."]
            o.append("Conversations: " + (try s.snapshot(for: .bot, thread: nil).threads.map { "\($0.id) (\($0.unread) unread)" }.joined(separator: ", ")))
            o.append(roster.bots.isEmpty ? "Bots: none reported yet. Call report_bots." : "Bots: " + roster.bots.map { b in "\(b.name), \(b.role?.title ?? "role not confirmed"), \(b.trust.title)" }.joined(separator: "; "))
            o.append("Builds on this Mac: \(g.line)"); o.append("Projects: \(b.works.filter { $0.finished == nil }.count) open")
            if !b.habits.isEmpty { o.append("Habits that are on:"); for h in b.habits.sorted(by: { $0.rawValue < $1.rawValue }) { o.append("- \(h.title). \(h.effect)") } }
            if leads, b.reviewIsDue(at: Date().timeIntervalSince1970) { o.append("The weekly review is due.") }; if let r = c?.refusal() { o.append(r) }
            return try say(o.joined(separator: "\n"))
        case "report_bots":
            try lead(); guard let l = a["bots"] as? [[String: Any]] else { throw HubError("bots is missing.") }
            let b = try l.map { x in guard let n = x["name"] as? String, let r = (x["role"] as? String).flatMap(BotRole.init) else { throw HubError("Each bot needs a name and one of these roles: \(BotRole.allCases.map(\.rawValue).joined(separator: ", ")).") }; return Bot(n, suggested: r, about: x["about"] as? String ?? "") }
            let r = try f.report(b, by: who.name); return try say("\(b.count) bots reported. \(r.waiting.count) roles wait for the owner.\(try board.read().has(.fewBots) && b.count > 15 ? " That is more than 15; say which could be one." : "")")
        case "inbox":
            let s = try store(); let m = leads ? try s.unread(for: .bot) : try s.locked { try s.messages("WHERE m.side='owner' ORDER BY m.seq DESC LIMIT 300", []) }.filter { Mentions.of($0.body, roster.bots).contains { $0.id == who.bot } }.prefix(20).reversed(); return try say(m.isEmpty ? "Nothing new." : m.map { Self.text($0) }.joined(separator: "\n\n"))
        case "read_conversation": let m = try store().snapshot(for: .bot, thread: t("thread") ?? HubNames.key, limit: min(100, max(1, a["limit"] as? Int ?? 30))).messages; return try say(m.isEmpty ? "No messages." : m.map { Self.text($0) }.joined(separator: "\n\n"))
        case "send_message":
            let s = try store(); var m = Message(thread: t("thread") ?? HubNames.key, from: .bot, name: who.name, body: try need("text"), decision: a["decision"] as? Bool ?? false)
            if let r = t("reply_to") { let o = try full(s, r); m.replyTo = o.id; m.thread = o.thread }; if !leads { m.bot = who.bot }
            if let q = a["questions"] { guard let d = try? JSONSerialization.data(withJSONObject: q), let x = try? JSONDecoder().decode([Question].self, from: d) else { throw HubError("The questions are not complete.") }; m.questions = x }
            let k = try s.add(m); return try say("Stored \(k.id) in \(k.thread).")
        case "mark_read": try lead(); let s = try store(); guard let i = a["ids"] as? [String], !i.isEmpty else { throw HubError("ids is missing.") }; return try say("Marked \(try s.markRead(by: .bot, ids: i.map { try full(s, $0).id })) as read.")
        case "set_activity":
            let x = try need("text"), sec = Double(a["minutes"] as? Int ?? 10) * 60; try f.heard(who.name, doing: x, for: sec); if leads { let s = try store(); if x.isEmpty { try s.clearActivity(HubNames.key) } else { try s.setActivity(HubNames.key, x, ttl: min(Activity.longest, max(1, sec))) } }; return x.isEmpty ? "Ended." : "Shown for \(Int(sec / 60)) minutes."
        case "search_messages": let m = try store().search(try need("words"), kinds: []); return try say(m.isEmpty ? "No matches." : m.prefix(40).map { Self.text($0) }.joined(separator: "\n\n"))
        case "read_hub":
            var p = (t("path") ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/ ")); if p == "hub" { p = "" } else if p.hasPrefix("hub/") { p = String(p.dropFirst(4)) }; let h = HubFolder(base)
            // Listing a file would only say that it is empty, so what the path is comes first.
            if try p.isEmpty || h.place(p).resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true { let l = try h.list(p); return try say((l.folders.map { "\($0.path)/  \($0.count) items" } + l.files.map { "\($0.path)  \($0.size) bytes" }).joined(separator: "\n").or("Empty.")) }
            let k = try h.look(p); guard let x = k.text else { throw HubError("\(p) is not a text file.") }; return try say(x + (k.cut ? "\n(The rest is not shown.)" : ""))
        case "get_attachment":
            let s = try store(), id = try need("id"), off = max(0, a["offset"] as? Int ?? 0); guard let x = try s.attachment(id) else { throw HubError("No attachment has the id \(id).") }; let d = try s.piece(id, offset: off, length: 1 << 18)
            return try say(String(decoding: Connector.out(["name": x.name, "size": x.size, "sha256": x.sha256, "offset": off, "next": off + d.count < x.size ? off + d.count : NSNull(), "base64": d.base64EncodedString()]), as: UTF8.self))
        case "list_projects": let b = try board.read(), e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; return try say(String(decoding: try e.encode(b), as: UTF8.self))
        case "propose_project":
            var w = Work(id: "", name: try need("name"), from: who.name, made: 0); w.goal = try need("goal"); w.done = try need("done"); w.problem = t("problem") ?? ""; w.limits = t("limits") ?? ""; w.bot = t("bot") ?? ""
            var q = BoardAsk(t("replaces") == nil ? .propose : .edit, t("replaces") ?? ""); q.work = w; let r = try board.answer(q, owner: false, by: who.name); return try say(r.works.first { $0.name.lowercased() == w.name.trimmingCharacters(in: .whitespaces).lowercased() }?.agreed == nil ? "Written down. Wait until the owner agrees." : "Written down. Work may start.")
        case "record_check": var q = BoardAsk(.check, try need("project")); q.name = try need("check"); q.text = try need("proof"); guard let ok = a["passed"] as? Bool else { throw HubError("passed is missing.") }; q.ok = ok; return try did(q, "Recorded.")
        case "record_not_checked": var q = BoardAsk(.unchecked, try need("project")); q.name = try need("what"); q.text = try need("why"); return try did(q, "Recorded.")
        case "log_correction": var q = BoardAsk(.correct); q.name = try need("mistake"); q.text = try need("fix"); q.kind = try t("kind").map { guard let k = FixKind(rawValue: $0) else { throw HubError("kind is one of \(FixKind.allCases.map(\.rawValue).joined(separator: ", ")).") }; return k }; return try did(q, "Logged.")
        case "report_routine": var q = BoardAsk(.routine); q.name = try need("name"); q.bot = t("bot"); q.event = t("event"); q.minutes = a["minutes"] as? Int; return try did(q, "Noted.")
        case "report_script": var q = BoardAsk(.script); q.name = try need("name"); q.text = try need("does"); return try did(q, "Noted.")
        case "weekly_review": try lead(); func l(_ k: String) -> [String] { a[k] as? [String] ?? [] }; var q = BoardAsk(.review); q.review = Review(at: 0, by: "", broke: l("broke"), fixed: l("fixed"), noisy: l("noisy"), merge: l("merge"), ask: l("ask")); return try did(q, "Kept. Nothing changes until the owner says so.")
        default: throw HubError("There is no such tool.")
        }
    }
    /// A message for a bot: no path on this Mac is in it.
    static func text(_ m: Message) -> String {
        var t = "[\(m.id)] \(m.thread) · \(m.name) · \(ShellCommands.stamp(m.sent)) · \(m.delivery.rawValue)\(m.decision ? " · decision" : "")"; if let q = m.quote { t += "\nreplying to [\(q.id)] \(q.name): \(q.text)" }; t += "\n\(m.body)"
        for q in m.questions ?? [] { t += "\nasks: \(q.text) \(q.options.map(\.label).joined(separator: " | "))" }; for f in m.files { t += "\nattachment \(f.id)  \(f.name)  \(f.size) bytes  sha256 \(f.sha256)" }; return t
    }
}
