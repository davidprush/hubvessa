// Projects with a goal, checks and proof, and the twelve habits a hub can keep. Everything is in bots/work.json, and every habit is off until the owner turns it on.
import Foundation

public enum Habit: Int, Codable, Sendable, CaseIterable, Identifiable { case fewBots = 1, sayGoal, ownSkills, keptSkills, trust, events, hourly, freshBot, scripts, source, proof, review
    public var id: Int { rawValue }
    public var title: String { switch self { case .fewBots: "A few good bots"; case .sayGoal: "Say the goal back"; case .ownSkills: "Bots write their skills"; case .keptSkills: "Skills have versions"; case .trust: "Trust is earned"; case .events: "Wake on events"; case .hourly: "Hourly is the limit"; case .freshBot: "A fresh bot for repeat jobs"; case .scripts: "Fixed steps become code"; case .source: "Second mistake? Fix the source"; case .proof: "No proof, not done"; case .review: "One bot looks after the others" } }
    /// What this hub does while the habit is on.
    public var effect: String { switch self {
        case .fewBots: "Says so when more than 15 bots are on the list."
        case .sayGoal: "Work starts only after you agree to the goal, problem, limits and done line."
        case .ownSkills: "Shows skills that miss when, steps, never or proof."
        case .keptSkills: "Keeps a copy of the skill library each time it changes."
        case .trust: "A bot moves up a step only after checked projects."
        case .events: "Marks routines that run on a timer."
        case .hourly: "Refuses routines faster than once an hour."
        case .freshBot: "Refuses timer routines in the Coordinator's own chat."
        case .scripts: "Points out checks done by hand three times without a script."
        case .source: "A mistake logged twice needs the fix at its source."
        case .proof: "A project finishes only with proof, or a reason for what was not checked."
        case .review: "Takes one weekly review: broke, fixed, noisy, merge, ask."
    } }
    /// Four of them are about bots and are kept in Settings, Hub & Bots. The other eight are in Projects.
    public var isAboutBots: Bool { [.fewBots, .events, .hourly, .freshBot].contains(self) }
}
public struct Proof: Codable, Equatable, Identifiable, Sendable { public var name: String, proof: String, ok: Bool, by: String, at: Double; public var id: String { name } }
public struct Unchecked: Codable, Equatable, Identifiable, Sendable { public var what: String, why: String, by: String; public var id: String { what }; public var line: String { "Not checked: \(what) because \(why)" } }
public struct Work: Codable, Equatable, Identifiable, Sendable {
    public init(id: String = "", name: String = "", from: String = "", made: Double = 0) { self.id = id; self.name = name; self.from = from; self.made = made }
    public var id: String, name: String, goal = "", problem = "", limits = "", done = "", bot = "", from: String, made: Double, agreed: Double?, finished: Double?, checks: [Proof] = [], unchecked: [Unchecked] = []
    public enum Stage: String, Sendable { case proposed, agreed, checking, ready, finished; public var title: String { switch self { case .proposed: "waits for you"; case .agreed: "agreed"; case .checking: "checking"; case .ready: "ready to finish"; case .finished: "finished" } } }
    public var stage: Stage { finished != nil ? .finished : agreed == nil ? .proposed : checks.isEmpty ? .agreed : checks.allSatisfy(\.ok) ? .ready : .checking }
    /// Finished with at least one check, and none that failed.
    public var isProved: Bool { finished != nil && !checks.isEmpty && checks.allSatisfy(\.ok) }
}
public enum FixKind: String, Codable, Sendable, CaseIterable { case impossible, fails, tested, written; public var title: String { switch self { case .impossible: "made impossible"; case .fails: "made to fail"; case .tested: "covered by a test"; case .written: "written down" } } }
public struct Correction: Codable, Equatable, Identifiable, Sendable { public var id: String, mistake: String, fix: String, kind: FixKind?, times = 1, first: Double, last: Double, by: String }
public struct Routine: Codable, Equatable, Identifiable, Sendable { public var name: String, bot: String, event: String?, minutes: Int?, by: String, at: Double; public var id: String { name }; public var when: String { event.map { "on \($0)" } ?? minutes.map { $0 % 1440 == 0 ? "every \($0 / 1440) d" : $0 % 60 == 0 ? "every \($0 / 60) h" : "every \($0) min" } ?? "" } }
public struct Script: Codable, Equatable, Identifiable, Sendable { public var name: String, does: String, result: String, by: String, at: Double; public var id: String { name } }
public struct Review: Codable, Equatable, Identifiable, Sendable { public var at: Double, by: String, broke: [String] = [], fixed: [String] = [], noisy: [String] = [], merge: [String] = [], ask: [String] = []; public var id: Double { at } }
public struct SkillsCopy: Codable, Equatable, Identifiable, Sendable { public var number: Int, sum: String, at: Double, files: Int, changed: [String]; public var id: Int { number } }

