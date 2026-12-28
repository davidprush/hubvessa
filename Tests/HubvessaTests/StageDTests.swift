// 2.0.0: projects with proof, the twelve habits, question cards, and @ and / in the composer.
import XCTest
@testable import HubvessaCore
@testable import HubvessaUI

final class BoardTests: NamedScratch {
    var f: BoardFile { BoardFile(base("a")) }
    @discardableResult func own(_ s: BoardAsk.Step, _ id: String = "", _ g: (inout BoardAsk) -> Void = { _ in }) throws -> Board { var q = BoardAsk(s, id); g(&q); return try f.answer(q, owner: true, by: "Sam") }
    @discardableResult func bot(_ s: BoardAsk.Step, _ id: String = "", _ g: (inout BoardAsk) -> Void = { _ in }) throws -> Board { var q = BoardAsk(s, id); g(&q); return try f.answer(q, owner: false, by: "Atlas") }
    func on(_ h: Habit) throws { try own(.habit) { $0.habit = h; $0.on = true } }
    func work(_ n: String = "Site", bot: String = "Forge") -> Work { var w = Work(name: n); w.goal = "A page"; w.problem = "None yet"; w.limits = "Not the shop"; w.done = "The page opens"; w.bot = bot; return w }
    func testTwelveHabitsAreOffAndEightAreInProjects() throws { try makeHub("a"); XCTAssertEqual(Habit.allCases.map(\.rawValue), Array(1...12)); XCTAssertEqual(try f.read().habits, []); XCTAssertEqual(Habit.allCases.filter { !$0.isAboutBots }.count, 8); XCTAssertEqual(Set(Habit.allCases.map(\.title)).count, 12) }
    func testAProjectFromGoalToProof() throws {
        try makeHub("a"); try on(.sayGoal); try on(.proof); fails("The limits is missing") { try self.bot(.propose) { $0.work = self.work(); $0.work?.limits = "" } }
        var b = try bot(.propose) { $0.work = self.work() }; XCTAssertEqual(b.works[0].stage, .proposed); fails("not agreed") { try self.bot(.check, "Site") { $0.name = "Tests"; $0.text = "12 passed"; $0.ok = true } }; fails("The owner agrees") { try self.bot(.agree, "Site") }
        try own(.agree, "Site"); fails("has no check yet") { try self.own(.finish, "Site") }; b = try bot(.check, "site") { $0.name = "Tests"; $0.text = "1 of 12 failed"; $0.ok = false }; XCTAssertEqual(b.works[0].stage, .checking); fails("did not pass") { try self.own(.finish, "Site") }
        b = try bot(.unchecked, "Site") { $0.name = "Dark mode"; $0.text = "no dark display here" }; XCTAssertEqual(b.works[0].unchecked[0].line, "Not checked: Dark mode because no dark display here"); fails("The reason") { try self.bot(.unchecked, "Site") { $0.name = "x" } }
        b = try bot(.check, "Site") { $0.name = "tests"; $0.text = "12 of 12 passed"; $0.ok = true }; XCTAssertEqual(b.works[0].checks.count, 1); XCTAssertEqual(b.works[0].stage, .ready); fails("owner finishes") { try self.bot(.finish, "Site") }; b = try own(.finish, "Site"); XCTAssertTrue(b.works[0].isProved); fails("is finished") { try self.bot(.check, "Site") { $0.name = "x"; $0.text = "y"; $0.ok = true } }
        XCTAssertEqual(try own(.reopen, "Site").works[0].stage, .ready)
    }
    func testWithoutHabitsNothingIsForced() throws { try makeHub("a"); var w = work(); w.problem = ""; w.limits = ""; let b = try bot(.propose) { $0.work = w }; XCTAssertEqual(b.works[0].stage, .agreed); XCTAssertFalse(try own(.finish, "Site").works[0].isProved) }
    func testNewWordsFromABotWaitForTheOwnerAgain() throws { try makeHub("a"); try on(.sayGoal); try own(.propose) { $0.work = self.work() }; XCTAssertNotNil(try f.read().works[0].agreed); var w = work(); w.bot = "Lens"; XCTAssertNotNil(try bot(.edit, "Site") { $0.work = w }.works[0].agreed); w.goal = "Another page"; XCTAssertNil(try bot(.edit, "Site") { $0.work = w }.works[0].agreed) }
    func testTheSecondMistakeNeedsItsSource() throws {
        try makeHub("a"); try on(.source); try bot(.correct) { $0.name = "Picture was overwritten."; $0.text = "restored" }; fails("happened before") { try self.bot(.correct) { $0.name = "picture was overwritten"; $0.text = "again" } }; let b = try bot(.correct) { $0.name = "Picture was overwritten"; $0.text = "new names only"; $0.kind = .impossible }; XCTAssertEqual(b.corrections.count, 1); XCTAssertEqual(b.corrections[0].times, 2)
    }
    func testRoutinesKeepToEventsHoursAndBotsOfTheirOwn() throws {
        try makeHub("a"); try bot(.routine) { $0.name = "Fast"; $0.minutes = 5; $0.bot = "Atlas" }; try on(.hourly); try on(.freshBot); fails("Hourly is the limit") { try self.bot(.routine) { $0.name = "Fast"; $0.minutes = 30; $0.bot = "Lens" } }; fails("bot of its own") { try self.bot(.routine) { $0.name = "Digest"; $0.minutes = 1440; $0.bot = "Atlas" } }
        XCTAssertEqual(try bot(.routine) { $0.name = "Digest"; $0.minutes = 1440; $0.bot = "Lens" }.routines.last?.when, "every 1 d"); XCTAssertEqual(try bot(.routine) { $0.name = "Wake"; $0.event = "a new message"; $0.bot = "Atlas" }.routines.last?.when, "on a new message"); fails("on an event, or on a timer") { try self.bot(.routine) { $0.name = "x" } }
    }
    func testTrustGoesUpOnlyWithProof() throws {
        try makeHub("a"); _ = try RosterFile(base("a")).add("Forge", .builder); try on(.trust); let d = BotDesk(base("a")); func to(_ t: BotTrust) throws { var q = BotAsk(.trust, "forge"); q.trust = t; _ = try d.answer(q) }; fails("one checked project first") { try to(.save) }
        for i in 1...3 { try own(.propose) { $0.work = self.work("P\(i)") }; try bot(.check, "P\(i)") { $0.name = "Opens"; $0.text = "yes"; $0.ok = true }; try own(.finish, "P\(i)"); if i == 1 { fails("One step at a time") { try to(.letGo) }; try to(.save); fails("1 of 3") { try to(.letGo) } } }; try to(.letGo); XCTAssertEqual(try RosterFile(base("a")).read().bots.last?.trust, .letGo)
        XCTAssertEqual(try f.read().byHand.map(\.name), ["opens"]); try bot(.script) { $0.name = "opens"; $0.text = "prints yes" }; XCTAssertTrue(try f.read().byHand.isEmpty)
    }
    func testOneReviewAWeek() throws {
        try makeHub("a"); let r = Review(at: 0, by: "", broke: ["a  b"], ask: ["yes?"]); fails("review is off") { try self.bot(.review) { $0.review = r } }; try on(.review); XCTAssertTrue(try f.read().reviewIsDue(at: Date().timeIntervalSince1970)); let b = try bot(.review) { $0.review = r }; XCTAssertEqual(b.reviews[0].broke, ["a b"]); XCTAssertFalse(b.reviewIsDue(at: Date().timeIntervalSince1970)); fails("six days") { try self.bot(.review) { $0.review = r } }
    }
    func testTheSkillLibraryKeepsACopyOnlyWhenItChanged() throws {
        try makeHub("a"); let s = base("a").appending(path: "hub/skills/pack/SKILL.md"); try FileManager.default.createDirectory(at: s.deletingLastPathComponent(), withIntermediateDirectories: true); try Data("one".utf8).write(to: s); XCTAssertEqual(try own(.list).skills.count, 0); try on(.keptSkills); XCTAssertEqual(try f.read().skills.count, 1); XCTAssertEqual(try own(.list).skills.count, 1)
        try Data("two".utf8).write(to: s); let b = try own(.list); XCTAssertEqual(b.skills.count, 2); XCTAssertEqual(b.skills[0].changed, ["pack/SKILL.md"]); XCTAssertEqual(try String(contentsOf: base("a").appending(path: "bots/skill-library/0001-\(b.skills[1].sum.prefix(8))/pack/SKILL.md"), encoding: .utf8), "one"); XCTAssertEqual(try String(contentsOf: s, encoding: .utf8), "two")
    }
    func testWhichPartsASkillMisses() { func s(_ b: String, _ a: String = "") -> Skill { Skill(path: "p", name: "n", about: a, library: "", changed: "", by: "", version: "", body: b) }; XCTAssertEqual(SkillParts.missing(s("# T\n## When to use\nx\n## Steps\nx\n## Never do\nx\n## Proof\nx")), []); XCTAssertEqual(SkillParts.missing(s("# T\n## Steps\nx", "Use it for y")), ["never", "proof"]) }
    func testTheShellHasTheSameRules() throws {
        try makeHub("a"); let b = base("a"); func ctl(_ a: String...) throws -> String { try HubCommands.run(a, base: b, input: { Data() }) }; XCTAssertEqual(try ctl("project", "propose", "Site", "--goal", "g", "--done", "d"), "written down"); XCTAssertEqual(try ctl("project", "check", "Site", "--name", "Tests", "--proof", "9 passed", "--passed"), "recorded"); XCTAssertTrue(try ctl("project").contains("passed Tests: 9 passed")); fails("Say --passed") { _ = try ctl("project", "check", "Site", "--name", "x", "--proof", "y") }
        XCTAssertTrue(try ctl("ask", "atlas", "Which?", "--option", "A", "--option", "B").hasPrefix("asked")); XCTAssertEqual(try MessageStore(b.appending(path: "store")).snapshot(for: .owner, thread: "atlas").messages.last?.questions?.first?.options.count, 2); fails("not a role") { _ = try HubCommands.run(["bots", "report", "-"], base: b, input: { Data(#"[{"name":"x","role":"king"}]"#.utf8) }) }
        XCTAssertEqual(HubCommands.key("Chief of Staff"), "chief-of-staff"); XCTAssertEqual(HubCommands.key("Ünï"), "n"); XCTAssertEqual(HubCommands.key("Owner"), "coordinator"); XCTAssertTrue(ShellCommands.help.contains("remove-retired"))
    }
}
final class QuestionTests: NamedScratch {
    func testQuestionsAreKeptAndOldMessagesStayAsTheyWere() throws {
        let s = try makeHub("a"); var m = Message(thread: "atlas", from: .bot, name: "Atlas", body: "Which?"); m.questions = [Question("Which?", [.init("A"), .init("B", "more")])]; try s.add(m); let k = try MessageStore(base("a").appending(path: "store")).find(m.id); XCTAssertEqual(k?.questions, m.questions); XCTAssertEqual(try s.search("Which", kinds: []).count, 1); XCTAssertNil(try s.add(Message(thread: "atlas", from: .bot, name: "Atlas", body: "plain")).questions)
        for bad in [[], [Question("", [])], [Question("x", [.init("A")])], [Question("x", [.init("A"), .init("A")])], [Question("x", [], other: false)]] { var n = Message(thread: "atlas", from: .bot, name: "Atlas", body: "b"); n.questions = bad; XCTAssertThrowsError(try s.add(n)); XCTAssertNil(try s.find(n.id)) }
        XCTAssertEqual(Question.answer([Question("One?", []), Question("Two?", [])], [["a"], ["b", "c"]]), "**One?** a\n**Two?** b, c")
    }
}
@MainActor final class ComposerTests: ModelCase {
    override func setUpWithError() throws { try super.setUpWithError(); names = HubNames.current }; override func tearDownWithError() throws { HubNames.current = names; try super.tearDownWithError() }
    nonisolated(unsafe) private var names = HubNames.current
    func testAnAnswerIsAReplyAndIsSentOnce() async throws {
        let m = try model(); var x = Message(thread: HubNames.key, from: .bot, name: HubNames.bot, body: "Two things"); x.questions = [Question("Which?", [.init("A"), .init("B")]), Question("Where?", [.init("Here"), .init("There")], many: true)]; try hub.add(x); await m.refresh(); let k = try XCTUnwrap(m.snap.messages.first)
        m.pick(k, 0, "A"); XCTAssertFalse(m.isAnswered(k)); m.pick(k, 0, "B"); m.pick(k, 1, "Here"); m.write(k, 1, "and there"); XCTAssertTrue(m.isAnswered(k)); link.loseAnswer = true; m.sendAnswer(k); for _ in 0..<100 where m.problem == nil { try await Task.sleep(for: .milliseconds(20)) }; XCTAssertNotNil(m.problem); link.loseAnswer = false; await m.refresh()
        let a = try XCTUnwrap(m.answer(to: k)); XCTAssertEqual(a.body, "**Which?** B\n**Where?** Here, and there"); XCTAssertEqual(a.replyTo, k.id); m.sendAnswer(k); try await Task.sleep(for: .milliseconds(200)); XCTAssertEqual(try hub.snapshot(for: .bot, thread: HubNames.key).messages.count, 2)
    }
    func testAtAndSlashOfferWhatIsThere() async throws {
        let m = try model(); let base = folder!; _ = try RosterFile(base).report([Bot(HubNames.bot, suggested: .coordinator), Bot("Forge", suggested: .builder, about: "Builds"), Bot("Field Notes", suggested: .researcher)], by: "x"); let s = base.appending(path: "hub/skills/pack-app/SKILL.md"); try FileManager.default.createDirectory(at: s.deletingLastPathComponent(), withIntermediateDirectories: true); try Data("---\ntitle: Pack an app\ndescription: Packs it\n---\n# Pack".utf8).write(to: s); await m.refresh()
        XCTAssertEqual(m.hints, []); m.typed = "ask @f"; XCTAssertEqual(Set(m.hints.map(\.name)), ["Forge", "Field Notes"]); XCTAssertTrue(m.moveHint(1)); XCTAssertTrue(m.takeHint()); XCTAssertEqual(m.typed.hasPrefix("ask @F"), true); XCTAssertEqual(m.hints, []); XCTAssertFalse(m.takeHint()); m.typed = "sam@f"; XCTAssertEqual(m.hints, []); m.typed = "@no"; XCTAssertEqual(m.hints.map(\.name), ["Field Notes"]); XCTAssertTrue(m.closeHints()); XCTAssertEqual(m.hints, [])
        m.typed = "/pa"; m.readyHints(); for _ in 0..<100 where m.records == nil { try await Task.sleep(for: .milliseconds(20)) }; XCTAssertEqual(m.hints.map(\.name), ["pack-app"]); XCTAssertTrue(m.takeHint()); XCTAssertEqual(m.typed, "/pack-app "); XCTAssertEqual(m.hints, []); m.typed = "a /pa"; XCTAssertEqual(m.hints, [])
        m.typed = ""; m.talk(to: m.roster!.bots.first { $0.name == "Forge" }!); XCTAssertEqual(m.typed, "@Forge "); XCTAssertEqual(m.thread, HubNames.key)
    }
    func testTheFirstStartAsksOnlySomeoneNew() throws {
        let f = LocalFiles(folder.appending(path: "new")), l = Dead(), a = AppModel(files: f, mac: "Desk", connect: { _ in l }); a.greet(); XCTAssertEqual(a.welcome, .choose); a.leaveWelcome(); XCTAssertNil(a.welcome); let b = AppModel(files: f, mac: "Desk", connect: { _ in l }); b.greet(); XCTAssertNil(b.welcome)
    }
    struct Dead: Hub { func call(_ q: Request) async throws -> Reply { throw Unreachable("away") } }
}
