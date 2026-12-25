// 0.7.0 in the store, over the wire and from the shell: reactions, quoted replies, mark-read, activity, and stores made by 0.6.0.
import XCTest
@testable import HubvessaCore

final class InteractTests: Scratch {
    func ctl(_ s: MessageStore, _ a: String..., input: String = "") throws -> String { try ShellCommands.run(a, store: { s }, input: { Data(input.utf8) }) }
    func sync(_ s: MessageStore, _ side: Side = .owner, rev: Int? = nil) -> Reply { var q = Request(.sync); q.thread = "strategist"; q.rev = rev; return Service(s, as: side, wake: { .off }).answer(q) }

    // MARK: Reactions

    func testReactionsAreToggledCountedAndKept() throws {
        let s = try store(), m = try s.add(message("Cedar?")), was = try s.rev; XCTAssertNil(m.reactions)
        for e in Reaction.all { XCTAssertTrue(try s.react(m.id, e, by: .owner, name: "Sam").reacted(.owner, e)) }
        XCTAssertEqual(try s.rev, was + 3, "each change reaches the app's next look")
        try s.react(m.id, "❤", by: .strategist, name: "Strategist") // a heart without its colour mark is the same heart
        XCTAssertEqual(try s.find(m.id)?.reactions?.filter { $0.emoji == "❤️" }.map(\.side), [.owner, .strategist])
        XCTAssertEqual(try s.react(m.id, "❤️", by: .owner, name: "Sam").reactions?.filter { $0.emoji == "❤️" }.map(\.name), ["Strategist"], "taking back one's own leaves the other's")
        let kept = try store().find(m.id); XCTAssertEqual(kept?.reactions?.map(\.emoji), ["👍", "👎", "❤️"]); XCTAssertEqual(kept?.delivery, .stored, "a reaction is not a read receipt")
        for bad in ["🎉", "", "👍👍", "x"] { fails("one of") { try s.react(m.id, bad, by: .owner, name: "Sam") } }
        fails("not in the store") { try s.react(UUID().uuidString, "👍", by: .owner, name: "Sam") }
    }
    func testAskingTwiceForTheSameReactionChangesNothing() throws {
        let s = try store(), m = try s.add(message("x")); try s.react(m.id, "👍", by: .owner, name: "Sam", on: true); let r = try s.rev
        try s.react(m.id, "👍", by: .owner, name: "Sam", on: true); XCTAssertEqual(try s.rev, r); XCTAssertEqual(try s.find(m.id)?.reactions?.count, 1)
        try s.react(m.id, "👍", by: .owner, name: "Sam", on: false); try s.react(m.id, "👍", by: .owner, name: "Sam", on: false); XCTAssertEqual(try s.rev, r + 1); XCTAssertNil(try s.find(m.id)?.reactions)
    }
    func testReactFromTheShell() throws {
        let s = try store(), m = try s.add(message("Which beds?")), short = String(m.id.prefix(8))
        XCTAssertEqual(try ctl(s, "react", short, "👍"), "added 👍 to \(short)"); XCTAssertTrue(try s.find(m.id)!.reacted(.strategist, "👍"))
        XCTAssertTrue(try ctl(s, "show").contains("reactions 👍 Strategist"))
        XCTAssertEqual(try ctl(s, "react", short.lowercased(), "👍"), "removed 👍 from \(short)"); XCTAssertNil(try s.find(m.id)?.reactions)
        let j = try JSONDecoder().decode(Message.self, from: Data(ctl(s, "react", m.id, "❤️", "--as", "owner", "--json").utf8)); XCTAssertTrue(j.reacted(.owner, "❤️")); XCTAssertFalse(j.reacted(.strategist, "❤️"))
        fails("one of") { _ = try ctl(s, "react", short, "ok") }; fails("Use: hubvessactl react") { _ = try ctl(s, "react", short) }; fails("No message") { _ = try ctl(s, "react", "zzzz", "👍") }
    }
    func testReactionsTravelWithSync() throws {
        let s = try store(), m = try s.add(message("x")), v = Service(s, wake: { .off }), first = sync(s)
        XCTAssertNil(sync(s, rev: first.rev).snapshot, "nothing new, nothing sent")
        var q = Request(.react); q.id = m.id; q.emoji = "👎"; q.name = "Sam"; q.on = true
        let line = try Wire.line(q), a = v.answer(try JSONDecoder().decode(Request.self, from: line)); XCTAssertNil(a.error); XCTAssertEqual(a.message?.reactions?.map(\.name), ["Sam"])
        let next = try JSONDecoder().decode(Reply.self, from: Wire.line(sync(s, rev: first.rev))); XCTAssertEqual(next.snapshot?.messages.first?.reactions?.map(\.emoji), ["👎"])
        q.emoji = "🎉"; XCTAssertTrue(v.answer(q).error!.contains("one of"))
        q = Request(.react); q.id = m.id; q.emoji = "👎"; XCTAssertNil(v.answer(q).message?.reactions, "without a wanted state it is a toggle")
    }
    func testReactingNeverTouchesTheHub() throws {
        let s = try store(), m = try s.add(message("x")), root = folder.appending(path: "hub"), fm = FileManager.default; try Demo.fillHub(folder)
        func all() throws -> [String: Data] { var d: [String: Data] = [:]; for p in try fm.subpathsOfDirectory(atPath: root.path) { d[p] = fm.contents(atPath: root.appending(path: p).path) ?? Data() }; return d }
        let before = try all(), v = Service(s, wake: { .off }); XCTAssertFalse(before.isEmpty)
        for i in [m.id, "../hub", "roadmap/Garden-Roadmap-2.1.0.md", ""] { for e in Reaction.all + ["x"] { var q = Request(.react); q.id = i; q.emoji = e; q.path = "roadmap/Garden-Roadmap-2.1.0.md"; q.name = "../hub/x"; q.data = Data("changed".utf8); q.on = true; let r = v.answer(q); XCTAssertEqual(r.error == nil, i == m.id && e != "x") } }
        XCTAssertEqual(try all(), before)
    }
    /// What a 0.6.0 helper sends still reads, and what 0.7.0 sends only adds names a 0.6.0 app does not look for.
    func testOlderAnswersStillRead() throws {
        let old = #"{"rev":4,"wake":"on","snapshot":{"rev":4,"threads":[],"pinned":[],"messages":[{"id":"A","seq":1,"thread":"strategist","from":"owner","name":"Sam","body":"x","sent":1,"stored":1,"decision":false,"pinned":false,"cites":[],"files":[]}]}}"#
        let r = try JSONDecoder().decode(Reply.self, from: Data(old.utf8)); XCTAssertNil(r.activity); XCTAssertNil(r.snapshot?.messages[0].reactions); XCTAssertNil(r.snapshot?.messages[0].quote)
        let s = try store(); try s.add(message("plain")); let sent = String(decoding: try Wire.line(sync(s)), as: UTF8.self); XCTAssertFalse(sent.contains("reactions")); XCTAssertFalse(sent.contains("quote")); XCTAssertTrue(sent.contains("\"activity\":{}"))
    }