public struct Board: Codable, Equatable, Sendable {
    public var schema = 1, habits: Set<Habit> = [], works: [Work] = [], corrections: [Correction] = [], routines: [Routine] = [], scripts: [Script] = [], reviews: [Review] = [], skills: [SkillsCopy] = []
    public init() {}
    public func has(_ h: Habit) -> Bool { habits.contains(h) }
    /// Checks done by hand in three projects or more, without a script by that name.
    public var byHand: [(name: String, times: Int)] { Dictionary(grouping: works.flatMap { $0.checks.map { $0.name.lowercased() } }, by: { $0 }).filter { k, v in v.count >= 3 && !scripts.contains { $0.name.lowercased() == k } }.map { ($0.key, $0.value.count) }.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 } }
    public func reviewIsDue(at t: Double) -> Bool { has(.review) && t - (reviews.map(\.at).max() ?? 0) >= 6 * 86_400 }
    public func proved(_ bot: String) -> Int { works.filter { Bot.id($0.bot) == Bot.id(bot) && $0.isProved }.count }
}
/// One change. What only the owner may do is refused when a bot asks.
public struct BoardAsk: Codable, Sendable {
    public enum Step: String, Codable, Sendable, CaseIterable { case list, habit, propose, edit, agree, finish, reopen, remove, check, unchecked, correct, routine, script, review }
    public var step: Step, id = "", work: Work?, habit: Habit?, on: Bool?, name: String?, text: String?, ok: Bool?, kind: FixKind?, event: String?, minutes: Int?, bot: String?, review: Review?
    public init(_ s: Step, _ id: String = "") { step = s; self.id = id }
    var isOwners: Bool { [.habit, .agree, .finish, .reopen, .remove].contains(step) }
}
public struct BoardFile: Sendable {
    let base: URL
    var now: @Sendable () -> Double = { Date().timeIntervalSince1970 }
    public init(_ base: URL) { self.base = base }
    private var file: URL { base.appending(path: "bots/work.json") }
    public func read() throws -> Board {
        guard FileManager.default.fileExists(atPath: file.path) else { return Board() }
        guard let d = try? Data(contentsOf: file), let b = try? JSONDecoder().decode(Board.self, from: d) else { throw HubError("The project list can't be read, so it was not changed.") }; return b
    }
    private func change(_ f: (inout Board) throws -> Void) throws -> Board {
        try HubCard.mayChange(base); let fm = FileManager.default; try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let d = open(base.appending(path: "bots/.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600); guard d >= 0 else { throw HubError("The project list can't be changed.") }; defer { close(d) }; guard flock(d, LOCK_EX) == 0 else { throw HubError("The project list is busy.") }
        var b = try read(); let was = b; try f(&b); if b != was { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; try e.encode(b).write(to: file, options: .atomic); try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path) }; return b
    }
    private func line(_ s: String?, _ what: String, _ most: Int = 400) throws -> String { let t = (s ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " "); guard !t.isEmpty else { throw HubError("\(what) is missing.") }; guard t.count <= most else { throw HubError("\(what) is too long. Use up to \(most) letters.") }; return t }
    private func at(_ b: Board, _ id: String) throws -> Int { let k = id.lowercased(), m = b.works.indices.filter { b.works[$0].id == id || b.works[$0].name.lowercased() == k || k.count >= 4 && b.works[$0].id.lowercased().hasPrefix(k) }; guard m.count == 1 else { throw HubError(m.isEmpty ? "There is no project called \(id)." : "More than one project matches \(id).") }; return m[0] }

    public func answer(_ q: BoardAsk, owner: Bool, by who: String) throws -> Board {
        guard owner || !q.isOwners else { throw HubError(q.step == .finish ? "The owner finishes a project, in the app." : q.step == .agree ? "The owner agrees to a goal, in the app." : "Only the owner can do that, in the app.") }
        switch q.step {
        case .list: if try read().has(.keptSkills) { try? keepSkills() }; return try read()
        case .habit: guard let h = q.habit else { throw HubError("Which habit?") }; _ = try change { b in if q.on == true { b.habits.insert(h) } else { b.habits.remove(h) } }; if h == .keptSkills, q.on == true { try keepSkills() }; return try read()
        case .propose, .edit: return try change { b in
            guard let w = q.work else { throw HubError("There was no project.") }; let name = try line(w.name, "The name", 60), needs = b.has(.sayGoal)
            var n: Work; if q.step == .edit { n = b.works[try at(b, q.id)]; guard n.finished == nil else { throw HubError("\(n.name) is finished. Open it again first.") } } else { n = Work(id: UUID().uuidString, name: name, from: who, made: now()) }
            guard !b.works.contains(where: { $0.id != n.id && $0.name.lowercased() == name.lowercased() }) else { throw HubError("There is a project called \(name) already.") }
            let was = n; n.name = name; n.goal = try line(w.goal, "The goal"); n.done = try line(w.done, "The line that says when it is done")
            if needs { n.problem = try line(w.problem, "The problem"); n.limits = try line(w.limits, "The limits") } else { n.problem = w.problem.trimmingCharacters(in: .whitespacesAndNewlines); n.limits = w.limits.trimmingCharacters(in: .whitespacesAndNewlines) }
            n.bot = w.bot.trimmingCharacters(in: .whitespaces)
            // A bot's new wording waits for the owner again. The owner's own wording is agreed as it is written.
            if owner { n.agreed = now() } else if !needs { n.agreed = n.agreed ?? now() } else if (n.goal, n.problem, n.limits, n.done) != (was.goal, was.problem, was.limits, was.done) { n.agreed = nil }
            if let i = b.works.firstIndex(where: { $0.id == n.id }) { b.works[i] = n } else { b.works.insert(n, at: 0) } }
        case .agree: return try change { b in b.works[try at(b, q.id)].agreed = now() }
        case .finish: return try change { b in
            let i = try at(b, q.id), w = b.works[i]; guard w.agreed != nil else { throw HubError("Agree to the goal first.") }
            if b.has(.proof) { guard !w.checks.isEmpty else { throw HubError("No proof, not done: \(w.name) has no check yet.") }; if let c = w.checks.first(where: { !$0.ok }) { throw HubError("No proof, not done: “\(c.name)” did not pass.") } }
            b.works[i].finished = now() }
        case .reopen: return try change { b in b.works[try at(b, q.id)].finished = nil }
        case .remove: return try change { b in
            switch q.name { case "correction": b.corrections.removeAll { $0.id == q.id }; case "routine": b.routines.removeAll { $0.name == q.id }; case "script": b.scripts.removeAll { $0.name == q.id }; default: b.works.remove(at: try at(b, q.id)) } }
        case .check: return try change { b in
            let i = try at(b, q.id), w = b.works[i]; guard w.finished == nil else { throw HubError("\(w.name) is finished.") }; guard w.agreed != nil else { throw HubError("The owner has not agreed to the goal of \(w.name) yet.") }
            let c = Proof(name: try line(q.name, "The name of the check", 80), proof: try line(q.text, "The proof, such as a test result, a link or a file"), ok: q.ok ?? false, by: who, at: now())
            if let k = w.checks.firstIndex(where: { $0.name.lowercased() == c.name.lowercased() }) { b.works[i].checks[k] = c } else { guard w.checks.count < 60 else { throw HubError("A project has up to 60 checks.") }; b.works[i].checks.append(c) }
            b.works[i].unchecked.removeAll { $0.what.lowercased() == c.name.lowercased() } }
        case .unchecked: return try change { b in
            let i = try at(b, q.id); guard b.works[i].finished == nil else { throw HubError("\(b.works[i].name) is finished.") }; let u = Unchecked(what: try line(q.name, "What was not checked", 80), why: try line(q.text, "The reason it was not checked"), by: who)
            b.works[i].unchecked.removeAll { $0.what.lowercased() == u.what.lowercased() }; b.works[i].unchecked.append(u) }
        case .correct: return try change { b in
            let m = try line(q.name, "The mistake", 200), f = try line(q.text, "The fix")
            if let i = b.corrections.firstIndex(where: { Self.same($0.mistake, m) }) {
                if b.has(.source), q.kind == nil { throw HubError("This happened before. Fix what causes it, and say how: \(FixKind.allCases.map(\.rawValue).joined(separator: ", ")).") }
                b.corrections[i].times += 1; b.corrections[i].fix = f; b.corrections[i].kind = q.kind ?? b.corrections[i].kind; b.corrections[i].last = now()
            } else { b.corrections.insert(Correction(id: UUID().uuidString, mistake: m, fix: f, kind: q.kind, first: now(), last: now(), by: who), at: 0) } }
        case .routine: return try change { b in
            let n = try line(q.name, "The name of the routine", 80), bot = (q.bot ?? who).trimmingCharacters(in: .whitespaces); guard (q.event == nil) != (q.minutes == nil) else { throw HubError("A routine wakes on an event, or on a timer in minutes.") }
            if let m = q.minutes { guard m >= 1 else { throw HubError("A timer needs a number of minutes.") }; if b.has(.hourly), m < 60 { throw HubError("Hourly is the limit. \(n) asks for every \(m) minutes.") }; if b.has(.freshBot), let c = try RosterFile(base).read().coordinator, c.id == Bot.id(bot) { throw HubError("Give \(n) a bot of its own. The Coordinator's long chat makes each run cost more.") } }
            b.routines.removeAll { $0.name.lowercased() == n.lowercased() }; b.routines.append(Routine(name: n, bot: bot, event: try q.event.map { try line($0, "The event", 80) }, minutes: q.minutes, by: who, at: now())) }
        case .script: return try change { b in let n = try line(q.name, "The name of the script", 80); b.scripts.removeAll { $0.name.lowercased() == n.lowercased() }; b.scripts.insert(Script(name: n, does: try line(q.text, "What the script does"), result: "", by: who, at: now()), at: 0) }
        case .review: return try change { b in
            guard b.has(.review) else { throw HubError("The weekly review is off. The owner turns it on in Projects.") }; guard var r = q.review else { throw HubError("The review is missing.") }
            if let l = b.reviews.map(\.at).max(), now() - l < 6 * 86_400 { throw HubError("There was a review less than six days ago. Once a week is enough.") }
            func clean(_ a: [String]) -> [String] { a.prefix(12).map { String($0.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(300)) }.filter { !$0.isEmpty } }
            r.at = now(); r.by = who; r.broke = clean(r.broke); r.fixed = clean(r.fixed); r.noisy = clean(r.noisy); r.merge = clean(r.merge); r.ask = clean(r.ask); guard !(r.broke + r.fixed + r.noisy + r.merge + r.ask).isEmpty else { throw HubError("The review says nothing.") }
            b.reviews.insert(r, at: 0); b.reviews = Array(b.reviews.prefix(26)) }
        }
    }
    /// The same mistake in other words of the same kind: letters and numbers only.
    static func same(_ a: String, _ b: String) -> Bool { func k(_ s: String) -> [Substring] { s.lowercased().split { !$0.isLetter && !$0.isNumber } }; return k(a) == k(b) }
    /// A numbered copy of hub/skills, made only when something in it changed. Skills themselves are never touched.
    private func keepSkills() throws {
        let fm = FileManager.default, root = base.appending(path: "hub/skills"); guard fm.fileExists(atPath: root.path) else { return }
        var sums: [String: String] = [:]; let top = root.resolvingSymlinksInPath().path
        for case let u as URL in fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) ?? .init() where (try? u.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { sums[String(u.resolvingSymlinksInPath().path.dropFirst(top.count + 1))] = try Checksum.of(file: u) }
        let sum = Checksum.of(Data(sums.sorted { $0.key < $1.key }.map { "\($0.value)  \($0.key)\n" }.joined().utf8)), b = try read(); guard !sums.isEmpty, b.skills.first?.sum != sum else { return }
        let n = (b.skills.first?.number ?? 0) + 1, to = base.appending(path: "bots/skill-library/\(String(format: "%04d", n))-\(sum.prefix(8))"); var was: [String: String] = [:]
        if let l = b.skills.first, let t = try? String(contentsOf: base.appending(path: "bots/skill-library/\(String(format: "%04d", l.number))-\(l.sum.prefix(8))/SHA256SUMS"), encoding: .utf8) { for x in t.split(separator: "\n") { let p = x.components(separatedBy: "  "); if p.count >= 2 { was[p.dropFirst().joined(separator: "  ")] = p[0] } } }
        try fm.createDirectory(at: to, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for f in sums.keys { let d = to.appending(path: f); try fm.createDirectory(at: d.deletingLastPathComponent(), withIntermediateDirectories: true); if fm.fileExists(atPath: d.path) { try fm.removeItem(at: d) }; try fm.copyItem(at: root.appending(path: f), to: d) }
        try Data(sums.sorted { $0.key < $1.key }.map { "\($0.value)  \($0.key)\n" }.joined().utf8).write(to: to.appending(path: "SHA256SUMS"), options: .atomic)
        let changed = Set(sums.keys).union(was.keys).filter { sums[$0] != was[$0] }.sorted()
        _ = try change { b in guard b.skills.first?.sum != sum else { return }; b.skills.insert(SkillsCopy(number: n, sum: sum, at: now(), files: sums.count, changed: was.isEmpty ? [] : Array(changed.prefix(20))), at: 0) }
    }
}
/// Which of the four parts a good skill has are missing.
public enum SkillParts {
    static let parts: [(String, [String])] = [("when", ["when", "use this", "use when", "trigger"]), ("steps", ["steps", "how to", "procedure", "workflow", "process", "how it works"]), ("never", ["never", "do not", "don't", "must not", "avoid"]), ("proof", ["proof", "verify", "verification", "check", "done when", "evidence"])]
    public static func missing(_ s: Skill) -> [String] {
        let t = Sheet(s.body), heads = t.parts.map { $0.title.lowercased() }
        return parts.filter { p in !heads.contains { h in p.1.contains { h.contains($0) } } && !(p.0 == "when" && !s.about.isEmpty) }.map(\.0)
    }
}
