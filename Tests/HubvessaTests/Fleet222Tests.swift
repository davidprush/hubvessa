import XCTest
@testable import HubvessaCore
@testable import HubvessaUI

final class Fleet222Tests: XCTestCase {
    var folder: URL!
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "hubvessa-222-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    func testAddressFallbackOrderAndAllFailError() async throws {
        let a = Address(host: "first.example.local", account: "hubuser", fallbacks: ["second.example.ts.net", "third.example.local"])
        XCTAssertEqual(a.hosts, ["first.example.local", "second.example.ts.net", "third.example.local"])
        let cmds = a.commands(keys: [])
        XCTAssertEqual(cmds.count, 3)
        XCTAssertEqual(cmds.compactMap(Address.host(of:)), ["first.example.local", "second.example.ts.net", "third.example.local"])

        let okScript = folder.appending(path: "ok-helper.sh")
        let replyLine = "{\"app\":\"\(Reply.name)\",\"protocolVersion\":\(Reply.version)}"
        let body = "#!/bin/sh\nwhile IFS= read -r _; do\n  echo '\(replyLine)'\ndone\n"
        try body.write(to: okScript, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: okScript.path)

        let fail1 = ["/bin/sh", "-c", "echo 'ssh: Could not resolve hostname first.example.local' >&2; exit 255", "--", "first.example.local", "serve"]
        let fail1Key = ["/bin/sh", "-c", "echo 'should-be-skipped' >&2; exit 255", "--", "first.example.local", "serve"]
        let ok2 = ["/bin/sh", "-c", "\"\(okScript.path)\"", "--", "second.example.ts.net", "serve"]
        let link = HubLink(commands: [fail1, fail1Key, ok2], place: "first.example.local")
        let reply = try await link.call(Request(.hello))
        XCTAssertEqual(reply.app, Reply.name)
        link.close()

