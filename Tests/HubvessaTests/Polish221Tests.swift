
import XCTest
import UserNotifications
@testable import HubvessaCore
@testable import HubvessaUI

final class Polish221Tests: XCTestCase {
    func day(_ t: String) -> Day { var d = Day(date: "2026-01-31", path: "x"); d.fill(Sheet(t)); return d }
    func map(_ t: String) -> Roadmap { var r = Roadmap(version: "1.0", title: "x", path: "x", changed: 0); r.fill(Sheet(t)); return r }

    func testDayKeepsPlainNestedUnknownAndProseLines() {
        let mixed = day("# D\n## Plan\n- [ ] Boxed\n- Plain line without box\n")
        XCTAssertEqual(mixed.items.map(\.text), ["Boxed", "Plain line without box"])
        let nested = day("# D\n## Plan\n- [ ] Parent\n  - [ ] Child one\n  - Child two\n- [ ] Next\n")
        XCTAssertEqual(nested.items.map(\.text), ["Parent", "Child one", "Child two", "Next"])
        let unknown = day("# D\n## Plan\n- [-] Cancelled\n- [>] Moved\n- [ ] Open\n")
        XCTAssertEqual(unknown.items.map(\.text), ["[-] Cancelled", "[>] Moved", "Open"])
        let prose = day("# D\n## Plan\nSome prose that is not a list.\n- [ ] Real item\n")
        XCTAssertTrue(prose.items.map(\.text).contains("Some prose that is not a list."))
        XCTAssertTrue(prose.items.map(\.text).contains("Real item"))
        let table = day("# D\n## Plan\n| Task | Done |\n|---|---|\n| Beds | yes |\n")
        XCTAssertFalse(table.items.isEmpty, "table lines in Plan are shown")
    }

    func testDayReadsSetextDeepHeadingsBOMAndCRLF() {
        let setext = day("Plan\n----\n- [ ] Setext item\n")
        XCTAssertEqual(setext.items.map(\.text), ["Setext item"])
        let deep = day("# D\n##### Deep\n- [ ] Deep item\n")
        XCTAssertTrue(deep.items.map(\.text).contains("Deep item") || deep.unread?.contains("Deep") == true)
        let bom = day("\u{FEFF}# D\n## Plan\n- [x] Beds\n")
        XCTAssertEqual(bom.items.map(\.text), ["Beds"])
        let crlf = day("# D\r\n## Plan\r\n- [ ] Soil\r\n")
        XCTAssertEqual(crlf.items.map(\.text), ["Soil"])
    }

    func testWaitingOnAnyNameIsRead() {
        let d = day("# D\n## Plan\n- [ ] A\n## Waiting on Reviewer\n- One thing\n")
        XCTAssertEqual(d.waiting, ["One thing"])
        XCTAssertNil(d.unread)
    }

    func testRoadmapStagesWrittenAsListOrTableAreKept() {
        let list = map("# R\n## Stages\n- Stage one: do it\n- Stage two\n")
        XCTAssertEqual(list.stages.map(\.title), ["Stage one: do it", "Stage two"])
        let table = map("# R\n## Stages\n| Stage | Status |\n|---|---|\n| Beds | done |\n")
        XCTAssertEqual(table.stages.map(\.title), ["Beds"])
        let plus = map("# R\n## Stages\n### Stage 1 · Beds\n+ child point\n- dash point\n")
        XCTAssertTrue(plus.stages.first?.points.contains("dash point") == true)
    }