    // MARK: Quoted replies

    func testAReplyToOnesOwnMessageLeavesTheReceiptsAlone() throws {
        let s = try store(), a = try s.add(message("## First\n\nmore")), b = try s.add(message("I meant the big one", to: a.id))
        XCTAssertEqual(b.replyTo, a.id); XCTAssertEqual(b.quote, Quote(id: a.id, from: .owner, name: "Sam", text: "First")); XCTAssertEqual(try s.find(a.id)?.delivery, .stored); XCTAssertNil(try s.find(a.id)?.read)
        let c = try s.add(message("Got it", .strategist, to: b.id)); XCTAssertEqual(try s.find(b.id)?.delivery, .replied); XCTAssertEqual(try s.find(a.id)?.delivery, .stored, "never read, so not claimed")
        let d = try s.add(message("Thanks", .owner, to: c.id)); XCTAssertEqual(try s.find(c.id)?.delivery, .replied); XCTAssertNotNil(try s.find(c.id)?.read); XCTAssertEqual(d.quote?.from, .strategist)
        try s.add(message("And one more thing", .strategist, to: c.id)); XCTAssertEqual(try s.find(d.id)?.delivery, .stored, "quoting oneself says nothing about the other's messages")
        var far = message("x", to: a.id); far.thread = "decisions"; fails("being answered") { try s.add(far) }; fails("being answered") { try s.add(self.message("x", to: UUID().uuidString)) }
    }
    func testTheQuotedLine() {
        for (body, line) in [("# Title\n\ntext", "Title"), ("**bold** and `code`\nsecond", "bold and code second"), ("```zsh\n\nls -la\npwd\n```", "ls -la"), ("- one\n- two", "one"), ("> said\n\nx", "said"), ("---\n\nafter", "after"), ("| a | b |\n|---|---|\n| 1 | 2 |", "a b"), ("  \n", "")] { XCTAssertEqual(Quote.line(body), line, body) }
        XCTAssertEqual(Quote.line("", file: "beds.md"), "beds.md"); let long = Quote.line(String(repeating: "word ", count: 400)); XCTAssertEqual(long.count, 160); XCTAssertTrue(long.hasSuffix("…"))
    }
    func testTheOriginalNeedNotBeLoaded() throws {
        let s = try store(), a = try s.add(message("the very first")); for i in 0..<5 { try s.add(message("m\(i)")) }; try s.add(message("late", to: a.id))
        let n = try s.snapshot(for: .owner, thread: "strategist", limit: 2).messages; XCTAssertEqual(n.count, 2); XCTAssertEqual(n.last?.quote?.text, "the very first")
    }
    func testSendReplyToFromTheShellAndOverTheWire() throws {
        let s = try store(), a = try s.add(message("Which beds?")), short = String(a.id.prefix(8))
        XCTAssertTrue(try ctl(s, "send", "strategist", "The cedar ones", "--reply-to", short).hasPrefix("stored")); XCTAssertEqual(try s.find(a.id)?.delivery, .replied)
        let r = try XCTUnwrap(try s.snapshot(for: .owner, thread: "strategist").messages.last); XCTAssertEqual(r.replyTo, a.id); XCTAssertTrue(try ctl(s, "show").contains("replying to [\(short)] Sam: Which beds?"))
        let own = try JSONDecoder().decode(Message.self, from: Data(ctl(s, "send", "strategist", "Both of them", "--reply-to", String(r.id.prefix(8)), "--json").utf8)); XCTAssertEqual(own.replyTo, r.id); XCTAssertEqual(try s.find(r.id)?.delivery, .stored)
        fails("not in this conversation") { _ = try ctl(s, "send", "decisions", "x", "--reply-to", short) }; fails("No message") { _ = try ctl(s, "send", "strategist", "x", "--reply-to", "ffffffff") }; fails("goes with send") { _ = try ctl(s, "reply", short, "x", "--reply-to", short) }
        var q = Request(.send); q.message = message("Over the wire", .strategist, to: a.id) // the app can only speak for its own side
        let k = Service(s, wake: { .off }).answer(q); XCTAssertNil(k.error); XCTAssertEqual(k.message?.from, .owner); XCTAssertEqual(k.message?.quote?.text, "Which beds?")
    }
    func testADraftKeepsItsReply() throws {
        var d = Draft(text: "x"); let plain = d.mark; XCTAssertEqual(plain, "false||x", "drafts tried by 0.6.0 keep their id"); d.replyTo = "A"; d.quote = Quote(id: "A", from: .strategist, name: "Strategist", text: "line"); XCTAssertNotEqual(d.mark, plain)
        XCTAssertEqual(try JSONDecoder().decode(Draft.self, from: JSONEncoder().encode(d)), d)
        let old = try JSONDecoder().decode(Draft.self, from: Data(#"{"id":"1","text":"kept","files":[],"decision":false}"#.utf8)); XCTAssertEqual(old.text, "kept"); XCTAssertNil(old.replyTo)
        d.willTry(); let id = d.id; d.willTry(); XCTAssertEqual(d.id, id); d.replyTo = nil; d.willTry(); XCTAssertNotEqual(d.id, id, "a changed retry is a new message")
    }

    // MARK: Mark read

    func testMarkReadByConversationAndById() throws {
        let s = try store(), a = try s.add(message("one")), b = try s.add(message("two")), theirs = try s.add(message("mine", .strategist)); var other = message("plan"); other.thread = "daily-plan"; let c = try s.add(other), rev = try s.rev
        XCTAssertEqual(try ctl(s, "mark-read", String(a.id.prefix(8))), "marked 1 as read"); XCTAssertEqual(try s.find(a.id)?.delivery, .read); XCTAssertEqual(try s.find(b.id)?.delivery, .stored); XCTAssertEqual(try s.rev, rev + 1)
        XCTAssertEqual(sync(s, rev: rev).snapshot?.messages.first?.delivery, .read, "the app's next look shows it")
        XCTAssertEqual(try ctl(s, "mark-read", "strategist"), "marked 1 as read"); XCTAssertEqual(try s.find(b.id)?.delivery, .read); XCTAssertEqual(try s.find(c.id)?.delivery, .stored); XCTAssertNil(try s.find(theirs.id)?.read)
        XCTAssertEqual(try ctl(s, "mark-read", "strategist"), "marked 0 as read"); XCTAssertEqual(try s.rev, rev + 2, "nothing changed, nothing to send")
        XCTAssertEqual(try ctl(s, "mark-read", "strategist", "--as", "owner"), "marked 1 as read"); XCTAssertNotNil(try s.find(theirs.id)?.read)
        let j = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(ctl(s, "mark-read", c.id, "--json").utf8)) as? [String: Any]); XCTAssertEqual(j["marked"] as? Int, 1); XCTAssertEqual(j["ids"] as? [String], [c.id])
        try s.add(message("new")); for typo in ["decisionz", "daily-pln", "facade!", "abc"] { fails("No message") { _ = try ctl(s, "mark-read", typo) } }; XCTAssertEqual(try s.unread(for: .strategist).count, 1); fails("Give a conversation") { _ = try ctl(s, "mark-read") }
    }

