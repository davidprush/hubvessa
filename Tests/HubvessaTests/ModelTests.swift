// What the window does: sending, keeping what was typed, filters, notices and downloads.
import XCTest
import SwiftUI
@testable import HubvessaCore
@testable import HubvessaUI

/// A hub that can be switched off, or lose an answer after storing the message.
final class Switch: Hub, @unchecked Sendable {
    let inner: LocalHub; private let l = NSLock(); private var _on = true, _lose = false
    init(_ s: MessageStore, service: Service) { inner = LocalHub(service) }
    init(_ s: MessageStore, demo: Bool = false) { inner = LocalHub(demo ? Service(s, gauge: Demo.telemetry) : Service(s)) }
    var on: Bool { get { l.withLock { _on } } set { l.withLock { _on = newValue } } }
    var loseAnswer: Bool { get { l.withLock { _lose } } set { l.withLock { _lose = newValue } } }
    func call(_ q: Request) async throws -> Reply {
        guard on else { throw Unreachable("\(HubNames.machine) is not answering at hub.example.") }
        let r = try await inner.call(q); if loseAnswer, q.op == .send { throw Unreachable("The connection to \(HubNames.machine) closed.") }; return r
    }
}
@MainActor class ModelCase: Scratch {
    var hub: MessageStore!, link: Switch!, told: [String] = []
    func model(demo: Bool = false) throws -> AppModel {
        if hub == nil { hub = try store(); if demo { try Demo.fill(hub, day: Demo.day); try Demo.fillHub(folder) }; link = Switch(hub, demo: demo) }
        let link = link!, m = AppModel(files: LocalFiles(folder.appending(path: "app")), mac: Demo.mac, connect: { _ in link }, announce: { x, _ in self.told.append(x.body) })
        m.prefs.name = Demo.person; m.prefs.downloads = folder.appending(path: "Downloads/Hubvessa").path; m.prefs.localHost = Demo.host; m.prefs.account = "sam"; if demo { m.clock = { Demo.day }; m.demoReading = Demo.reading() }
        return m
    }
}
@MainActor final class ModelTests: ModelCase {
    func testSendingShowsTheStoredMessage() async throws {
        let m = try model(); await m.refresh(); XCTAssertTrue(m.online)
        let f = folder.appending(path: "note.md"); try Data("hello".utf8).write(to: f)
        m.typed = "  First message "; m.attach([f, f]); XCTAssertEqual(m.draft.files.count, 1); await m.deliver()
        XCTAssertNil(m.problem); XCTAssertEqual(m.typed, ""); XCTAssertEqual(m.shown.map(\.body), ["First message"]); XCTAssertEqual(m.shown[0].delivery, .stored); XCTAssertEqual(m.threadFiles.map(\.name), ["note.md"])
        try hub.markRead(by: .bot); await m.refresh(); XCTAssertEqual(m.shown[0].delivery, .read)
        try hub.add(message("Answer", .bot, to: m.shown[0].id)); await m.refresh(); XCTAssertEqual(m.shown.map(\.delivery), [.replied, .stored]); XCTAssertEqual(m.unread, 1)
    }
    func testMissingHubMachineKeepsTheTypedMessage() async throws {
        let m = try model(); link.on = false; await m.refresh(); XCTAssertEqual(m.link, .offline("\(HubNames.machine) is not answering at hub.example."))
        m.typed = "Please keep me"; await m.deliver()
        XCTAssertEqual(m.typed, ""); XCTAssertNil(m.problem); XCTAssertNil(m.sending); XCTAssertEqual(m.outbox.items.map(\.draft.text), ["Please keep me"]); XCTAssertEqual(m.shown.map(\.delivery), [.sent])
        let later = try model(); XCTAssertEqual(later.outbox.items.map(\.draft.text), ["Please keep me"], "it is still there after quitting")
        link.on = true; await later.refresh(); XCTAssertNil(later.problem); XCTAssertEqual(later.shown.map(\.body), ["Please keep me"]); XCTAssertEqual(try model().typed, "")
    }
    func testARetryAfterALostAnswerIsStoredOnce() async throws {
        let m = try model(); link.loseAnswer = true; m.typed = "Only once"; await m.deliver(); XCTAssertEqual(m.outbox.items.count, 1)
        link.loseAnswer = false; await m.refresh(); XCTAssertEqual(m.shown.map(\.body), ["Only once"])
        link.loseAnswer = true; m.typed = "Before"; await m.deliver(); link.loseAnswer = false; m.typed = "After the edit"; await m.deliver()
        XCTAssertEqual(m.shown.map(\.body), ["Only once", "Before", "After the edit"], "an edited retry is a new message, never lost")
    }
    func testAMissingAttachmentKeepsEverything() async throws {
        let m = try model(); m.typed = "With file"; m.attach([folder.appending(path: "gone.txt")]); await m.deliver()
        XCTAssertTrue(m.problem!.contains("no longer where it was")); XCTAssertEqual(m.typed, "With file"); XCTAssertEqual(m.draft.files.count, 1)
    }
    func testEachConversationKeepsItsOwnDraft() async throws {
        let m = try model(); await m.refresh(); m.typed = "for \(HubNames.bot)"; m.open("decisions"); XCTAssertEqual(m.typed, ""); m.typed = "a decision"; m.open(HubNames.key); XCTAssertEqual(m.typed, "for \(HubNames.bot)")
    }
    func testNewRepliesAreAnnouncedOnce() async throws {
        let m = try model(); try hub.add(message("old", .bot)); await m.refresh(); XCTAssertEqual(told, [])
        try hub.add(message("new", .bot)); await m.refresh(); await m.refresh(); XCTAssertEqual(told, ["new"])
        m.prefs.notify = false; try hub.add(message("quiet", .bot)); await m.refresh(); XCTAssertEqual(told, ["new"])
    }
    func testFiltersAndTheOtherTabsSayWhatTheyAre() async throws {
        let m = try model(demo: true); await m.refresh(); XCTAssertEqual(m.unread, 2)
        m.showing = .files; XCTAssertEqual(m.shown.count, 1); m.showing = .decisions; XCTAssertEqual(m.shown.count, 1)
        XCTAssertEqual(Tab.allCases.filter { !$0.works }, [], "every tab works from stage 4"); XCTAssertEqual(Tab.allCases.filter(\.reads), [.roadmap, .planning, .today, .history, .files, .telemetry, .view3D, .graph, .rules, .skills, .projects]); XCTAssertEqual(Tab.allCases.count, 14)
    }
    func testThemesAndTheirDefault() async throws {
        XCTAssertEqual(Preferences().look, .system); XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8)).look, .system); XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: Data("{\"look\":\"other\"}".utf8)).look, .system)
        XCTAssertEqual(Preferences.Look.allCases.map(\.title), ["System (default)", "Dark", "Light", "HUDdy", "HUDdy Slate"])
        let m = try model(); m.dark = true; XCTAssertEqual(m.palette, .dark); m.dark = false; XCTAssertEqual(m.palette, .light)
        for (look, theme) in [(Preferences.Look.dark, Palette.dark), (.light, .light), (.huddy, .huddy), (.slate, .slate)] { for d in [true, false] { m.dark = d; m.setLook(look); XCTAssertEqual(m.palette, theme) }; XCTAssertEqual(try model().prefs.look, look, "the choice is kept") }
        XCTAssertTrue(Palette.dark.native && Palette.light.native && !Palette.huddy.native && !Palette.slate.native)
    }
    func testDownloadAsksBeforeReplacing() async throws {
        let m = try model(demo: true); await m.refresh(); let a = m.threadFiles[0], f = Transfer.target(a, in: m.prefs.folder)
        await m.fetch(a, replace: false); XCTAssertEqual(try Checksum.of(file: f), a.sha256); XCTAssertTrue(m.said!.contains("SHA-256 checked"))
        try Data("mine".utf8).write(to: f); m.download(a); XCTAssertNotNil(m.dialog); XCTAssertEqual(try Data(contentsOf: f), Data("mine".utf8)); await m.fetch(a, replace: true); XCTAssertEqual(try Checksum.of(file: f), a.sha256)
        try Data("damaged".utf8).write(to: hub.path(a)); try FileManager.default.removeItem(at: f); await m.fetch(a, replace: false); XCTAssertTrue(m.problem!.contains("did not match")); XCTAssertFalse(FileManager.default.fileExists(atPath: f.path))
    }
    func testChangingTheAddressDropsTheOldMessages() async throws { let m = try model(demo: true); await m.refresh(); XCTAssertFalse(m.shown.isEmpty); m.setWay(.ssh); XCTAssertEqual(m.link, .looking); XCTAssertTrue(m.snap.messages.isEmpty) }
}
