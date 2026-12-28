// A whole first day in a temporary folder: a new hub, its Coordinator, one checked project, and a move to another hub and back. The hub in use is never opened.
import Foundation

public enum SelfCheck {
    public static func report(_ s: [SetupStep]) -> String { s.map { "\($0.ok ? "ok  " : "NO  ") \($0.name.padding(toLength: 18, withPad: " ", startingAt: 0)) \($0.proof)" }.joined(separator: "\n") + "\n" + (s.allSatisfy(\.ok) ? "PASS  \(s.count) of \(s.count) checks" : "FAIL  \(s.filter { !$0.ok }.count) of \(s.count) checks") }
    public static func hub() async -> [SetupStep] {
        let names = HubNames.current; defer { HubNames.current = names }
        let top = FileManager.default.temporaryDirectory.appending(path: "hubvessa-self-check-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: top) }
        let a = top.appending(path: "a"), b = top.appending(path: "b"); var s: [SetupStep] = []
        func step(_ n: String, _ go: () async throws -> String) async { do { s.append(SetupStep(n, try await go())) } catch { s.append(SetupStep(n, error.localizedDescription, false)) } }
        func sure(_ x: Bool, _ t: String) throws { guard x else { throw HubError(t) } }
        func store(_ u: URL) throws -> MessageStore { try MessageStore(u.appending(path: "store")) }
        /// Every file that moves, except the live database, which is compared by what is in it.
        func sums(_ u: URL) throws -> [String: String] { var o: [String: String] = [:]; for t in ["store/attachments", "hub", "bots"] { let r = u.appending(path: t); for case let p as String in FileManager.default.enumerator(atPath: r.path) ?? .init() { let f = r.appending(path: p); if (try? f.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { o["\(t)/\(p)"] = try Checksum.of(file: f) } } }; return o }
        let v = ProcessInfo.processInfo.operatingSystemVersion; var arch = "another"
        #if arch(arm64)
        arch = "arm64"
        #endif
        s.append(SetupStep("Mac", "\(arch), macOS \(v.majorVersion).\(v.minorVersion)", arch == "arm64" && v.majorVersion >= 15)); s.append(SetupStep("Helper", HelperVersion.current))
        await step("New hub") {
            _ = try HubSetup(a).create(HubProfile(machine: "Hub One", bot: "Atlas", key: "atlas")); let c = HubCard.read(a); try sure(c?.state == .live && c?.shell == false, "The hub is not in use, or its shell is on."); try sure(!HubTemplates.hasOldSoak(a), "The rules say 72 hours.")
            return "schema \(try store(a).schema), full shell off, soaks 24 hours"
        }
        var key = "", asked = ""; let c = Connector(a)
        func tool(_ n: String, _ x: [String: Any]) throws -> String {
            let r = c.answer(.init(method: "POST", path: "/mcp", heads: ["authorization": "Bearer " + key], body: Connector.out(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": n, "arguments": x] as [String: Any]])))
            let o = (try? JSONSerialization.jsonObject(with: r.body)) as? [String: Any], y = o?["result"] as? [String: Any], t = ((y?["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""; guard r.status == 200, y?["isError"] as? Bool == false else { throw HubError("\(n) answered \(r.status). \(t)") }; return t
        }
        await step("Hub connector") { try sure(c.answer(.init(method: "POST", path: "/mcp", heads: [:], body: Data())).status == 401, "It answered without a key."); key = try BotLinks(a).make("Atlas"); _ = try tool("hub_status", [:]); return "refused without a key, answered with one" }
        await step("First message") {
            let s = try store(a), f = top.appending(path: "note.txt"); try Data("A file for the round trip.".utf8).write(to: f); let m = try s.add(Message(thread: "atlas", from: .owner, name: "Owner", body: "Hello Atlas", files: [try s.receive(file: f)])); asked = m.id
            try sure(try tool("inbox", [:]).contains(m.id), "The Coordinator did not see it."); _ = try tool("send_message", ["text": "Hello", "reply_to": m.id, "questions": [["text": "Where first?", "options": [["label": "Here"], ["label": "There"]]]]])
            let r = try s.snapshot(for: .owner, thread: "atlas").messages.last; try sure(r?.replyTo == m.id && r?.questions?.count == 1, "The answer did not arrive."); return "sent, seen, answered with a question card"
        }
        await step("Bots and roles") {
            _ = try tool("report_bots", ["bots": [["name": "Atlas", "role": "coordinator"], ["name": "Forge", "role": "builder"]]]); let r = try RosterFile(a).confirm(); try sure(r.coordinator?.name == "Atlas" && r.waiting.isEmpty && r.bots.count == 2, "The roles are not as reported."); return "2 reported, roles confirmed, one Coordinator"
        }
        await step("Habits") { try sure(Habit.allCases.count == 12 && (try BoardFile(a).read().habits.isEmpty), "A habit is on by itself."); for h in Habit.allCases { var q = BoardAsk(.habit); q.habit = h; q.on = true; _ = try BoardFile(a).answer(q, owner: true, by: "Owner") }; return "12, all off at first, each can be turned on" }
        await step("One project") {
            _ = try tool("propose_project", ["name": "Site", "goal": "A page", "problem": "There is none", "limits": "Nothing else", "done": "The page opens", "bot": "Forge"]); let f = BoardFile(a); _ = try f.answer(BoardAsk(.agree, "Site"), owner: true, by: "Owner")
            _ = try tool("record_check", ["project": "Site", "check": "Opens", "proof": "It opened", "passed": true]); let w = try f.answer(BoardAsk(.finish, "Site"), owner: true, by: "Owner").works.first; try sure(w?.finished != nil && w?.checks.first?.ok == true, "It is not finished."); return "goal agreed, check recorded with proof, finished"
        }
        func move(_ x: URL, _ y: URL, _ n: (String, String)) async throws -> String {
            let was = try sums(x), had = try HubMoveDesk(x).state().counts; _ = try store(y)
            let j = try await HubMover(from: { Fresh(x) }, to: { Fresh(y) }, names: n, journal: top.appending(path: "move.json")).move(); try sure(try sums(y) == was, "A file differs."); try sure(try HubMoveDesk(y).state().counts == had, "The messages differ."); let o = HubCard.read(x); try sure(o?.state == .retired && HubCard.read(y)?.state == .live, "Not exactly one hub is in use.")
            try sure(o?.keepUntil.map { abs($0 - Date().timeIntervalSince1970 - 14 * 86_400) < 120 } == true, "The old hub is not kept for 14 days."); try sure((try? RosterFile(x).confirm()) == nil, "The old hub can still be changed."); return "\(j.files) files, every SHA-256 matches, old hub read-only for 14 days"
        }
        await step("Move away") { try await move(a, b, ("Hub One", "Hub Two")) }; await step("Move back") { try await move(b, a, ("Hub Two", "Hub One")) }
        await step("After both moves") { try sure(try store(a).find(asked)?.body == "Hello Atlas", "The first message is gone."); _ = try store(a).add(Message(thread: "atlas", from: .owner, name: "Owner", body: "Still here")); return "the first message is there and new ones are stored" }
        return s
    }
}
/// A hub in a folder, opened again for every request as a new connection would.
struct Fresh: Hub {
    let base: URL; init(_ b: URL) { base = b }
    func call(_ q: Request) async throws -> Reply { let r = try Service(MessageStore(base.appending(path: "store"))).answer(q); if let e = r.error { throw HubError(e) }; return r }
}
