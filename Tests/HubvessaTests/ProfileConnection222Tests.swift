import XCTest
import Foundation
@testable import HubvessaCore
@testable import HubvessaUI

final class ProfileConnection222Tests: XCTestCase {
    var folder: URL!
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "hubvessa-profile-222-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private struct Offline: Hub { func call(_ q: Request) async throws -> Reply { throw Unreachable("offline") } }
    private final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Address] = []
        func add(_ a: Address) { lock.withLock { values.append(a) } }
        var all: [Address] { lock.withLock { values } }
    }
    private func profile() -> HubProfile {
        var p = HubProfile(machine: "NewHub", bot: "Strategist", key: "strategist",
            addresses: ["hub.local", "hub.example.ts.net"], account: "servicebot",
            identity: "~/.ssh/custom_ed25519", hostKeyAlias: "trusted-hub.local",
            primaryBuilder: "NewHub", fallbackBuilder: "OldHub",
            machines: [
                MachineConfig(name: "NewHub", role: "hub · primary builder", addresses: ["hub.local", "hub.example.ts.net"], account: "servicebot", hostKeyAlias: "trusted-hub.local"),
                MachineConfig(name: "OldHub", role: "fallback builder", addresses: ["builder.example.ts.net"], account: "owner", hostKeyAlias: "trusted-builder.local")
            ])
        p.previousHubAddresses = ["oldhub.local", "oldhub.example.ts.net"]
        p.previousHubs = ["OldHub"]
        return p
    }

    @MainActor func testProfileSuppliesDefaultConnectionToTheApp() throws {
        let saved = HubNames.current
        defer { HubNames.current = saved }
        let p = profile(); HubNames.current = p
        let seen = Seen()
        let m = AppModel(files: LocalFiles(folder.appending(path: "fresh")), mac: "Desk", connect: { seen.add($0); return Offline() }, profile: p)
        let a = try XCTUnwrap(seen.all.first)
        XCTAssertEqual(a.hosts, ["hub.local", "hub.example.ts.net"])
        XCTAssertEqual(a.account, "servicebot")
        XCTAssertEqual(a.hostKeyAlias, "trusted-hub.local")
        XCTAssertEqual(a.identity, "~/.ssh/custom_ed25519")
        XCTAssertEqual(m.place.address, a)
        for c in a.commands(keys: []) {
            XCTAssertTrue(c.contains("HostKeyAlias=trusted-hub.local"))
            XCTAssertEqual(c[c.firstIndex(of: "-l")! + 1], "servicebot")
        }
        m.greet()
        XCTAssertNil(m.welcome)

        var chosen = m.prefs
        chosen.account = "owner"
        XCTAssertEqual(chosen.applying(p, thisMac: "Desk").address.account, "owner")
        chosen.account = ""
        XCTAssertEqual(chosen.applying(p, thisMac: "Desk").address.account, "")

        let generic = Preferences()
        XCTAssertEqual(generic.applying(.usual, thisMac: "Desk"), generic)
    }

    @MainActor func testSavedPreviousHubMovesOnceAndKeepsABackup() throws {
        let saved = HubNames.current
        defer { HubNames.current = saved }
        let p = profile(); HubNames.current = p
        let files = LocalFiles(folder.appending(path: "existing"))
        var old = Preferences()
        old.way = .local; old.localHost = "OLDHUB.local"; old.account = "owner"; old.look = .dark; old.name = "Reader"
        try files.save("settings.json", old)
        let original = try Data(contentsOf: files.folder.appending(path: "settings.json"))

        let m = AppModel(files: files, mac: "Desk", connect: { _ in Offline() }, profile: p)
        XCTAssertEqual(m.prefs.address.host, "hub.local")
        XCTAssertEqual(m.prefs.address.fallbacks, ["hub.example.ts.net"])
        XCTAssertEqual(m.prefs.account, "servicebot")
        XCTAssertEqual(m.prefs.look, .dark)
        XCTAssertEqual(m.prefs.name, "Reader")
        XCTAssertEqual(try Data(contentsOf: files.folder.appending(path: "settings-before-2.2.2-connection.json")), original)

        var later = files.load("settings.json", Preferences())
        later.way = .ssh; later.sshHost = "oldhub.example.ts.net"
        later.account = "owner"
        try files.save("settings.json", later)
        let again = AppModel(files: files, mac: "Desk", connect: { _ in Offline() }, profile: p)
        XCTAssertEqual(again.prefs, later)

        var custom = Preferences(); custom.way = .ssh; custom.sshHost = "custom.example"
        XCTAssertEqual(custom.applying(p, thisMac: "Desk").address, custom.address)
        var local = Preferences(); local.way = .mac
        XCTAssertEqual(local.applying(p, thisMac: "Desk").way, .mac)
        XCTAssertEqual(local.applying(p, thisMac: "OldHub").address.host, "hub.local")

        var current = Preferences(); current.way = .local; current.localHost = "hub.local"
        let filled = current.applying(p, thisMac: "Desk")
        XCTAssertEqual(filled.fallbacks, ["hub.example.ts.net"])
        XCTAssertEqual(filled.hostKeyAlias, "trusted-hub.local")
        current.account = "owner"
        XCTAssertEqual(current.applying(p, thisMac: "Desk").account, "owner")
    }

    func testOlderHelperNamesTelemetryAndRecordsKeepTheFleetAndRecords() throws {
        let p = profile()
        let old = try JSONDecoder().decode(HubProfile.self, from: Data(#"{"machine":"NewHub","bot":"Strategist","key":"strategist"}"#.utf8))
        XCTAssertTrue(old.previousHubAddresses.isEmpty)
        XCTAssertTrue(old.previousHubs.isEmpty)
        let merged = old.retainingFleet(from: p)
        XCTAssertEqual(merged.machines, p.machines)
        XCTAssertEqual(merged.primaryBuilder, "NewHub")
        XCTAssertEqual(merged.hubConnection?.account, "servicebot")

        let json = #"{"names":{"machine":"NewHub","bot":"Strategist","key":"strategist"},"records":{"roadmaps":[],"history":[]}}"#
        let reply = try JSONDecoder().decode(Reply.self, from: Data(json.utf8))
        XCTAssertNotNil(reply.records)
        XCTAssertEqual(reply.names?.machine, "NewHub")

        let move = try JSONDecoder().decode(HubPlaceInfo.self, from: Data(#"{"way":"local","host":"hub.local","account":"owner","helper":"~/Hubvessa/bin/hubvessactl","name":"NewHub"}"#.utf8))
        XCTAssertEqual(move.host, "hub.local")
    }

    @MainActor func testAnotherTerminalMachineUsesItsOwnHostKeyAlias() throws {
        let saved = HubNames.current
        defer { HubNames.current = saved }
        let p = profile(); HubNames.current = p
        let m = AppModel(files: LocalFiles(folder.appending(path: "terminal")), mac: "Desk", connect: { _ in Offline() }, profile: p)
        let own = try m.terminalLaunch(.remote)
        XCTAssertTrue(own.arguments.contains("HostKeyAlias=trusted-hub.local"))
        let other = try m.terminalLaunch(TerminalInfo(id: TerminalInfo.ID("other"), kind: .remote, host: "builder.example.ts.net", account: "owner"))
        XCTAssertEqual(other.arguments.last, "builder.example.ts.net")
        XCTAssertTrue(other.arguments.contains("HostKeyAlias=trusted-builder.local"))
        XCTAssertFalse(other.arguments.contains("HostKeyAlias=trusted-hub.local"))
        let unknown = try m.terminalLaunch(TerminalInfo(id: TerminalInfo.ID("unknown"), kind: .remote, host: "unknown.example", account: ""))
        XCTAssertFalse(unknown.arguments.contains(where: { $0.hasPrefix("HostKeyAlias=") }))
    }
}
