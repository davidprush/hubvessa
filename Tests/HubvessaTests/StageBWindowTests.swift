// 2.0.0 in the window: Hub & Bots and the first start. Set HUBVESSA_RETINA to keep the two-times pictures.
import XCTest
import SwiftUI
@testable import HubvessaCore
@testable import HubvessaUI

extension WindowTests {
    /// The demo hub, set up as 2.0.0 sets one up, with five bots, three projects and a question.
    func staffed() async throws -> AppModel {
        let m = try model(demo: true), names = HubNames.current; addTeardownBlock { HubNames.current = names; Connector.drawn = nil; unsetenv("HUBVESSA_SSH") }; Connector.drawn = ["127.0.0.1", "192.0.2.10"]; setenv("HUBVESSA_SSH", folder.appending(path: "ssh").path, 1)
        if HubCard.read(folder) == nil {
            _ = try HubSetup(folder).create(HubNames.current); let f = RosterFile(folder), lead = HubNames.bot
            _ = try f.report([Bot(lead, suggested: .coordinator, about: "Plans the day and hands work to the others"), Bot("Forge", suggested: .builder, about: "Builds the planner app"), Bot("Checker", suggested: .reviewer, about: "Tries every build before it is used"), Bot("Almanac", suggested: .specialist, about: "Weather and planting dates"), Bot("Gatekeeper", suggested: .ops, about: "Backups and updates")], by: lead)
            _ = try f.setRole("forge", .builder); _ = try f.setRole("checker", .reviewer); _ = try f.setRole("almanac", .specialist)
            let b = BoardFile(folder); func own(_ s: BoardAsk.Step, _ id: String = "", _ g: (inout BoardAsk) -> Void = { _ in }) throws { var q = BoardAsk(s, id); g(&q); _ = try b.answer(q, owner: true, by: Demo.person) }
            for h in Habit.allCases { try own(.habit) { $0.habit = h; $0.on = true } }
            func work(_ n: String, _ goal: String, _ done: String) -> Work { var w = Work(name: n); w.goal = goal; w.problem = "The paper calendar is always in the wrong room."; w.limits = "The old calendar stays until spring. No accounts, nothing sent outside the house."; w.done = done; w.bot = "Forge"; return w }
            try own(.propose) { $0.work = work("Planting calendar", "One page that shows what to plant this month.", "The page opens on the tablet and shows December.") }; try own(.agree, "Planting calendar")
            try own(.check, "Planting calendar") { $0.name = "Opens on the tablet"; $0.text = "Opened twice, first page in 0.4 s"; $0.ok = true }; try own(.check, "Planting calendar") { $0.name = "Dates match the almanac"; $0.text = "62 of 62 dates compared"; $0.ok = true }
            try own(.unchecked, "Planting calendar") { $0.name = "Printing"; $0.text = "no printer was on" }
            try own(.propose) { $0.work = work("Rain gauge log", "A list of the rain each morning.", "Seven mornings are in the list.") }; try own(.agree, "Rain gauge log"); try own(.check, "Rain gauge log") { $0.name = "Reads the gauge"; $0.text = "2 of 7 mornings missing"; $0.ok = false }
            var w = work("Seed shelf labels", "Labels that can be read from the door.", "Every drawer has one."); w.bot = "Almanac"; try own(.propose) { $0.work = w }
            for _ in 0..<2 { try own(.correct) { $0.name = "Wrote the frost date in the wrong month"; $0.text = "Dates now come from the almanac file"; $0.kind = .written } }
            try own(.review) { $0.review = Review(at: 0, by: HubNames.bot, broke: ["The rain gauge stopped at 03:10 EST for two hours."], fixed: ["It starts again by itself."], noisy: ["Six messages about the same backup."], merge: ["Almanac and Gatekeeper both read the weather."], ask: ["Can the morning check move to 07:30 EST?"]) }
            var x = Message(thread: HubNames.key, from: .bot, name: lead, body: "Forge can start on the calendar tonight. Two things are yours to decide:"); x.questions = [Question("Which page should come first?", [.init("This month", "What to plant now"), .init("The whole year", "Twelve small calendars")]), Question("Who gets the printed copy?", [.init("Kitchen"), .init("Shed"), .init("Neighbours")], many: true)]; _ = try hub.add(x)
        }
        m.clock = { Demo.day }; await m.refresh(); await m.loadBots(); await m.loadBoard(); XCTAssertNil(m.hubTask.problem); XCTAssertEqual(m.roster?.bots.count, 5); XCTAssertEqual(m.board?.works.count, 3); return m
    }
    /// Draws the window, checks that nothing spills, and keeps it at two times. The look at each region is left out where one is meant to be empty or dimmed.
    func drawn(_ m: AppModel, _ name: String, _ size: CGSize, full: Bool = true, _ act: ((NSView) -> Void)? = nil) async throws { let r = try await picture(m, name, size, then: act); if full { check(r, name, m.palette) }; guard ProcessInfo.processInfo.environment["HUBVESSA_RETINA"] != nil else { return }
        let (w, v) = try await opened(m, size); act?(v); try await settle(v); try keep2(bitmap(v), name); w.orderOut(nil); w.contentView = nil }
    func keep2(_ r: NSBitmapImageRep, _ name: String) throws { let out = ProcessInfo.processInfo.environment["HUBVESSA_RETINA"]!; try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true); try r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/v200-\(name).png")) }

    func testHubAndBotsInEveryThemeAndSize() async throws {
        let m = try await staffed(); m.tab = .settings; m.section = AppModel.hubSection
        m.hubTask.steps = HubSetup(folder).check()
        for (l, n) in Self.looks { m.setLook(l); for p in HubPart.allCases { m.hubPart = p; for (s, z) in Self.sizes { try await drawn(m, "hub-\(p)-\(n)-\(s)", z) } } }
        m.setLook(.dark); m.hubPart = .move; m.hubTask = HubTask(doing: "Copying to Mac mini", progress: MoveProgress(step: .copy, done: 41, total: 102, doing: "Copying to Mac mini")); try await drawn(m, "hub-moving-dark", Self.sizes[2].1)
        m.hubTask = HubTask(problem: "The connection closed while files were copied. Neither Mac lost anything. Choose Finish the move."); try await drawn(m, "hub-move-cut-dark", Self.sizes[2].1)
        m.hubPart = .ways; m.hubTask = HubTask(invite: "This is a connector key for the hub.\nAddress: http://192.0.2.10:8737/mcp\nKey: shown once"); try await drawn(m, "hub-invite-dark", Self.sizes[2].1)
    }
    func testTheFirstStartInEveryTheme() async throws {
        let m = try model(); m.hubForm.machine = Demo.mac
        for (l, n) in Self.looks { m.setLook(l); for (w, s) in [(Welcome.choose, "choose"), (.form, "form"), (.connect, "connect")] { m.welcome = w; for z in [0, 2] { try await drawn(m, "welcome-\(s)-\(n)-\(Self.sizes[z].0)", Self.sizes[z].1, full: false) } } }
        m.setLook(.dark); m.welcome = .form; m.hubTask = HubTask(problem: "A hub needs macOS 15 or newer."); try await drawn(m, "welcome-problem-dark", Self.sizes[2].1, full: false)
        m.hubTask = HubTask(); m.leaveWelcome(); XCTAssertNil(m.welcome); let again = try model(); again.greet(); XCTAssertNil(again.welcome, "a copy with settings is never asked")
    }
}
