import XCTest
@testable import HubvessaCore
@testable import HubvessaUI

final class Release223Tests: XCTestCase {
    var folder: URL!
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "hubvessa-223-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    func testHelperStandingOlderSameAndNewer() {
        XCTAssertEqual(HelperUpdate.standing(hub: "2.1.0", bundled: "2.2.3"), .older)
        XCTAssertEqual(HelperUpdate.standing(hub: "2.2.3", bundled: "2.2.3"), .same)
        XCTAssertEqual(HelperUpdate.standing(hub: "2.3.0", bundled: "2.2.3"), .newer)
        XCTAssertEqual(HelperUpdate.standing(hub: nil, bundled: "2.2.3"), .older)
        XCTAssertEqual(HelperUpdate.standing(hub: "2.2.10", bundled: "2.2.3"), .newer)
    }

    @MainActor func testOlderHelperUpdateFailureShowsTheSettingsNotice() async throws {
        let m = AppModel(files: LocalFiles(folder.appending(path: "app")), mac: "Desk", connect: { _ in Offline223() })
        m.link = .online
        m.helperVersion = "2.1.0"
        m.helperUpdater = { throw HubError("the hub refused the new helper") }
        await m.considerHelperUpdate()
        let note = try XCTUnwrap(m.helperNotice)
        XCTAssertTrue(note.contains("2.1.0"), note)
        XCTAssertTrue(note.contains(HelperVersion.current), note)
        XCTAssertTrue(note.contains("could not be updated"), note)
        XCTAssertTrue(note.contains("the hub refused the new helper"), note)

        m.helperUpdateAttempted = false
        m.helperVersion = "2.1.0"
        m.helperUpdater = { HelperVersion.current }
        await m.considerHelperUpdate()
        XCTAssertNil(m.helperNotice)
        XCTAssertEqual(m.helperVersion, HelperVersion.current)

        m.helperUpdateAttempted = false
        m.helperVersion = HelperVersion.current
        var called = false
        m.helperUpdater = { called = true; return HelperVersion.current }
        await m.considerHelperUpdate()
        XCTAssertFalse(called)
        XCTAssertNil(m.helperNotice)

        m.helperVersion = "9.0.0"
        await m.considerHelperUpdate()
        XCTAssertFalse(called)
        XCTAssertNil(m.helperNotice)
    }

    func testConnectionErrorsNameTheAccountAndHost() {
        let denied = HubLink.explain("hubuser@hub.local: Permission denied (publickey).", "hub.local", login: "hubuser@hub.local")
        XCTAssertTrue(denied.contains("hubuser@hub.local"), denied)
        let missing = HubLink.explain("ssh: Could not resolve hostname hub.local", "hub.local", login: "hubuser@hub.local")
        XCTAssertTrue(missing.contains("hubuser@hub.local"), missing)
        let refused = HubLink.explain("ssh: connect to host hub.local port 22: Connection refused", "hub.local", login: "hubuser@hub.local")
        XCTAssertTrue(refused.contains("hubuser@hub.local"), refused)
        XCTAssertEqual(HubLink.tried("hubuser@hub.local", "hub.local"), "hubuser@hub.local")
    }

    func testPreflightPassesAndNamesAMissingDeskKey() throws {
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "scripts/preflight_desk_keys.zsh")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: script.path), script.path)
        let config = folder.appending(path: "profile.json")
        let auth = folder.appending(path: "authorized_keys")
        let one = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDeskOneKeyMaterial000000000001 desk-one"
        let two = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDeskTwoKeyMaterial000000000002 desk-two"
        let body: [String: Any] = ["deskKeys": [["name": "Desk One", "key": one], ["name": "Desk Two", "key": two]]]
        try JSONSerialization.data(withJSONObject: body).write(to: config)
        try (one + "\n" + two + "\n").write(to: auth, atomically: true, encoding: .utf8)
        let pass = try run(script.path, [config.path, auth.path])
        XCTAssertEqual(pass.0, 0, pass.1)
        XCTAssertTrue(pass.1.contains("All 2 desk keys are authorized."), pass.1)

        try (one + "\n").write(to: auth, atomically: true, encoding: .utf8)
        let fail = try run(script.path, [config.path, auth.path])
        XCTAssertNotEqual(fail.0, 0, fail.1)
        XCTAssertTrue(fail.1.contains("Desk Two"), fail.1)
        XCTAssertFalse(fail.1.contains("Desk One"), fail.1)
    }

    func run(_ exe: String, _ args: [String]) throws -> (Int32, String) {
        let p = Process(), o = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = [exe] + args
        p.standardOutput = o; p.standardError = o
        try p.run()
        let d = o.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: d, as: UTF8.self))
    }
}

private struct Offline223: Hub { func call(_ q: Request) async throws -> Reply { throw Unreachable("offline") } }
