// The read-only tabs in the window: what they show, that using them changes nothing on HubMachine, and how they look in every theme.
import XCTest
import SwiftUI
@testable import HubvessaCore
@testable import HubvessaUI

extension WindowTests {
    static let hubTabs: [HubvessaUI.Tab] = [.plan, .records, .fleet, .knowledge]
    func loaded() async throws -> AppModel {
        let m = try model(demo: true); await m.refresh()
        for seg in PlanSegment.allCases { m.openPlan(seg); await m.lookAtHub(now: true) }
        for seg in RecordsSegment.allCases { m.openRecords(seg); await m.lookAtHub(now: true) }
        for seg in FleetSegment.allCases { m.openFleet(seg); await m.lookAtHub(now: true) }
        for seg in KnowledgeSegment.allCases { m.openKnowledge(seg); await m.lookAtHub(now: true) }; m.knowledgeSegment = .skills
        m.folder = "roadmap"; await m.openFolder("roadmap"); await m.pickFile("roadmap/Garden-Roadmap-2.1.0.md"); XCTAssertNil(m.hubProblem); m.historyPick.entry = m.entries.first { $0.kind == "rule" }?.id
        m.saved = [Saved(name: "watering-chart.md", at: Demo.day.timeIntervalSince1970 - 600, sha256: ""), Saved(name: "seed-list.csv", at: Demo.day.timeIntervalSince1970 - 2400, sha256: "")]
        return m
    }
    func testReadOnlyTabsInEveryThemeAtEverySize() async throws {
        let m = try await loaded()
        for (look, theme) in [(Preferences.Look.dark, "dark"), (.light, "light"), (.huddy, "huddy"), (.slate, "slate")] { for (n, s) in Self.sizes { for t in Self.hubTabs {
            m.setLook(look); m.tab = t; let name = "\(theme)-\(t.rawValue)\(n == "standard" ? "" : "-" + n)"; check(try await picture(m, name, s), name, m.palette)
        } } }
    }
    func testReadOnlyTabsFollowMacOS() async throws {
        _ = NSApplication.shared; let m = try await loaded(); XCTAssertEqual(m.prefs.look, .system)
        let was = NSApp.appearance, watch = Appearance(m); defer { NSApp.appearance = was; withExtendedLifetime(watch) {} }
        for (name, look, theme) in [("dark", NSAppearance.Name.darkAqua, Palette.dark), ("light", .aqua, .light)] {
            NSApp.appearance = NSAppearance(named: look); for _ in 0..<40 where m.palette != theme { try await Task.sleep(for: .milliseconds(25)) }
            for t in Self.hubTabs { m.tab = t; let n = "system-macos-\(name)-\(t.rawValue)"; check(try await picture(m, n, Self.sizes[0].1), n, theme) }
        }
    }
    func testOtherViewsOfTheReadOnlyTabsDraw() async throws {
        for look in [Preferences.Look.dark, .slate] {
            link?.on = true; let m = try await loaded(), size = Self.sizes[2].1; m.setLook(look)
            func shot(_ t: HubvessaUI.Tab, _ n: String) async throws { m.tab = t; _ = try await picture(m, "view-\(t.rawValue)-\(n)-\(look.rawValue)", size) }
            m.planSegment = .roadmap; m.roadmapPick.showing = 1; try await shot(.plan, "roadmap-list"); m.roadmapPick.showing = 2; try await shot(.plan, "roadmap-versions")
            m.planSegment = .today; m.todayPick.week = true; try await shot(.plan, "today-week"); m.todayPick = TodayPick(day: "2026-12-26"); try await shot(.plan, "today-no-plan"); m.todayPick = TodayPick(list: 3); try await shot(.plan, "today-waiting")
            m.recordsSegment = .files; m.previewing = true; try await shot(.records, "files-preview"); m.previewing = false; m.hits = HubFolder(folder).find("stage"); try await shot(.records, "files-search")
            m.fleetSegment = .telemetry; for i in 1...4 { m.telemetryPick = TelemetryPick(view: i, range: i % 3); try await shot(.fleet, ["", "builds", "soaks", "swap", "activity"][i]) }
            m.knowledgeSegment = .rules; for i in 1...3 { m.rulesPick.group = i; try await shot(.knowledge, ["", "standing", "gates", "deny"][i]) }
            m.knowledgeSegment = .skills; m.skillsPick.proposals = true; try await shot(.knowledge, "skills-proposals"); m.recordsSegment = .history; m.historyPick.query = "x"; m.historyFound = []; try await shot(.records, "history-no-matches")
            link.on = false; m.forgetHub(); await m.refresh(); for t in Self.hubTabs { try await shot(t, "not-connected") }; link.on = true
        }
    }
    func testEmptyTabsSayWhatIsMissing() async throws {
        let m = try model(); await m.refresh(); XCTAssertTrue(m.online)
        for t in Self.hubTabs where t != .fleet { m.tab = t; await m.lookAtHub(now: true); XCTAssertNil(m.hubProblem); XCTAssertNotNil(m.records); _ = try await picture(m, "empty-\(t.rawValue)", Self.sizes[2].1) }
    }
    /// Everything a person can do in the seven tabs, against a hub that is compared before and after.
    func testUsingEveryTabChangesNothingOnHubMachine() async throws {
        let m = try await loaded(), root = folder.appending(path: "hub"), before = try fingerprint(root), sources = try Data(contentsOf: folder.appending(path: "sources.json")), messages = hub.path(m.threadFiles[0]).deletingLastPathComponent(), kept = try fingerprint(messages), rev = try hub.rev
        m.openPlan(.roadmap); m.roadmapPick.version = m.records!.roadmaps[2].id; XCTAssertEqual(m.roadmap?.version, "2.0.0"); XCTAssertEqual(m.stage?.title, "Reading corner", "the first stage that is not finished"); m.roadmapPick.stage = m.roadmap!.stages[2].id; XCTAssertEqual(m.stage?.title, "Bed model"); await m.save(m.roadmap!.path)
        m.openPlan(.today); XCTAssertEqual(m.day?.done, 3); m.moveDay(1); XCTAssertEqual(m.dayDate, "2026-12-25"); m.moveDay(-3); XCTAssertEqual(m.dayDate, "2026-12-22"); m.todayPick.day = nil; XCTAssertEqual(m.week.count, 5); await m.save(m.day!.path)
        m.openRecords(.history); for k in 0..<4 { m.historyPick.kind = k; _ = m.entries }; m.historyPick.query = "greenhouse"; m.searchHistory(); for _ in 0..<40 where m.historyFound == nil { try await Task.sleep(for: .milliseconds(50)) }; XCTAssertEqual(m.historyFound?.count, 1); await m.save(m.records!.logs[0])
        m.openRecords(.files); m.pickFolder("projects"); XCTAssertEqual(m.folder, "projects"); m.fileQuery = "marigolds"; m.searchFiles(); for _ in 0..<60 where m.hits == nil { try await Task.sleep(for: .milliseconds(50)) }; XCTAssertEqual(m.hits?.hits.map(\.file.name), ["reading-corner.md"]); await m.save("projects/planner/reading-corner.md")
        m.openFleet(.telemetry); await m.readTelemetry(); XCTAssertEqual(m.telemetry?.now.swap, 451 << 20); XCTAssertGreaterThan(m.peak, 451 << 20)
        m.openKnowledge(.rules); m.rulesPick.query = "labels"; XCTAssertEqual(m.rules(m.records!.rules!.standing).map(\.name), ["Both names on labels"]); await m.save("rules/rules.md")
        m.openKnowledge(.skills); m.skillsPick.query = "gauge"; XCTAssertEqual(m.skills.map(\.name), ["Morning rain check"]); m.skillsPick.query = ""; m.skillsPick.usedBy = "Checker"; XCTAssertEqual(m.skills.count, 2); await m.save(m.skill!.path)
        m.askAbout("roadmap 2.1.0, Stage 2"); XCTAssertEqual(m.tab, .messages); XCTAssertEqual(m.thread, HubNames.key); XCTAssertEqual(m.typed, "About roadmap 2.1.0, Stage 2: "); m.askAbout("roadmap 2.1.0, Stage 2"); XCTAssertEqual(m.typed, "About roadmap 2.1.0, Stage 2: ", "asking twice does not write it twice")
        XCTAssertNil(m.hubProblem); XCTAssertEqual(try fingerprint(root), before); XCTAssertEqual(try Data(contentsOf: folder.appending(path: "sources.json")), sources); XCTAssertEqual(try fingerprint(messages), kept); XCTAssertEqual(try hub.rev, rev, "asking only prepares a message; nothing is sent")
        for n in ["Garden-Roadmap-2.0.0.md", "2026-12-24.md", "history.jsonl", "reading-corner.md", "rules.md", "SKILL.md"] { let f = m.prefs.folder.appending(path: n), sum = try XCTUnwrap(m.saved.first { $0.name == n }?.sha256, n); XCTAssertEqual(try Checksum.of(file: f), sum) }
    }
    func testADownloadThatWouldReplaceAFileAsks() async throws {
        let m = try await loaded(); m.openKnowledge(.rules); await m.save("rules/rules.md"); let f = m.prefs.folder.appending(path: "rules.md"); try Data("mine".utf8).write(to: f)
        await m.save("rules/rules.md"); XCTAssertTrue(m.dialog!.title.contains("Replace")); XCTAssertEqual(try Data(contentsOf: f), Data("mine".utf8)); m.dialog = nil
        await m.save("rules/missing.md"); XCTAssertTrue(m.dialog!.title.contains("was not saved")); XCTAssertTrue(m.dialog!.single)
    }
    /// The helper from 0.2.0 does not know these requests. Messages keeps working and the tab says what to do.
    func testAnOlderHelperIsExplained() async throws {
        struct Old: Hub { let inner: any Hub; func call(_ q: Request) async throws -> Reply { if [.hello, .sync, .send, .put, .get, .read, .flag, .search].contains(q.op) { return try await inner.call(q) }; throw HubError("\(HubNames.machine) did not understand the request. Update hubvessactl there.") } }
        let s = try store(); try Demo.fill(s, day: Demo.day); let m = AppModel(files: LocalFiles(folder.appending(path: "app")), connect: { _ in Old(inner: LocalHub(Service(s))) })
        await m.refresh(); m.openKnowledge(.rules); await m.lookAtHub(now: true); XCTAssertTrue(m.hubProblem!.contains("Update hubvessactl")); XCTAssertTrue(m.online); m.typed = "Still works"; await m.deliver(); XCTAssertNil(m.problem); XCTAssertEqual(m.shown.last?.body, "Still works")
    }
}
