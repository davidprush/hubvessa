// 2.0.0: Build your hub on this Mac, pressed in the app with the real helper, up to the first message. Set HUBVESSA_FIRST_DAY to a helper to run it.
import XCTest
@testable import HubvessaCore
@testable import HubvessaUI

@MainActor final class AppFirstDayTests: Scratch {
    /// Set HUBVESSA_EARLIER to a helper from before 2.0.0: messages work as they did, and the new pages wait for an update.
    func testAnEarlierHelperStillServes() async throws {
        guard let h = ProcessInfo.processInfo.environment["HUBVESSA_EARLIER"] else { throw XCTSkip("Set HUBVESSA_EARLIER to an earlier helper to run this.") }
        let link = HubLink(commands: [["/usr/bin/env", "HUBVESSA_STORE=\(folder.path)/store", h, "serve"]], place: "this Mac"); defer { link.close() }
        let m = AppModel(files: LocalFiles(folder.appending(path: "app")), mac: "Desk", connect: { _ in link }); await m.refresh(); XCTAssertTrue(m.online); XCTAssertFalse(m.hubIsNew); XCTAssertNil(m.roster)
        m.typed = "To the earlier hub"; m.send(); for _ in 0..<80 where m.snap.messages.isEmpty { try await Task.sleep(for: .milliseconds(50)) }; XCTAssertEqual(m.snap.messages.last?.body, "To the earlier hub"); await m.loadBots(); await m.loadBoard(); XCTAssertNil(m.hubTask.problem); XCTAssertNil(m.projectPick.problem); XCTAssertNil(m.board)
        for t in HubvessaUI.Tab.allCases { m.tab = t; await m.lookAtHub(now: true) }; XCTAssertTrue(m.online)
    }
    func testBuildingAHubFromTheFirstRunSheet() async throws {
        guard let h = ProcessInfo.processInfo.environment["HUBVESSA_FIRST_DAY"] else { throw XCTSkip("Set HUBVESSA_FIRST_DAY to a helper to run this.") }
        let top = folder.appending(path: "Hubvessa"), names = HubNames.current, keys = ["HUBVESSA_STORE": top.appending(path: "store").path, "HUBVESSA_AGENTS": folder.appending(path: "agents").path, "HUBVESSA_SSH": folder.appending(path: "ssh").path, "HUBVESSA_HELPER": h]
        for (k, v) in keys { setenv(k, v, 1) }; defer { let s = HubServices(top); s.stop(.connector); s.stop(.wake); for k in keys.keys { unsetenv(k) }; HubNames.current = names }
        // The hub in use on this Mac must stay out of reach before anything is built.
        let seen = try await HubShell(.onThisMac()).run("echo $HUBVESSA_STORE"); guard seen == keys["HUBVESSA_STORE"] else { return XCTFail("the folder of this check is not used") }
        let m = AppModel(files: LocalFiles(folder.appending(path: "app")), mac: "Desk"); m.greet(); XCTAssertEqual(m.welcome, .choose, "someone new is asked where the hub is")
        let ok = await m.buildHub(at: AppModel.info(here: true, host: "", account: "", helper: top.appending(path: "bin/hubvessactl").path, name: "Desk"), machine: "Desk Hub", coordinator: "Atlas"); XCTAssertTrue(ok, m.hubTask.problem ?? ""); XCTAssertEqual(m.hubTask.steps.filter { !$0.ok }.map(\.proof), [])
        XCTAssertTrue(m.online); XCTAssertTrue(m.hubIsNew); XCTAssertEqual(HubNames.machine, "Desk Hub"); XCTAssertEqual(HubNames.bot, "Atlas"); XCTAssertEqual(m.roster?.coordinator?.name, "Atlas"); XCTAssertEqual(m.botInfo?.card?.shell, false); m.leaveWelcome()
        m.typed = "Hello Atlas"; m.send(); for _ in 0..<80 where m.snap.messages.isEmpty { try await Task.sleep(for: .milliseconds(50)) }; XCTAssertEqual(m.snap.messages.last?.body, "Hello Atlas"); XCTAssertEqual(try MessageStore(top.appending(path: "store")).unread(for: .bot).count, 1)
        let r = try HubShell.start(now: [top.appending(path: "bin/hubvessactl").path, "reply", XCTUnwrap(m.snap.messages.last?.id), "Hello"]); XCTAssertEqual(r.code, 0, r.err); await m.refresh(); XCTAssertEqual(m.snap.messages.last?.body, "Hello"); XCTAssertEqual(m.snap.messages.last?.name, "Atlas"); m.finish()
        let again = AppModel(files: LocalFiles(folder.appending(path: "app")), mac: "Desk"); again.greet(); XCTAssertNil(again.welcome)
    }
}
