// The link: the real helper as a separate process, a real ssh login on this Mac only, and what is said when HubMachine is missing.
import XCTest
@testable import HubvessaCore

final class LinkTests: Scratch {
    var helper: String { Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appending(path: "hubvessactl").path }
    /// A stand-in for the helper on HubMachine that keeps its store in this test's folder.
    func wrapper(_ name: String = "my helper's copy") throws -> URL {
        let w = folder.appending(path: name)
        try "#!/bin/sh\n\(ProcessInfo.processInfo.environment["HUBVESSA_PROFILE"].map { "export HUBVESSA_PROFILE='\($0)'\n" } ?? "")HUBVESSA_STORE='\(folder.path)/hub' exec '\(helper)' \"$@\"\n".write(to: w, atomically: true, encoding: .utf8); try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: w.path)
        return w
    }
    func unreachable(_ text: String, _ l: HubLink, line: UInt = #line) async { do { _ = try await l.call(Request(.sync)); XCTFail("should not connect", line: line) } catch { XCTAssertTrue(error is Unreachable, line: line); XCTAssertTrue(error.localizedDescription.contains(text), error.localizedDescription, line: line) } }
    func roundTrip(_ l: HubLink) async throws {
        let f = folder.appending(path: "photo.bin"), d = Data((0..<1_700_000).map { UInt8(truncatingIfNeeded: $0 &* 7 &+ $0 >> 9) }); try d.write(to: f)
        let a = try await Transfer.send(f, id: UUID().uuidString, over: l); XCTAssertEqual(a.sha256, Checksum.of(d))
        var q = Request(.send); q.message = message("With a file\nand two lines", files: [a]); let kept = try await l.call(q).message; XCTAssertEqual(kept?.delivery, .stored)
        q = Request(.sync); q.thread = HubNames.key; let r = try await l.call(q); XCTAssertEqual(r.snapshot?.messages.map(\.id), [kept!.id])
        q.rev = r.rev; let same = try await l.call(q); XCTAssertNil(same.snapshot, "nothing is sent when nothing changed")
        let out = folder.appending(path: "down"), u = try await Transfer.fetch(a, into: out, over: l); XCTAssertEqual(try Checksum.of(file: u), a.sha256)
        do { try await Transfer.fetch(a, into: out, over: l); XCTFail("must not replace unasked") } catch { XCTAssertTrue(error.localizedDescription.contains("already")) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path), ["photo.bin"])
    }
    func testTheHelperAsAProcess() async throws {
        let l = HubLink(commands: [[try wrapper().path, "serve"]], place: "here"); try await roundTrip(l)
        var q = Request(.send); q.message = message(" "); do { _ = try await l.call(q); XCTFail() } catch { XCTAssertTrue(error is HubError, "a refusal is not a lost connection") }
        l.close(); let r = try await l.call(Request(.hello)); XCTAssertEqual(r.app, "hubvessa", "it connects again after closing")
    }
    func testALateAnswerDoesNotHang() async throws { let t = Date(); await unreachable("in time", HubLink(commands: [["/bin/sleep", "30"]], place: "here", patience: 0.5)); XCTAssertLessThan(Date().timeIntervalSince(t), 5) }
    func testAHelperThatDiesIsStartedAgain() async throws {
        let once = folder.appending(path: "died"), w = try wrapper(), l = HubLink(commands: [["/bin/sh", "-c", "if [ -e '\(once.path)' ]; then exec \"$0\" serve; fi; touch '\(once.path)'; head -n 1 >/dev/null; echo '{\"app\":\"hubvessa\",\"protocolVersion\":1}'", w.path]], place: "here")
        await unreachable("closed", l); let r = try await l.call(Request(.sync)); XCTAssertNotNil(r.snapshot)
    }
    func testMissingHubMachineIsExplained() async throws {
        await unreachable("not set", HubLink(Address(), keys: []))
        await unreachable("can't be found", HubLink(Address(host: "no-such-mac.invalid"), keys: [], extra: ["-F", "none"]))
        await unreachable("not answering", HubLink(Address(host: "127.0.0.1", port: 1), keys: [], extra: ["-F", "none"]))
        for (said, means) in [("Permission denied (publickey).", "did not accept"), ("Host key verification failed.", "fingerprint"), ("REMOTE HOST IDENTIFICATION HAS CHANGED!", "has changed"), ("zsh:1: no such file or directory: x", "not set up there"), ("hubvessactl: The store broke.", "The store broke.")] { XCTAssertTrue(HubLink.explain(said, "hub.example").contains(means), said) }
    }
    func testAddressesCannotBecomeOptions() {
        for h in ["-oProxyCommand=x", "a b", "a;b", "$(x)", "me@mac"] { XCTAssertNotNil(Address(host: h).problem, h) }
        XCTAssertNotNil(Address(host: "mac", account: "-x").problem); XCTAssertNil(Address(host: "hub-1.local", account: "sam").problem)
        let c = Address(host: "hub.example", account: "sam", helper: "~/a b/ctl").commands(keys: [URL(fileURLWithPath: "/k/one")])
        XCTAssertEqual(c.count, 2); XCTAssertEqual(c[1].suffix(3), ["--", "hub.example", "\"$HOME\"/'a b/ctl' serve"]); XCTAssertTrue(c.allSatisfy { $0.contains("BatchMode=yes") })
    }
    func testFindsThisMacsOwnKey() throws {
        let f = folder.appending(path: "ssh"); try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        for n in ["id_rsa", "id_ed25519", "Demo-Studio-key", "other"] { for e in ["", ".pub"] { try Data().write(to: f.appending(path: n + e)) } }
        try Data().write(to: f.appending(path: "lonely.pub")); try Data().write(to: f.appending(path: "config"))
        XCTAssertEqual(ThisMac.keys(in: f, mac: "demo-studio").map(\.lastPathComponent), ["Demo-Studio-key", "id_ed25519", "id_rsa", "other"]); XCTAssertEqual(ThisMac.keys(in: f.appending(path: "none")), []); XCTAssertFalse(ThisMac.name.isEmpty)
    }
    /// A throwaway ssh server for this test, on this Mac only, with its own keys. The first key it accepts runs a different command, as a restricted key would.
    func testARealSSHLoginAndTheRightKey() async throws {
        func run(_ a: String...) throws { let p = Process(); p.executableURL = URL(fileURLWithPath: a[0]); p.arguments = Array(a.dropFirst()); p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; try p.run(); p.waitUntilExit(); XCTAssertEqual(p.terminationStatus, 0) }
        let k = folder.path; for n in ["host", "a-restricted", "b-own"] { try run("/usr/bin/ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", "\(k)/\(n)") }
        func pub(_ n: String) throws -> String { try String(contentsOfFile: "\(k)/\(n).pub", encoding: .utf8) }
        try ("restrict,command=\"/bin/echo ready\" " + pub("a-restricted") + pub("b-own")).write(toFile: "\(k)/allowed", atomically: true, encoding: .utf8)
        let port = Int.random(in: 42000..<60000)
        try "Port \(port)\nListenAddress 127.0.0.1\nHostKey \(k)/host\nAuthorizedKeysFile \(k)/allowed\nPidFile none\nStrictModes no\nUsePAM no\nPasswordAuthentication no\nKbdInteractiveAuthentication no\n".write(toFile: "\(k)/config", atomically: true, encoding: .utf8)
        try "[127.0.0.1]:\(port) \(pub("host"))".write(toFile: "\(k)/known", atomically: true, encoding: .utf8)
        let d = Process(); d.executableURL = URL(fileURLWithPath: "/usr/sbin/sshd"); d.arguments = ["-D", "-e", "-f", "\(k)/config"]; d.standardError = FileHandle.nullDevice; try d.run(); defer { d.terminate(); d.waitUntilExit() }
        try await Task.sleep(for: .milliseconds(700)); try XCTSkipUnless(d.isRunning, "this Mac does not allow a private ssh server")
        let a = Address(host: "127.0.0.1", account: NSUserName(), helper: try wrapper().path, port: port), extra = ["-F", "none", "-o", "UserKnownHostsFile=\(k)/known", "-o", "IdentityAgent=none"]
        try await roundTrip(HubLink(a, keys: ["a-restricted", "b-own"].map { URL(fileURLWithPath: "\(k)/\($0)") }, extra: extra))
        await unreachable("did not accept", HubLink(a, keys: [URL(fileURLWithPath: "\(k)/host")], extra: extra))
        var gone = a; gone.helper = "~/no-such-folder/hubvessactl"; await unreachable("not set up there", HubLink(gone, keys: [URL(fileURLWithPath: "\(k)/b-own")], extra: extra))
        await unreachable("fingerprint", HubLink(a, keys: [URL(fileURLWithPath: "\(k)/b-own")], extra: ["-F", "none", "-o", "UserKnownHostsFile=/dev/null", "-o", "IdentityAgent=none"]))
    }
}
