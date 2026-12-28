// hubvessactl: how the Coordinator reads and answers from a shell on HubMachine.
import Foundation

public enum ShellCommands {
    public static let help = """
        hubvessactl keeps Hubvessa's messages on this Mac. It speaks as \(HubNames.bot) unless --as owner is given.

          init                              prepare the store and say where it is
          status                            counts, unread, store location, helper version, wake and notices
          inbox [--json]                    messages not read yet; looking does not mark them
          show [THREAD] [--limit N] [--json] a conversation, oldest first (THREAD: \(HubNames.key), decisions, daily-plan)
          read ID... | read --all           mark messages as read
          mark-read THREAD|ID... [--json]   mark a whole conversation, or single messages, as read right away
          reply ID TEXT                     answer a message; also marks it read and replied
          send THREAD TEXT                  start a message without answering one
               --reply-to ID                quote a message of that conversation, also one of your own
               --attach FILE  --cite LABEL  --decision   (for reply and send; --attach and --cite may repeat)
          react ID 👍|👎|❤️ [--json]          add a reaction, or take it back when it is there
          activity set THREAD "TEXT" [--ttl SECONDS] [--json]
                                            show "\(HubNames.bot) is working…" in the app, for 600 seconds unless --ttl says otherwise
          activity clear THREAD [--json]    stop showing it; storing a message there as \(HubNames.bot) does that too
          get ATTACHMENT-ID --to FOLDER     copy an attachment out and check its SHA-256
          search [WORDS] [--type KIND]      plain full-text search; KIND is code, images, decisions, questions or pinned, and may repeat
          export --out FOLDER [--include PARTS] [--zip] [--json]
                                            copy the library into FOLDER and check every file's SHA-256; it only reads the store and the hub
                                            PARTS: messages,attachments,plans,roadmap,skills,metadata (all unless given)
          export --verify FOLDER [--json]   check an earlier export against its SHA256SUMS.txt; nothing is written
          serve                             answer the Hubvessa app over standard input and output

        \(HubCommands.help.trimmingCharacters(in: .newlines))

        TEXT may be - to read it from standard input. Short ids (the first 8 characters) are fine.
        The store is ~/Hubvessa/store, or HUBVESSA_STORE when that is set.
        """
    /// Returns what to print. Throws a readable error.
    public static func run(_ args: [String], store open: () throws -> MessageStore, input: () -> Data = { FileHandle.standardInput.readDataToEndOfFile() }) throws -> String {
        // The hub's own commands have options of their own, so they are looked at first.
        if let v = args.first, HubCommands.verbs.contains(v) { return args.contains("--help") ? help : try HubCommands.run(args, base: MessageStore.home().deletingLastPathComponent(), input: input) }
        var words: [String] = [], attach: [String] = [], cites: [String] = [], side = Side.bot, json = false, all = false, decision = false, limit = 40, to: String?, quoting: String?, ttl = Activity.usual, kinds: [SearchKind] = [], out: String?, include: String?, zip = false, verify = false
        var i = 1, plain = false
        func value(_ o: String) throws -> String { i += 1; guard i < args.count else { throw HubError("\(o) needs a value.") }; return args[i] }
        while i < args.count {
            let a = args[i]
            if plain { words.append(a) } else {
                switch a {
                case "--": plain = true
                case "--json": json = true
                case "--all": all = true
                case "--decision": decision = true
                case "--attach": attach.append(try value(a))
                case "--cite": cites.append(try value(a))
                case "--to": to = try value(a)
                case "--type": let v = try value(a); guard let k = SearchKind(rawValue: v.lowercased()) else { throw HubError("--type takes \(SearchKind.allCases.map(\.rawValue).joined(separator: ", ")), not \(v).") }; kinds.append(k)
                case "--out": out = try value(a)
                case "--include": include = try value(a)
                case "--zip": zip = true
                case "--verify": verify = true
                case "--reply-to": quoting = try value(a)
                case "--ttl": guard let n = Double(try value(a)) else { throw HubError("--ttl needs a number of seconds.") }; ttl = n
                case "--limit": guard let n = Int(try value(a)), n > 0 else { throw HubError("--limit needs a number.") }; limit = n
                case "--as": guard let s = Side(rawValue: try value(a)) else { throw HubError("--as takes owner or \(HubNames.key).") }; side = s
                default: if a.hasPrefix("--") { throw HubError("Unknown option \(a). Run hubvessactl help.") }; words.append(a)
                }
            }
            i += 1
        }
        guard let verb = args.first, !["help", "--help", "-h"].contains(verb) else { return help }
        if ["version", "--version"].contains(verb) { return HelperVersion.current }
        func place(_ p: String) -> URL { URL(fileURLWithPath: (p as NSString).expandingTildeInPath) }
        if verb == "export", verify, out == nil {
            guard words.count == 1 else { throw HubError("Use: hubvessactl export --verify FOLDER") }
            return try checked(LibrarySums.check(place(words[0])), json)
        }
        let s = try open()
        let proposals = ProposalStore(s.folder.deletingLastPathComponent()); proposals.recover()
        func body(_ w: ArraySlice<String>) -> String { w.first == "-" ? String(decoding: input(), as: UTF8.self).trimmingCharacters(in: .newlines) : w.joined(separator: " ") }
        func full(_ short: String) throws -> Message {
            // What inbox and show print may be pasted with its brackets. Anything else that is not an id matches nothing.
            let id = short.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
            guard id.count >= 4, id.allSatisfy({ $0.isASCII && $0.isHexDigit || $0 == "-" }) else { throw HubError("No message has the id \(short).") }
            let m = try s.locked { try s.messages("WHERE m.id LIKE ? LIMIT 2", [.text(id + "%")]) }
            guard let f = m.first else { throw HubError("No message has the id \(short).") }
            guard m.count == 1 else { throw HubError("More than one message starts with \(short). Use more of the id.") }
            return f
        }
        func store(_ thread: String, _ text: String, answering: String?) throws -> String {
            guard !text.isEmpty || !attach.isEmpty else { throw HubError("There is no text to store. Give TEXT, or - to read it from standard input.") }
            let files = try attach.map { try s.receive(file: URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)) }
            let m = try s.add(Message(thread: thread, from: side, name: side == .bot ? HubNames.bot : NSFullUserName(), body: text, replyTo: answering, decision: decision, cites: cites, files: files))
            return json ? try encoded(m) : "stored \(m.id.prefix(8)) in \(m.thread)"
        }
        guard quoting == nil || verb == "send" else { throw HubError("--reply-to goes with send. Reply already names the message it answers.") }
        switch verb {
        case "init": return "The message store is ready at \(s.folder.path)"
        case "status":
            let t = try s.snapshot(for: side, thread: nil), now = try s.activity().values.sorted { $0.thread < $1.thread }
            return (["store   \(s.folder.path)", "models  none", "helper  \(HelperVersion.current), proposals format \(HelperVersion.format)", "schema  \(try s.schema)", "wake    \(Wake.read(s.folder.deletingLastPathComponent()).line)"] + proposals.notices().map { "notice  \($0)" } + t.threads.map { "\($0.id.padding(toLength: 12, withPad: " ", startingAt: 0)) \($0.total) messages, \($0.unread) unread by \(side.rawValue)" } + now.map { "working \($0.thread)\($0.text.isEmpty ? "" : ", \($0.text)"), until \(stamp($0.expires))" }).joined(separator: "\n")
        case "inbox": let m = try s.unread(for: side); return json ? try encoded(m) : m.isEmpty ? "Nothing new." : m.map { text($0, s) }.joined(separator: "\n\n")
        case "show": let m = try s.snapshot(for: side, thread: words.first ?? HubNames.key, limit: limit).messages; return json ? try encoded(m) : m.isEmpty ? "No messages." : m.map { text($0, s) }.joined(separator: "\n\n")
        case "read":
            guard all != !words.isEmpty else { throw HubError("Give message ids, or --all.") }
            return "marked \(try s.markRead(by: side, ids: try words.map { try full($0).id })) as read"
        case "mark-read":
            guard !words.isEmpty else { throw HubError("Give a conversation (\(HubNames.key), decisions or daily-plan) or message ids.") }
            let known = Set(try s.snapshot(for: side, thread: nil).threads.map(\.id)), threads = words.filter(known.contains), ids = try words.filter { !known.contains($0) }.map { try full($0).id }
            var n = 0
            for t in threads { n += try s.markRead(by: side, thread: t) }
            if !ids.isEmpty { n += try s.markRead(by: side, ids: ids) }
            return json ? try encoded(Marked(marked: n, threads: threads, ids: ids)) : "marked \(n) as read"
        case "react":
            guard words.count == 2 else { throw HubError("Use: hubvessactl react ID \(Reaction.all.joined(separator: "|"))") }
            let m = try s.react(try full(words[0]).id, words[1], by: side, name: side == .bot ? HubNames.bot : NSFullUserName())
            guard !json, let e = Reaction.known(words[1]) else { return try encoded(m) }
            return m.reacted(side, e) ? "added \(e) to \(m.id.prefix(8))" : "removed \(e) from \(m.id.prefix(8))"
        case "activity":
            guard words.count >= 2 else { throw HubError("Use: hubvessactl activity set THREAD \"TEXT\", or hubvessactl activity clear THREAD") }
            switch words[0] {
            case "set": let a = try s.setActivity(words[1], body(words.dropFirst(2)), ttl: ttl); return json ? try encoded(a) : "activity set in \(a.thread) until \(stamp(a.expires))"
            case "clear":
                guard words.count == 2 else { throw HubError("Use: hubvessactl activity clear THREAD") }
                let had = try s.clearActivity(words[1]); return json ? try encoded(["cleared": had]) : had ? "activity cleared in \(words[1])" : "There was no activity in \(words[1])."
            default: throw HubError("activity takes set or clear, not \(words[0]).")
            }
        case "reply":
            guard let f = words.first else { throw HubError("Give the id of the message to answer.") }
            let m = try full(f); return try store(m.thread, body(words.dropFirst()), answering: m.id)
        case "send": guard let t = words.first else { throw HubError("Give a conversation: \(HubNames.key), decisions or daily-plan.") }; return try store(t, body(words.dropFirst()), answering: quoting.map { try full($0).id })
        case "get":
            guard let id = words.first, let to else { throw HubError("Use: hubvessactl get ATTACHMENT-ID --to FOLDER") }
            guard let a = try s.attachment(id) else { throw HubError("No attachment has the id \(id).") }
            let out = URL(fileURLWithPath: (to as NSString).expandingTildeInPath).appending(path: a.name)
            guard !FileManager.default.fileExists(atPath: out.path) else { throw HubError("\(out.path) already exists.") }
            try FileManager.default.copyItem(at: s.path(a), to: out)
            guard try Checksum.of(file: out) == a.sha256 else { try? FileManager.default.removeItem(at: out); throw HubError("\(a.name) does not match its SHA-256, so it was not kept.") }
            return "\(out.path)\nsha256 \(a.sha256) checked"
        case "export":
            guard let out, words.isEmpty else { throw HubError("Use: hubvessactl export --out FOLDER [--include PARTS] [--zip], or hubvessactl export --verify FOLDER") }
            let order = LibraryOrder(to: place(out), parts: try include.map(LibraryPart.list) ?? Set(LibraryPart.allCases), zip: zip), link = LocalHub(Service(s, as: .owner, wake: { .unknown }))
            let r = try waiting { try await Library.export(order, over: link) }
            if verify { _ = try checked(LibrarySums.check(URL(fileURLWithPath: r.folder)), false) }
            if json { return try encoded(r) }
            return (["exported \(r.check.files) files, \(r.check.bytes) bytes, to \(r.folder)", r.check.line] + (r.zip.map { ["zip \($0)", "sha256 \(r.zipSHA256 ?? "")"] } ?? []) + (r.kept.map { ["an earlier export had changes and was kept at \($0)"] } ?? []) + r.leftOut.map { "left out \($0)" }).joined(separator: "\n")
        case "search": let m = try s.search(words.joined(separator: " "), kinds: kinds); return json ? try encoded(m) : m.isEmpty ? "No matches." : m.map { text($0, s) }.joined(separator: "\n\n")
        default: throw HubError("Unknown command \(verb). Run hubvessactl help.")
        }
    }
    /// Says how a check went. One that failed is an error, so a script notices.
    private static func checked(_ c: LibraryCheck, _ json: Bool) throws -> String {
        guard c.ok else { throw HubError(([c.line + "."] + c.details).joined(separator: "\n")) }
        return json ? try encoded(c) : c.line
    }
    /// Lets this one-command process wait for the export, which is written for the app's connection.
    private static func waiting<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) throws -> T {
        let done = DispatchSemaphore(value: 0), box = Box<T>()
        Task.detached { do { box.value = .success(try await work()) } catch { box.value = .failure(error) }; done.signal() }
        done.wait(); return try box.value!.get()
    }
    private final class Box<T>: @unchecked Sendable { var value: Result<T, any Error>? }
    private struct Marked: Encodable { let marked: Int, threads: [String], ids: [String] }
    static func stamp(_ t: Double) -> String { let f = ISO8601DateFormatter(); f.timeZone = .current; return f.string(from: Date(timeIntervalSince1970: t)) }
    static func encoded<T: Encodable>(_ v: T) throws -> String { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; return String(decoding: try e.encode(v), as: UTF8.self) }
    static func text(_ m: Message, _ s: MessageStore) -> String {
        var t = "[\(m.id.prefix(8))] \(m.thread) · \(m.name) · \(stamp(m.sent)) · \(m.delivery.rawValue)\(m.decision ? " · decision" : "")"
        if let q = m.quote { t += "\nreplying to [\(q.id.prefix(8))] \(q.name): \(q.text)" }
        t += "\n\(m.body)"
        if let r = m.reactions { t += "\nreactions " + r.map { "\($0.emoji) \($0.name)" }.joined(separator: ", ") }
        for f in m.files { t += "\nattachment \(f.id)  \(f.name)  \(f.size) bytes  sha256 \(f.sha256)\n  \(s.path(f).path)" }
        return t
    }
}
