import XCTest
import Foundation
@testable import HubvessaCore
@testable import HubvessaUI

@MainActor final class PublicAgnostic223Tests: XCTestCase {
    var home: URL!
    var names: HubProfile!

    override func setUp() async throws {
        home = FileManager.default.temporaryDirectory.appending(path: "hubvessa-alex-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        names = HubNames.current
        HubNames.current = .usual
    }
    override func tearDown() async throws {
        HubNames.current = names
        if let home { try? FileManager.default.removeItem(at: home) }
    }

    /// Uses the same digest-based denylist as the release scanner.
    func findings(_ text: String) throws -> [String] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let scanner = root.appending(path: "scripts/check_public_agnostic.py")
        let input = home.appending(path: "text-\(UUID().uuidString).txt")
        try Data(text.utf8).write(to: input)
        defer { try? FileManager.default.removeItem(at: input) }
        let (status, output) = try run(URL(fileURLWithPath: "/usr/bin/python3"), [scanner.path, input.path], env: ["PATH": "/usr/bin:/bin"])
        let report = try XCTUnwrap(JSONSerialization.jsonObject(with: output) as? [String: Any])
        guard status == 0 || status == 1 else { throw HubError("The public-agnostic scanner failed.") }
        let found = report["findings"] as? [[String: Any]] ?? []
        return found.flatMap { $0["found"] as? [String] ?? [] }
    }
    func assertClean(_ text: String, _ where_: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let found = try findings(text)
        XCTAssertTrue(found.isEmpty, "\(where_) contains private or preset fleet information: \(Set(found).sorted())", file: file, line: line)
    }

    /// ASCII strings and UTF-16 strings, as both can occur in executables, plists and resources.
    func strings(_ data: Data) -> String {
        let bytes = [UInt8](data)
        var out = String(decoding: bytes.map { $0 >= 32 && $0 < 127 ? $0 : 10 }, as: UTF8.self)
        // Keep the whole byte stream as well, so UTF-8 text is also checked.
        out += "\n" + String(data: data, encoding: .utf8).orEmpty
        for start in 0...1 {
            var units: [UInt8] = []
            var i = start
            while i + 1 < bytes.count {
                if bytes[i] >= 32 && bytes[i] < 127 && bytes[i + 1] == 0 { units.append(bytes[i]) }
                else if !units.isEmpty && units.last != 10 { units.append(10) }
                i += 2
            }
            out += "\n" + String(decoding: units, as: UTF8.self)
        }
        return out
    }

    var products: URL {
        Bundle(for: PublicAgnostic223Tests.self).bundleURL.deletingLastPathComponent()
    }

    func run(_ exe: URL, _ args: [String], env: [String: String]) throws -> (Int32, Data) {
        let out = home.appending(path: "process-\(UUID().uuidString).out")
        FileManager.default.createFile(atPath: out.path, contents: nil)
        let handle = try FileHandle(forWritingTo: out)
        defer { try? handle.close() }
        let p = Process()
        p.executableURL = exe
        p.arguments = args
        p.environment = env
        p.currentDirectoryURL = home
        p.standardOutput = handle
        p.standardError = handle
        try p.run()
        let deadline = Date().addingTimeInterval(90)
        while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        if p.isRunning {
            p.terminate()
            p.waitUntilExit()
            throw HubError("\(exe.lastPathComponent) did not finish the first-run check.")
        }
        return (p.terminationStatus, try Data(contentsOf: out))
    }