    // MARK: Activity

    func testActivityRunsOut() throws {
        let s = try store(); var t = 1_000.0; s.now = { t }
        let a = try s.setActivity("strategist", "  reading\nthe  notes "); XCTAssertEqual(a.text, "reading the notes"); XCTAssertEqual(a.expires - a.updated, 600); let rev = sync(s).rev
        XCTAssertEqual(sync(s, rev: rev).activity?["strategist"]?.text, "reading the notes"); XCTAssertNil(sync(s, rev: rev).snapshot, "an activity never sends the messages again")
        t = 1_599; XCTAssertEqual(try s.activity().count, 1); t = 1_600; XCTAssertEqual(try s.activity(), [:]); XCTAssertEqual(sync(s, rev: rev).activity, [:])
        try s.setActivity("daily-plan", "", ttl: 5); XCTAssertEqual(try s.sql.query("SELECT thread FROM activity") { $0.text(0) }, ["daily-plan"], "what ran out is removed"); try s.setActivity("daily-plan", "again", ttl: 50); t = 1_620; XCTAssertEqual(try s.activity()["daily-plan"]?.text, "again")
        fails("no conversation") { try s.setActivity("nowhere", "x") }; for bad in [0, -1, .infinity, .nan, 90_000] { fails("from 1 second") { try s.setActivity("strategist", "x", ttl: bad) } }
        XCTAssertEqual(try s.setActivity("strategist", String(repeating: "x", count: 900)).text.count, 200)
    }
    func testStrategistsMessageEndsTheActivityThere() throws {
        let s = try store(), a = try s.add(message("Look?")); try s.setActivity("strategist", "looking"); try s.setActivity("decisions", "elsewhere")
        try s.add(message("And this?")); XCTAssertEqual(try s.activity().count, 2, "the owner's own message does not end it")
        fails("being answered") { try s.add(self.message("x", .strategist, to: UUID().uuidString)) }; XCTAssertEqual(try s.activity().count, 2, "a refused message ends nothing")
        try s.add(message("Done", .strategist, to: a.id)); XCTAssertEqual(try s.activity().keys.sorted(), ["decisions"]); try s.setActivity("strategist", "more"); _ = try ctl(s, "send", "strategist", "Finished"); XCTAssertNil(try s.activity()["strategist"])
    }
    func testActivityFromTheShell() throws {
        let s = try store(); XCTAssertTrue(try ctl(s, "activity", "set", "strategist", "building", "the", "sheet").hasPrefix("activity set in strategist until ")); XCTAssertEqual(try s.activity()["strategist"]?.text, "building the sheet"); XCTAssertTrue(try ctl(s, "status").contains("working strategist, building the sheet"))
        let j = try JSONDecoder().decode(Activity.self, from: Data(ctl(s, "activity", "set", "strategist", "--ttl", "30", "--json").utf8)); XCTAssertEqual(j.text, ""); XCTAssertEqual(j.expires - j.updated, 30, accuracy: 0.001)
        XCTAssertEqual(try ctl(s, "activity", "clear", "strategist"), "activity cleared in strategist"); XCTAssertEqual(try ctl(s, "activity", "clear", "strategist"), "There was no activity in strategist."); XCTAssertTrue(try ctl(s, "activity", "clear", "strategist", "--json").contains("\"cleared\" : false"))
        for (a, why) in [(["activity"], "Use:"), (["activity", "start", "strategist"], "set or clear"), (["activity", "set", "nowhere", "x"], "no conversation"), (["activity", "clear", "nowhere"], "no conversation"), (["activity", "set", "strategist", "x", "--ttl", "soon"], "number of seconds"), (["activity", "set", "strategist", "x", "--ttl", "0"], "from 1 second")] { fails(why) { _ = try ShellCommands.run(a, store: { s }) } }
        for w in ["react ID", "mark-read", "activity set", "--reply-to"] { XCTAssertTrue(try ctl(s, "help").contains(w), w) }
    }