        let fail2 = ["/bin/sh", "-c", "echo 'ssh: Could not resolve hostname second.example.ts.net' >&2; exit 255", "--", "second.example.ts.net", "serve"]
        let allFail = HubLink(commands: [fail1, fail2], place: "first.example.local")
        do {
            _ = try await allFail.call(Request(.hello))
            XCTFail("expected all addresses failing to throw")
        } catch let e as Unreachable {
            XCTAssertTrue(e.text.contains("first.example.local"), e.text)
            XCTAssertTrue(e.text.contains("second.example.ts.net"), e.text)
            XCTAssertTrue(e.text.contains("Tailscale"), e.text)
            XCTAssertTrue(e.text.contains("ProtonVPN"), e.text)
        }
    }

    func testAccountSelectionHostKeyAliasIdentityAndSshConfigRespect() throws {
        let plain = Address(host: "hub.local")
        let plainCmds = plain.commands(keys: [URL(fileURLWithPath: "/k/one")])
        XCTAssertEqual(plainCmds.count, 2)
        XCTAssertFalse(plainCmds[0].contains("-i"))
        XCTAssertFalse(plainCmds[0].contains("-l"))
        XCTAssertFalse(plainCmds[0].contains("HostKeyAlias="))
        XCTAssertFalse(plainCmds[0].contains("-F"))

        let custom = Address(host: "hub.local", account: "servicebot", fallbacks: ["hub.example.ts.net"], identity: "~/.ssh/custom_ed25519", hostKeyAlias: "oldhub.local")
        XCTAssertNil(custom.problem)
        let cmds = custom.commands(keys: [URL(fileURLWithPath: "/k/ignored")])
        XCTAssertEqual(cmds.count, 2)
        for cmd in cmds {
            XCTAssertTrue(cmd.contains("-l"))
            XCTAssertTrue(cmd.contains("servicebot"))
            XCTAssertTrue(cmd.contains("HostKeyAlias=oldhub.local"))
            XCTAssertTrue(cmd.contains("IdentitiesOnly=yes"))
            XCTAssertTrue(cmd.contains("-i"))
            XCTAssertTrue(cmd.contains((("~/.ssh/custom_ed25519") as NSString).expandingTildeInPath))
        }

        let term = try TerminalLaunch.remote(custom, key: nil, keys: [])
        XCTAssertTrue(term.arguments.contains("HostKeyAlias=oldhub.local"))
        XCTAssertTrue(term.arguments.contains("servicebot"))
        XCTAssertTrue(term.arguments.contains((("~/.ssh/custom_ed25519") as NSString).expandingTildeInPath))

        XCTAssertNotNil(Address(host: "hub.local", hostKeyAlias: "-oProxyCommand=x").problem)
        XCTAssertNotNil(Address(host: "hub.local", identity: "-bad").problem)
    }

    func testSymlinkedKeysDeduplicatedPreferringCurrentMacName() throws {
        let ssh = folder.appending(path: "ssh")
        try FileManager.default.createDirectory(at: ssh, withIntermediateDirectories: true)
        let oldKey = ssh.appending(path: "Owner-OldDesk-id_ed25519")
        try Data("priv".utf8).write(to: oldKey)
        try Data("pub".utf8).write(to: ssh.appending(path: "Owner-OldDesk-id_ed25519.pub"))
        let newKey = ssh.appending(path: "Owner-NewDesk-id_ed25519")
        try FileManager.default.createSymbolicLink(at: newKey, withDestinationURL: oldKey)
        try FileManager.default.createSymbolicLink(at: ssh.appending(path: "Owner-NewDesk-id_ed25519.pub"), withDestinationURL: ssh.appending(path: "Owner-OldDesk-id_ed25519.pub"))
        try Data("p".utf8).write(to: ssh.appending(path: "id_ed25519"))
        try Data("p".utf8).write(to: ssh.appending(path: "id_ed25519.pub"))

        let found = ThisMac.keys(in: ssh, mac: "NewDesk").map(\.lastPathComponent)
        XCTAssertEqual(found, ["Owner-NewDesk-id_ed25519", "id_ed25519"])
    }

    func testMachineRolesIndependentOfHubBuilderSelectionAndTelemetryListsAllNMachines() throws {
        let saved = HubNames.current
        defer { HubNames.current = saved }

        let machines = [
            MachineConfig(name: "DeskA", role: "desk · workstation", addresses: ["deska.local"], account: "owner"),
            MachineConfig(name: "DeskB", role: "desk · secondary", addresses: ["deskb.local"], account: "owner"),
            MachineConfig(name: "DeskC", role: "desk · primary builder", addresses: ["deskc.local"], account: "bot", builder: "primary"),
            MachineConfig(name: "DeskD", role: "desk · lab", addresses: ["deskd.local"], account: "owner"),
            MachineConfig(name: "BuilderFallback", role: "fallback builder", addresses: ["builder.example.ts.net"], account: "bot", builder: "fallback"),
        ]
        HubNames.current = HubProfile(
            machine: "HubHost",
            bot: "Strategist",
            key: "strategist",
            role: "hub · message store",
            addresses: ["hub.local", "hub.example.ts.net"],
            primaryBuilder: "DeskC",
            fallbackBuilder: "BuilderFallback",
            machines: machines
        )

        XCTAssertEqual(HubNames.current.builderTarget(preferPrimary: true)?.name, "DeskC")
        XCTAssertEqual(HubNames.current.builderTarget(preferPrimary: false)?.name, "BuilderFallback")

        var t = Telemetry(now: Reading.now())
        t.desks = ["DeskA", "DeskB", "DeskC", "DeskD", "BuilderFallback"]
        t.machines = machines
        t.primaryBuilder = "DeskC"
        t.fallbackBuilder = "BuilderFallback"

        let input = SceneInput(records: nil, telemetry: t, messages: [], thisMac: "DeskA")
        let fleet = SceneBuilder.fleet(input)
        XCTAssertEqual(fleet.first?.name, "HubHost")
        XCTAssertEqual(fleet.first?.role, "hub · message store")
        XCTAssertEqual(fleet.first(where: { $0.name == "DeskC" })?.role, "desk · primary builder")
        XCTAssertEqual(fleet.first(where: { $0.name == "BuilderFallback" })?.role, "fallback builder")

        let graph = GraphBuilder.build(input)
        XCTAssertEqual(graph.node("hub")?.note, "hub · message store")

        let shown = Fleet.otherMachines(t, thisMac: "DeskA", hub: "HubHost")
        XCTAssertEqual(shown.map { $0.name }, ["DeskB", "DeskC", "DeskD", "BuilderFallback"])
    }

    func testDecodingOlderProfilePreferencesSourcesAndTelemetryNeverFails() throws {
        let oldProfileJson = #"{"machine":"HubMachine","bot":"Strategist","key":"strategist"}"#
        let p = try JSONDecoder().decode(HubProfile.self, from: Data(oldProfileJson.utf8))
        XCTAssertEqual(p.machine, "HubMachine")
        XCTAssertTrue(p.addresses.isEmpty)
        XCTAssertTrue(p.machines.isEmpty)
        XCTAssertEqual(p.primaryBuilder, "")

        let oldPrefsJson = #"{"look":"system","way":"local","localHost":"hub.local","sshHost":"","account":"","helper":"~/Hubvessa/bin/hubvessactl","notify":true,"downloads":"","name":""}"#
        let prefs = try JSONDecoder().decode(Preferences.self, from: Data(oldPrefsJson.utf8))
        XCTAssertEqual(prefs.localHost, "hub.local")
        XCTAssertTrue(prefs.fallbacks.isEmpty)
        XCTAssertEqual(prefs.identity, "")
        XCTAssertEqual(prefs.hostKeyAlias, "")

        let oldSourcesJson = #"{"folders":[{"name":"app","path":"/tmp/app"}],"desks":["DeskA","DeskB"]}"#
        let src = try JSONDecoder().decode(Sources.self, from: Data(oldSourcesJson.utf8))
        XCTAssertEqual(src.desks, ["DeskA", "DeskB"])
        XCTAssertTrue(src.machines.isEmpty)

        let oldTelemetryJson = #"{"now":{"at":1,"cpu":0.1,"memory":0.2,"memoryTotal":16000000000,"swap":0,"swapTotal":1024},"jobs":[],"soaks":[],"swap":[],"desks":["DeskA"],"hasJobs":true}"#
        let tel = try JSONDecoder().decode(Telemetry.self, from: Data(oldTelemetryJson.utf8))
        XCTAssertEqual(tel.desks, ["DeskA"])
        XCTAssertTrue(tel.machines.isEmpty)
    }
}