    func testEmptyPublicBuildForAnotherUserShowsNoFleet() throws {
        let env = ProcessInfo.processInfo.environment
        let fm = FileManager.default
        let app: URL?
        let executable: URL
        let helper: URL
        if let path = env["HUBVESSA_PUBLIC_APP"], !path.isEmpty {
            let bundle = URL(fileURLWithPath: path, isDirectory: true)
            app = bundle
            executable = bundle.appending(path: "Contents/MacOS/Hubvessa")
            helper = bundle.appending(path: "Contents/Helpers/hubvessactl")
        } else {
            app = nil
            executable = products.appending(path: "Hubvessa")
            helper = products.appending(path: "hubvessactl")
        }
        XCTAssertTrue(fm.isExecutableFile(atPath: executable.path), "Missing public app at \(executable.path)")
        XCTAssertTrue(fm.isExecutableFile(atPath: helper.path), "Missing helper at \(helper.path)")
        if let app {
            XCTAssertFalse(fm.fileExists(atPath: app.appending(path: "Contents/Resources/profile.json").path), "The public app must not carry a personal profile.")
        }

        let userHome = home.appending(path: "alex", directoryHint: .isDirectory)
        try fm.createDirectory(at: userHome, withIntermediateDirectories: true)
        let child = [
            "HOME": userHome.path,
            "CFFIXED_USER_HOME": userHome.path,
            "USER": "alex",
            "LOGNAME": "alex",
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "TMPDIR": home.path,
            "HUBVESSA_HOME": userHome.appending(path: "Library/Application Support/Hubvessa").path,
            "HUBVESSA_STORE": userHome.appending(path: "Hubvessa/store").path,
            "HUBVESSA_CHECK_USER": "alex"
        ]
        XCTAssertFalse(fm.fileExists(atPath: userHome.appending(path: "Library/Application Support/Hubvessa/settings.json").path))
        let (status, output) = try run(executable, ["--first-run-check"], env: child)
        let text = String(decoding: output, as: UTF8.self)
        XCTAssertEqual(status, 0, text)
        let start = try XCTUnwrap(text.firstIndex(of: "{"), text)
        let report = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text[start...].utf8)) as? [String: Any])
        XCTAssertEqual(report["firstRun"] as? Bool, true)
        XCTAssertEqual(report["user"] as? String, "alex")
        XCTAssertEqual(report["account"] as? String, "alex")
        XCTAssertTrue((report["home"] as? String ?? "").hasPrefix(userHome.path))
        XCTAssertEqual(report["roles"] as? [String], ["hub", "build host", "desk client", "read-only monitor"])

        let views = try XCTUnwrap(report["views"] as? [String: String])
        XCTAssertTrue(views["first-run", default: ""].contains("Welcome to Hubvessa"), views["first-run"] ?? "")
        XCTAssertTrue(views["first-run", default: ""].contains("Add your own Macs"))
        XCTAssertTrue(views["first-run-machines", default: ""].contains("No Macs added yet"), views["first-run-machines"] ?? "")
        for section in AppModel.sections {
            XCTAssertFalse(views["settings-" + section, default: ""].isEmpty, "Settings, \(section), was not read")
        }
        for (name, content) in views { try assertClean(content, name) }
        let defaults = try XCTUnwrap(report["defaults"] as? [String: String])
        for (name, content) in defaults { try assertClean(content, "default " + name) }
        XCTAssertEqual(defaults["machines"], "[]")
        let profile = try JSONDecoder().decode(HubProfile.self, from: Data(try XCTUnwrap(defaults["profile"]).utf8))
        XCTAssertTrue(profile.machines.isEmpty)
        XCTAssertTrue(profile.addresses.isEmpty)
        XCTAssertEqual(profile.account, "")
        let saved = try XCTUnwrap(report["saved"] as? [String: String])
        XCTAssertNil(saved["settings.json"], "Inspecting the first run must not create settings.")

        let (helperStatus, helperHelp) = try run(helper, ["--help"], env: child)
        XCTAssertEqual(helperStatus, 0)
        try assertClean(String(decoding: helperHelp, as: UTF8.self), "helper help")

        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let targets: [URL]
        if let app { targets = [app] }
        else {
            targets = [executable, helper] + ["Resources", "LICENSES", "LICENSE", "NOTICE", "README.md", "OPEN-ANYWAY.md"].map { root.appending(path: $0) }
        }
        let scanner = root.appending(path: "scripts/check_public_agnostic.py")
        let (scanStatus, scanOutput) = try run(URL(fileURLWithPath: "/usr/bin/python3"), [scanner.path] + (app == nil ? ["--debug-source-root", root.path] : []) + targets.map(\.path), env: child)
        XCTAssertEqual(scanStatus, 0, String(decoding: scanOutput, as: UTF8.self))
        let scanReport = try XCTUnwrap(JSONSerialization.jsonObject(with: scanOutput) as? [String: Any])
        let scanned = Set((scanReport["scanned"] as? [String] ?? []).map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path })
        XCTAssertTrue(scanned.contains(executable.resolvingSymlinksInPath().path))
        XCTAssertTrue(scanned.contains(helper.resolvingSymlinksInPath().path))

        // The scanner itself must recognize private identifiers.
        XCTAssertFalse(try findings("air" + "client.local").isEmpty)
        XCTAssertFalse(try findings(strings(Data("Bot".utf8) + Data("Miner".utf8))).isEmpty)
        XCTAssertFalse(try findings(strings(try XCTUnwrap(("Alpha" + "Pro").data(using: .utf16LittleEndian)))).isEmpty)
    }

    func testAnotherUserAddsTwoMacsWithRolesAndOrderedFallback() async throws {
        let ssh = home.appending(path: ".ssh")
        try FileManager.default.createDirectory(at: ssh, withIntermediateDirectories: true)
        let key = ssh.appending(path: "id_ed25519")
        try Data().write(to: key)
        try Data().write(to: ssh.appending(path: "id_ed25519.pub"))
        XCTAssertEqual(ThisMac.keys(in: ssh, mac: "alex-Mac").map { $0.resolvingSymlinksInPath().path }, [key.resolvingSymlinksInPath().path])

        let files = LocalFiles(home.appending(path: "Library/Application Support/Hubvessa"))
        let recorder = AgnosticConnections()
        let log = home.appending(path: "attempts.txt")
        let reply = "{\"app\":\"\(Reply.name)\",\"protocolVersion\":\(Reply.version)}"
        let first = "home-hub.example.ts.net", second = "home-hub.local", third = "home-hub-backup.local"

        let m = AppModel(files: files, mac: "alex-Mac", connect: { a in
            recorder.add(a)
            guard !a.hosts.isEmpty else { return AgnosticOffline() }
            var commands: [[String]] = []
            for host in a.hosts {
                if host == second {
                    let script = "echo \"$1\" >> \"$2\"; while IFS= read -r _; do echo '\(reply)'; done"
                    commands.append(["/bin/sh", "-c", script, "check", host, log.path, "--", host, "serve"])
                } else {
                    let script = "echo \"$1\" >> \"$2\"; echo 'ssh: connect: Connection refused' >&2; exit 255"
                    commands.append(["/bin/sh", "-c", script, "check", host, log.path, "--", host, "serve"])
                }
            }
            return HubLink(commands: commands, place: a.host)
        }, profile: .usual)
        defer { m.finish() }
        m.greet()
        XCTAssertEqual(m.welcome, .choose)
        XCTAssertTrue(m.machineSetup.machines.isEmpty)
        XCTAssertTrue(HubNames.current.machines.isEmpty)
        XCTAssertTrue(m.prefs.address.hosts.isEmpty)

        try m.saveMachine(MachineConfig(name: "Home Hub", role: MachineRole.hub.rawValue,
                                        addresses: [first, second, third], account: "alex"))
        try m.saveMachine(MachineConfig(name: "Second Mac", role: MachineRole.buildHost.rawValue,
                                        addresses: ["second.local", "second.example.ts.net"], account: "alex-build"))
        XCTAssertEqual(m.machineSetup.machines.map(\.role), ["hub", "build host"])
        XCTAssertEqual(m.prefs.address.host, first)
        XCTAssertEqual(m.prefs.address.fallbacks, [second, third])
        XCTAssertEqual(m.prefs.address.account, "alex")

        let commands = m.prefs.address.commands(keys: ThisMac.keys(in: ssh, mac: "alex-Mac"))
        var order: [String] = []
        for c in commands {
            if let h = Address.host(of: c), order.last != h { order.append(h) }
            let i = try XCTUnwrap(c.firstIndex(of: "-l"))
            XCTAssertEqual(c[i + 1], "alex")
        }
        XCTAssertEqual(order, [first, second, third])

        let answer = try await m.hub.call(Request(.hello))
        XCTAssertEqual(answer.app, Reply.name)
        let attempts = try String(contentsOf: log, encoding: .utf8).split(separator: "\n").map(String.init)
        XCTAssertEqual(Array(attempts.prefix(2)), [first, second])
        XCTAssertFalse(attempts.contains(third), "The third address is not needed once the second answers")

        let restored = AppModel(files: files, mac: "alex-Mac", connect: { _ in AgnosticOffline() }, profile: .usual)
        defer { restored.finish() }
        restored.greet()
        XCTAssertNil(restored.welcome)
        XCTAssertEqual(restored.machineSetup.machines, m.machineSetup.machines)
        XCTAssertEqual(restored.prefs.address, m.prefs.address)
        XCTAssertEqual(HubNames.current.primaryBuilder, "Second Mac")

        let terminal = try restored.terminalLaunch(TerminalInfo(id: TerminalInfo.ID("second"), kind: .remote, host: "Second Mac", account: ""))
        XCTAssertEqual(terminal.arguments.last, "second.local")
        let accountIndex = try XCTUnwrap(terminal.arguments.firstIndex(of: "-l"))
        XCTAssertEqual(terminal.arguments[accountIndex + 1], "alex-build")

        // A hub's reply does not remove the Macs this person added.
        var reported = Reply()
        reported.names = HubProfile(machine: "Home Hub", bot: "Strategist", key: "strategist")
        let merged = restored.machineSetup.apply(to: reported.names!)
        XCTAssertEqual(merged.machines.map(\.name), ["Home Hub", "Second Mac"])

        try restored.saveMachine(MachineConfig(name: "OtherHub", role: MachineRole.hub.rawValue, addresses: [], account: "alex-other"))
        XCTAssertEqual(restored.prefs.address.host, first, "Adding another hub keeps the current connection")
        try restored.connectMachine("OtherHub")
        XCTAssertEqual(restored.prefs.address.hosts, ["OtherHub"], "A Mac can be added by its name alone")
        XCTAssertEqual(restored.prefs.address.account, "alex-other", "Each hub keeps its own account")

        try restored.saveMachine(MachineConfig(name: "Desk", role: MachineRole.deskClient.rawValue, addresses: ["desk.local"]))
        XCTAssertFalse(restored.access.monitoring)
        try restored.saveMachine(MachineConfig(name: "alex-Mac", role: MachineRole.readOnlyMonitor.rawValue), here: true)
        XCTAssertTrue(restored.access.monitoring)
        do {
            _ = try await restored.hub.call(Request(.send))
            XCTFail("A read-only monitor must not send")
        } catch let e as HubError {
            XCTAssertTrue(e.text.contains("read-only monitor"))
        }

        XCTAssertThrowsError(try restored.saveMachine(MachineConfig(name: "desk", role: MachineRole.deskClient.rawValue)))
        XCTAssertThrowsError(try restored.saveMachine(MachineConfig(name: "Bad", role: MachineRole.hub.rawValue, addresses: ["-oProxyCommand=x"])))

        for item in restored.machineSetup.machines { try restored.removeMachine(item.name) }
        XCTAssertTrue(restored.machineSetup.machines.isEmpty)
        XCTAssertTrue(restored.prefs.address.hosts.isEmpty)
        XCTAssertFalse(restored.access.monitoring)
        XCTAssertTrue(files.load(MachineSetup.file, MachineSetup()).machines.isEmpty)
    }
}

private extension Optional where Wrapped == String {
    var orEmpty: String { self ?? "" }
}
private struct AgnosticOffline: Hub {
    func call(_ q: Request) async throws -> Reply { throw Unreachable("offline") }
}
private final class AgnosticConnections: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [Address] = []
    func add(_ a: Address) { lock.withLock { all.append(a) } }
}