    func testHistoryFlagsBadLinesAndReadsCRLFFractionalAndSpacedDates() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "h221-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let hist = base.appending(path: "hub/history")
        try FileManager.default.createDirectory(at: hist, withIntermediateDirectories: true)
        let good = "{\"when\": \"2026-12-23T22:30:00-05:00\", \"project\": \"Nestora\", \"kind\": \"release\", \"event\": \"ok\", \"by\": \"Owner\", \"text\": \"t\", \"links\": []}"
        let body = "\u{FEFF}" + good + "\r\n{broken\r\n" + good.replacingOccurrences(of: "2026-12-23T22:30:00-05:00", with: "2026-12-23T22:30:00.123-05:00") + "\n" + good.replacingOccurrences(of: "2026-12-23T22:30:00-05:00", with: "2026-12-23 22:30:00") + "\n"
        try body.write(to: hist.appending(path: "history.jsonl"), atomically: true, encoding: .utf8)
        let h = HubFolder(base)
        let store = try MessageStore(base.appending(path: "no-store"))
        let entries = try Entry.read(h, store)
        XCTAssertEqual(entries.filter { $0.kind != "unreadable" }.count, 3)
        XCTAssertEqual(entries.filter { $0.kind == "unreadable" }.count, 1)
        XCTAssertTrue(entries.contains { $0.event.contains("Unreadable line") && $0.text.contains("broken") })
    }

    @MainActor func testMissedReminderAndUTCTrigger() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let past = Reminder(id: "p", title: "Past", at: now.timeIntervalSince1970 - 30)
        let future = Reminder(id: "f", title: "Future", at: now.timeIntervalSince1970 + 30)
        let done = Reminder(id: "d", title: "Done", at: now.timeIntervalSince1970 - 30, done: true)
        XCTAssertTrue(ReminderScheduler.isMissed(past, now: now))
        XCTAssertFalse(ReminderScheduler.isMissed(future, now: now))
        XCTAssertFalse(ReminderScheduler.isMissed(done, now: now))
        let req = ReminderScheduler.makeRequest(for: future, now: now)
        let trigger = try XCTUnwrap(req?.trigger as? UNCalendarNotificationTrigger)
        XCTAssertEqual(trigger.dateComponents.timeZone?.secondsFromGMT(), 0)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let fire = utc.date(from: trigger.dateComponents)
        XCTAssertEqual(fire?.timeIntervalSince1970 ?? 0, future.at, accuracy: 1)
    }

    func testSynthesizedHubFilesKeepTheirLines() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "hub221-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let daily = root.appending(path: "hub/plans/daily")
        let hist = root.appending(path: "hub/history")
        try FileManager.default.createDirectory(at: daily, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: hist, withIntermediateDirectories: true)
        for date in ["2026-12-24", "2026-12-25", "2026-12-26", "2026-12-28"] {
            let text = "# Plan for \(date)\n\n## Plan\n- [x] Done item\n- [ ] Open item\n\n## Waiting on Reviewer\n- One thing\n"
            try text.write(to: daily.appending(path: "\(date).md"), atomically: true, encoding: .utf8)
        }
        let line = "{\"when\": \"2026-12-23T22:30:00-05:00\", \"project\": \"Nestora\", \"kind\": \"release\", \"event\": \"ok\", \"by\": \"Owner\", \"text\": \"t\", \"links\": []}"
        let body = (0..<54).map { _ in line }.joined(separator: "\n") + "\n"
        try body.write(to: hist.appending(path: "history.jsonl"), atomically: true, encoding: .utf8)
        let h = HubFolder(root)
        let days = Day.read(h)
        XCTAssertEqual(days.count, 4)
        for d in days {
            XCTAssertFalse(d.items.isEmpty, d.date)
            XCTAssertFalse(d.waiting.isEmpty, "waiting list \(d.date)")
        }
        let store = try MessageStore(root.appending(path: "no-store"))
        XCTAssertEqual(try Entry.read(h, store).filter { $0.source == "history.jsonl" }.count, 54)
    }
    @MainActor func testDeniedPermissionIsRecordedAndSyncDoesNotDuplicate() async {
        let center = MockReminderCenter()
        center.authorized = false
        let scheduler = ReminderScheduler(center: center)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let item = Reminder(id: "a", title: "Later", at: now.timeIntervalSince1970 + 60)
        await scheduler.sync([item], now: now)
        XCTAssertTrue(scheduler.permissionDenied)
        XCTAssertTrue(center.added.isEmpty)
        center.authorized = true
        await scheduler.sync([item], now: now)
        await scheduler.sync([item], now: now)
        XCTAssertFalse(scheduler.permissionDenied)
        XCTAssertEqual(Set(center.added.map(\.identifier)).count, 1)
    }

}