    // MARK: A store made by 0.6.0

    /// Exactly the tables 0.6.0 makes, with a small conversation in them.
    func old() throws -> [Message] {
        let f = folder.appending(path: "store"); try FileManager.default.createDirectory(at: f.appending(path: "attachments/F1"), withIntermediateDirectories: true); try Data("cedar".utf8).write(to: f.appending(path: "attachments/F1/beds.md"))
        let q = try SQL(f.appending(path: "messages.sqlite").path), sum = Checksum.of(Data("cedar".utf8))
        for t in ["CREATE TABLE meta(key TEXT PRIMARY KEY, value INTEGER NOT NULL)", "CREATE TABLE threads(id TEXT PRIMARY KEY, title TEXT NOT NULL, place INTEGER NOT NULL)", """
            CREATE TABLE messages(seq INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT NOT NULL UNIQUE, thread TEXT NOT NULL REFERENCES threads(id), side TEXT NOT NULL, name TEXT NOT NULL, body TEXT NOT NULL,
            sent REAL NOT NULL, stored REAL NOT NULL, read REAL, replied REAL, reply_to TEXT, decision INTEGER NOT NULL DEFAULT 0, pinned INTEGER NOT NULL DEFAULT 0, cites TEXT NOT NULL DEFAULT '[]')
            """, "CREATE INDEX by_thread ON messages(thread, seq)", "CREATE TABLE attachments(id TEXT PRIMARY KEY, message TEXT, place INTEGER NOT NULL DEFAULT 0, name TEXT NOT NULL, size INTEGER NOT NULL, sha256 TEXT NOT NULL, added REAL NOT NULL)", "CREATE INDEX by_message ON attachments(message)", "CREATE VIRTUAL TABLE words USING fts5(id UNINDEXED, body)",
            "INSERT INTO threads VALUES('strategist','Strategist',0),('decisions','Decisions',1),('daily-plan','Daily plan',2)", "INSERT INTO meta VALUES('version',1),('rev',9)",
            "INSERT INTO messages(id,thread,side,name,body,sent,stored,read,replied,reply_to,decision,pinned,cites) VALUES('A1A1A1A1','strategist','owner','Sam','Which beds?',1,2,3,4,NULL,0,1,'[]'),('B2B2B2B2','strategist','strategist','Strategist','Cedar beds',5,6,NULL,NULL,'A1A1A1A1',0,0,'[\"Plan\"]'),('C3C3C3C3','decisions','owner','Sam','Keep cedar',7,8,NULL,NULL,NULL,1,0,'[]')",
            "INSERT INTO attachments VALUES('F1','B2B2B2B2',0,'beds.md',5,'\(sum)',6)", "INSERT INTO words VALUES('A1A1A1A1','Which beds?'),('B2B2B2B2','Cedar beds\nbeds.md'),('C3C3C3C3','Keep cedar')"] { try q.run(t) }
        return try ["A1A1A1A1", "B2B2B2B2", "C3C3C3C3"].map { id in try q.query("SELECT id,thread,side,name,body,sent,stored,read,replied,reply_to,decision,pinned FROM messages WHERE id=?", [.text(id)]) { r in
            var m = Message(id: r.text(0), thread: r.text(1), from: Side(rawValue: r.text(2))!, name: r.text(3), body: r.text(4), sent: r.real(5), replyTo: r.textOrNil(9), decision: r.int(10) == 1); m.stored = r.realOrNil(6); m.read = r.realOrNil(7); m.replied = r.realOrNil(8); m.pinned = r.int(11) == 1; return m }[0] }
    }
    func testAStoreFrom060KeepsEverythingAndGainsTheNewTables() throws {
        let was = try old(), s = try store(); XCTAssertEqual(try s.schema, 2); XCTAssertEqual(try s.rev, 9)
        for (i, o) in was.enumerated() {
            var m = try XCTUnwrap(try s.find(o.id)); XCTAssertEqual(m.seq, i + 1); XCTAssertNil(m.reactions); XCTAssertEqual(m.files.map(\.name), i == 1 ? ["beds.md"] : []); XCTAssertEqual(m.cites, i == 1 ? ["Plan"] : []); XCTAssertEqual(m.quote?.text, i == 1 ? "Which beds?" : nil)
            m.seq = 0; m.files = []; m.cites = []; m.quote = nil; XCTAssertEqual(m, o)
        }
        XCTAssertEqual(try s.search("cedar").map(\.id), ["C3C3C3C3", "B2B2B2B2"]); XCTAssertEqual(try s.snapshot(for: .owner, thread: "strategist").pinned.map(\.id), ["A1A1A1A1"]); let a = try XCTUnwrap(try s.attachment("F1")); XCTAssertEqual(try Checksum.of(file: s.path(a)), a.sha256)
        try s.react("B2B2B2B2", "👍", by: .owner, name: "Sam"); try s.setActivity("strategist", "x"); XCTAssertEqual(try store().find("B2B2B2B2")?.reactions?.count, 1, "opening it again changes nothing"); XCTAssertEqual(try store().activity().count, 1)
        // 0.6.0 refuses a store whose version is above 1, so that stays; the new form has its own line.
        XCTAssertEqual(try s.sql.query("SELECT value FROM meta WHERE key='version'") { $0.int(0) }, [1]); XCTAssertEqual(MessageStore.version, 2)
    }
    func testManyHelpersMayOpenAnOldStoreAtOnce() throws {
        _ = try old(); let f = folder.appending(path: "store"); DispatchQueue.concurrentPerform(iterations: 12) { _ in _ = try! MessageStore(f) }
        XCTAssertEqual(try store().snapshot(for: .owner, thread: "strategist").messages.count, 2); XCTAssertEqual(try store().schema, 2)
    }
    func testAStoreFromAnIncompatibleFutureIsRefused() throws { let s = try store(); try s.sql.run("UPDATE meta SET value=3 WHERE key='version'"); fails("newer Hubvessa") { _ = try self.store() } }
}
