// 1.1.0: the terminal's screen, its keys, pastes that never run by themselves, real shells, both sessions, and the way there from a code card.
import XCTest
import SwiftUI
@testable import HubvessaCore
@testable import HubvessaUI

final class TerminalScreenTests: XCTestCase {
    func screen(_ c: Int = 20, _ r: Int = 5, _ s: String = "") -> TerminalScreen { let t = TerminalScreen(columns: c, rows: r, limit: 100); t.feed(s); return t }

    func testTextWrapsScrollsAndIsJoinedAgain() {
        let s = screen(10, 3, "one\r\ntwo\r\nabcdefghijKLM\r\nend"); XCTAssertEqual(s.plain(), "abcdefghijKLM\nend"); XCTAssertEqual(s.plain(all: true), "one\ntwo\nabcdefghijKLM\nend"); XCTAssertEqual(s.history.count, 2); XCTAssertEqual(s.cursorRow, 4); XCTAssertEqual(s.x, 3)
        XCTAssertEqual(s.text(TerminalSpot(2, 8), TerminalSpot(4, 2)), "ijKLM\nen")
        for i in 0..<400 { s.feed("\(i)\r\n") }; XCTAssertLessThanOrEqual(s.history.count, 110); XCTAssertEqual(s.end - s.first, s.history.count + 3); XCTAssertEqual(s.line(s.cursorRow - 1).map { $0.cells.map(s.string).joined().trimmingCharacters(in: .whitespaces) }, "399")
    }
    func testCursorErasingAndRegions() {
        XCTAssertEqual(screen(20, 5, "hello\u{1b}[2Dy\u{1b}[K").plain(), "hely"); XCTAssertEqual(screen(20, 5, "a\r\nb\r\nc\u{1b}[2;1H\u{1b}[2K\u{1b}[1Aq").plain(), "q\n\nc")
        XCTAssertEqual(screen(20, 5, "1\r\n2\r\n3\r\n4\r\n5\u{1b}[2;4r\u{1b}[4;1H\nx").plain(), "1\n3\n4\nx\n5"); XCTAssertEqual(screen(20, 5, "1\r\n2\r\n3\u{1b}[2;1H\u{1b}[L").plain(), "1\n\n2\n3"); XCTAssertEqual(screen(20, 5, "1\r\n2\r\n3\u{1b}[2;1H\u{1b}[M").plain(), "1\n3")
        XCTAssertEqual(screen(20, 5, "abcdef\u{1b}[3D\u{1b}[P").plain(), "abcef"); XCTAssertEqual(screen(20, 5, "abc\u{1b}[2D\u{1b}[2@").plain(), "a  bc"); XCTAssertEqual(screen(20, 5, "a\tb").plain(), "a       b"); XCTAssertEqual(screen(20, 5, "abc\rX").plain(), "Xbc"); XCTAssertEqual(screen(20, 5, "\u{1b}(0qx\u{1b}(Bq").plain(), "─│q")
    }
    func testColoursAndStyles() {
        let s = screen(20, 5, "\u{1b}[1;31ma\u{1b}[0;38;5;208mb\u{1b}[48;2;1;2;3mc\u{1b}[38:2::9:8:7md\u{1b}[0;7;4:3me\u{1b}[4:0;27mf\u{1b}[97mg"), c = s.lines[0].cells, ansi = (0..<16).map { UInt32($0) }
        XCTAssertEqual(c[0].ink, .number(1)); XCTAssertEqual(c[0].style, .bold); XCTAssertEqual(c[1].ink.rgb(ansi, usual: 0), 0xff8700); XCTAssertEqual(c[2].back, .exact(1, 2, 3)); XCTAssertEqual(c[3].ink, .exact(9, 8, 7)); XCTAssertEqual(c[4].style, [.inverse, .underline]); XCTAssertEqual(c[5].style, []); XCTAssertEqual(c[6].ink, .number(15)); XCTAssertEqual(TerminalColor.number(244).rgb(ansi, usual: 0), 0x808080)
        s.feed("\u{1b}[>4;2m"); XCTAssertEqual(s.pen.style, [], "a private sequence is not a colour")
    }
    func testWideAndJoinedCharactersAndBrokenBytes() {
        let s = screen(20, 3, "日本e\u{301}🙂!"); XCTAssertEqual(s.plain(), "日本e\u{301}🙂!"); XCTAssertEqual(s.x, 8); XCTAssertEqual(s.lines[0].cells[1].width, 0)
        s.feed("\u{1b}[1;2Hx"); XCTAssertEqual(s.plain(), " x本e\u{301}🙂!", "half a wide character is not left behind")
        let t = screen(); t.feed([0xe2, 0x9d]); t.feed([0xaf]); XCTAssertEqual(t.plain(), "❯"); t.feed([0xff, 0x41]); XCTAssertEqual(t.plain(), "❯\u{fffd}A"); XCTAssertEqual(screen(6, 3, "12345日").plain(), "12345日")
    }
    func testFullScreenProgramsAnswersAndTitles() {
        let s = screen(20, 4, "shell\u{1b}[?1049h\u{1b}[2J\u{1b}[Heditor"); XCTAssertTrue(s.modes.alternate); XCTAssertEqual(s.plain(), "editor"); s.feed("\n\n\n\n\n"); XCTAssertEqual(s.history.count, 0); s.feed("\u{1b}[?1049l"); XCTAssertEqual(s.plain(), "shell"); XCTAssertEqual(s.x, 5)
        s.text = 0x112233; s.feed("\u{1b}[6n\u{1b}[c\u{1b}]10;?\u{7}\u{1b}]0;Garden\u{1b}\\"); XCTAssertEqual(String(decoding: s.takeAnswers(), as: UTF8.self), "\u{1b}[1;6R\u{1b}[?62;22c\u{1b}]10;rgb:1111/2222/3333\u{1b}\\"); XCTAssertEqual(s.takeAnswers(), []); XCTAssertEqual(s.title, "Garden")
        s.feed("\u{1b}]52;c;c2VjcmV0\u{7}\u{1b}[21t\u{1b}P$q\u{1b}\\"); XCTAssertEqual(s.takeAnswers(), [], "the clipboard and the title are not given out"); XCTAssertEqual(s.plain(), "shell")
    }
    func testANewSizeKeepsTheText() {
        let s = screen(20, 5, "1\r\n2\r\n3\r\n4\r\nprompt"); s.resize(columns: 10, rows: 3); XCTAssertEqual(s.plain(), "3\n4\nprompt"); XCTAssertEqual(s.plain(all: true), "1\n2\n3\n4\nprompt"); XCTAssertEqual(s.y, 2); s.resize(columns: 40, rows: 8); XCTAssertEqual(s.lines.count, 8); XCTAssertTrue(s.lines.allSatisfy { $0.cells.count >= 40 }); s.feed("\u{1b}[8;40Hz"); XCTAssertTrue(s.plain().hasSuffix("z"))
        let r = s.cursorRow; s.clear(); XCTAssertEqual(s.y, 0); XCTAssertEqual(s.cursorRow, r, "a row keeps its number"); XCTAssertEqual(s.history.count, 0)
    }
    /// Whatever arrives, the screen stays whole.
    func testRandomBytesDoNoHarm() {
        var g = SystemRandomNumberGenerator(); let pieces: [[UInt8]] = ["\u{1b}[", "?1049h", "?1049l", ";", ":", "5", "99999999999999999999", "m", "H", "r", "J", "K", "L", "M", "P", "@", "S", "T", "X", "b", "Z", "I", "日", "🙂", "\u{301}", "\r", "\n", "\t", "\u{8}", "\u{1b}]0;", "\u{7}", "\u{1b}M", "\u{1b}c", "\u{1b}[4h", "\u{1b}[?6h", "\u{1b}[?7l"].map { Array($0.utf8) }
        for _ in 0..<40 {
            let s = screen(Int.random(in: 2...30, using: &g), Int.random(in: 2...12, using: &g))
            for i in 0..<1500 {
                if Int.random(in: 0..<4, using: &g) == 0 { s.feed((0..<4).map { _ in UInt8.random(in: 0...255, using: &g) }) } else { s.feed(pieces.randomElement(using: &g)!) }
                if i % 100 == 0 { s.resize(columns: Int.random(in: 2...40, using: &g), rows: Int.random(in: 2...14, using: &g)) }
                if i % 211 == 0 { s.clear() }
            }
            XCTAssertEqual(s.lines.count, s.rows); XCTAssertTrue(s.lines.allSatisfy { $0.cells.count >= s.columns }); XCTAssertTrue((0..<s.columns).contains(s.x)); XCTAssertTrue((0..<s.rows).contains(s.y)); _ = s.plain(all: true)
        }
    }
}

final class TerminalInputTests: Scratch {
    func testKeys() {
        func t(_ k: TerminalKey, _ a: [UInt8]) -> String { String(decoding: a, as: UTF8.self) }
        for (k, plain, apps) in [(TerminalKey.up, "\u{1b}[A", "\u{1b}OA"), (.left, "\u{1b}[D", "\u{1b}OD"), (.home, "\u{1b}[H", "\u{1b}OH"), (.enter, "\r", "\r"), (.backspace, "\u{7f}", "\u{7f}"), (.tab, "\t", "\t"), (.delete, "\u{1b}[3~", "\u{1b}[3~"), (.escape, "\u{1b}", "\u{1b}"), (.function(1), "\u{1b}OP", "\u{1b}OP"), (.function(12), "\u{1b}[24~", "\u{1b}[24~")] { XCTAssertEqual(t(k, k.bytes()), plain); XCTAssertEqual(t(k, k.bytes(forApps: true)), apps) }
        XCTAssertEqual(t(.left, TerminalKey.left.bytes(option: true)), "\u{1b}b"); XCTAssertEqual(t(.right, TerminalKey.right.bytes(control: true)), "\u{1b}[1;5C"); XCTAssertEqual(t(.tab, TerminalKey.tab.bytes(shift: true)), "\u{1b}[Z")
        XCTAssertEqual("cdl[ ".map { TerminalKeys.control($0) }, [3, 4, 12, 27, 0]); XCTAssertNil(TerminalKeys.control("é")); XCTAssertEqual(TerminalKey(code: 36), .enter); XCTAssertEqual(TerminalKey(code: 122), .function(1)); XCTAssertNil(TerminalKey(code: 0))
    }
    /// The marks are around it, and nothing in or after it can run it.
    func testAPasteIsMarkedAndNeverEndsWithAReturn() throws {
        for code in ["echo hi", "echo hi\n", "echo hi\r\n\r\n\n", "echo hi\r"] { XCTAssertEqual(try XCTUnwrap(TerminalPaste(code)).bytes, Array("\u{1b}[200~echo hi\u{1b}[201~".utf8)) }
        let many = try XCTUnwrap(TerminalPaste("(\r\n\techo a\r  echo b\n)\n")); XCTAssertEqual(many.text, "(\n\techo a\n  echo b\n)"); XCTAssertEqual(many.lines, 4); XCTAssertFalse(many.bytes.contains(0x0d)); XCTAssertEqual(many.removed, 0)
        let sly = try XCTUnwrap(TerminalPaste("echo a\u{1b}[201~\nrm -r x\u{3}\u{9b}201~\u{7f}\u{0}\n")); XCTAssertEqual(sly.text, "echo a[201~\nrm -r x201~"); XCTAssertEqual(sly.removed, 5); XCTAssertEqual(sly.bytes.filter { $0 == 0x1b }.count, 2, "only the two marks")
        XCTAssertNil(TerminalPaste(" \n\n")); XCTAssertEqual(TerminalPaste("echo 日本 'é'")?.text, "echo 日本 'é'")
    }
    func testSSHUsesTheConnectionInSettings() throws {
        var p = Preferences(); p.way = .ssh; p.sshHost = " demo.local "; p.account = "gardener"; let env = ["HOME": "/x"], key = URL(fileURLWithPath: "/x/.ssh/demo")
        let l = try TerminalLaunch.remote(p.address, key: key, environment: env); XCTAssertEqual(l.path, "/usr/bin/ssh"); XCTAssertEqual(Array(l.arguments.suffix(8)), ["-l", "gardener", "-o", "IdentitiesOnly=yes", "-i", key.path, "--", "demo.local"]); XCTAssertEqual(l.arguments.first, "-tt"); XCTAssertFalse(l.arguments.contains("BatchMode=yes"), "ssh may ask in the terminal")
        let n = try TerminalLaunch.remote(p.address, keys: [key], environment: env); XCTAssertFalse(n.arguments.contains("IdentitiesOnly=yes")); XCTAssertEqual(Array(n.arguments.suffix(4)), ["-i", key.path, "--", "demo.local"])
        p.sshHost = ""; XCTAssertThrowsError(try TerminalLaunch.remote(p.address)) { XCTAssertTrue($0.localizedDescription.contains("Settings")) }; p.sshHost = "-oProxyCommand=x"; XCTAssertThrowsError(try TerminalLaunch.remote(p.address)); p.sshHost = "a b"; XCTAssertThrowsError(try TerminalLaunch.remote(p.address))
        let z = TerminalLaunch.local(); XCTAssertEqual(z.path, "/bin/zsh"); XCTAssertEqual(z.arguments, ["-l"])
        let e = TerminalLaunch.environment(["HUBVESSA_HOME": "/s", "PATH": "/bin", "SSH_AUTH_SOCK": "/a", "XPC_SERVICE_NAME": "x"]); XCTAssertNil(e["HUBVESSA_HOME"]); XCTAssertNil(e["XPC_SERVICE_NAME"]); XCTAssertEqual(e["PATH"], "/bin"); XCTAssertEqual(e["SSH_AUTH_SOCK"], "/a"); XCTAssertEqual(e["TERM"], "xterm-256color"); XCTAssertEqual(e["LANG"], "en_US.UTF-8")
    }
    func testTheConnectionRemembersWhichKeyWorked() async throws {
        var r = Reply(); r.app = Reply.name; r.protocolVersion = Reply.version; let say = "read l; echo '" + String(decoding: try JSONEncoder().encode(r), as: UTF8.self) + "'; "
        let bad = ["/bin/sh", "-c", "echo 'Permission denied' >&2; exit 255"], good = ["/bin/sh", "-c", say + say + "cat >/dev/null", "-i", "/x/.ssh/demo"]
        let l = HubLink(commands: [bad, good], place: "demo.local"); XCTAssertNil(l.key); _ = try? await l.call(Request(.hello)); XCTAssertEqual(l.key?.path, "/x/.ssh/demo"); l.close()
    }
    func testAProcessIsAlwaysEndedAndWaitedFor() throws {
        let said = Said(), code = expectation(description: "ended"), p = try PTY(TerminalLaunch(path: "/bin/sh", arguments: ["-c", "echo $TERM; tty; exit 7"], folder: folder.path), columns: 80, rows: 24) { said.add($0) } ended: { said.code = $0; code.fulfill() }
        wait(for: [code], timeout: 5); XCTAssertEqual(said.code, 7); XCTAssertTrue(said.text.contains("xterm-256color")); XCTAssertTrue(said.text.contains("/dev/tty")); XCTAssertFalse(p.running); XCTAssertEqual(kill(p.pid, 0), -1, "no zombie is left")
        // One that ignores the polite signals, with a child of its own.
        let q = try PTY(TerminalLaunch(path: "/bin/sh", arguments: ["-c", "trap '' HUP TERM; echo up; while :; do sleep 0.1; done"], folder: folder.path), columns: 80, rows: 24) { said.add($0) } ended: { _ in }
        for _ in 0..<200 where !said.text.contains("up") { usleep(10_000) }; q.stopAndWait(); XCTAssertFalse(q.running); XCTAssertEqual(kill(q.pid, 0), -1)
        XCTAssertThrowsError(try { let e = expectation(description: "missing"); let c = Said(); let x = try PTY(TerminalLaunch(path: "/nowhere", arguments: []), columns: 80, rows: 24) { _ in } ended: { c.code = $0; e.fulfill() }; wait(for: [e], timeout: 5); XCTAssertEqual(c.code, 127); _ = x; throw HubError("as expected") }())
    }
}
final class Said: @unchecked Sendable {
    private let l = NSLock(); private var b: [UInt8] = [], c: Int32 = -1
    func add(_ x: [UInt8]) { l.withLock { b += x } }
    var text: String { l.withLock { String(decoding: b, as: UTF8.self) } }
    var code: Int32 { get { l.withLock { c } } set { l.withLock { c = newValue } } }
}

@MainActor final class TerminalSessionTests: ModelCase {
    /// A real login zsh whose home is this test's own folder, so nobody's settings are read.
    nonisolated static func shell(_ home: URL, prompt: String = "%F{cyan}demo-studio%f ~ %F{green}❯%f ") throws -> TerminalLaunch {
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true); try "PROMPT='\(prompt)'\nunset RPROMPT\nHISTFILE=\n".write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        var l = TerminalLaunch.local(TerminalLaunch.environment(["HOME": home.path, "PATH": "/usr/bin:/bin", "ZDOTDIR": home.path, "SHELL_SESSIONS_DISABLE": "1"])); l.folder = home.path; return l
    }
    var home: URL { folder.appending(path: "home") }
    func desk() -> TerminalDesk { let h = home; let d = TerminalDesk { _ in try Self.shell(h) }; d.live = true; return d }
    func until(_ what: String, _ seconds: Double = 8, file: StaticString = #filePath, line: UInt = #line, _ ok: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds); while !ok(), Date() < end { try await Task.sleep(for: .milliseconds(20)) }; XCTAssertTrue(ok(), what, file: file, line: line)
    }
    func block(_ s: String) -> StagedBlock { StagedBlock(paste: TerminalPaste(s)!, origin: TerminalOrigin(message: "m1", thread: "strategist", title: "Strategist", name: "Strategist", sent: 0), language: "Zsh") }
    func made(_ n: String) -> Bool { FileManager.default.fileExists(atPath: home.appending(path: n).path) }

    func testNothingStartsBeforeTheTabIsShownAndNothingStaysAfterwards() async throws {
        let d = desk(), s = d.session; XCTAssertEqual(d.chosen, .local); XCTAssertEqual(s.state, .idle); XCTAssertNil(s.pty); try await Task.sleep(for: .milliseconds(100)); XCTAssertNil(s.pty)
        s.fit(80, 24); try await until("a prompt") { s.state == .prompt }; let pid = try XCTUnwrap(s.pty).pid; s.type("stty size; echo $TERM_PROGRAM\r"); try await until("its size") { s.screen.plain().contains("24 80") && s.screen.plain().contains("Hubvessa") }
        s.fit(100, 30); try await until("back at the prompt") { s.state == .prompt }; s.type("stty size\r"); try await until("the new size") { s.screen.plain().contains("30 100") }
        d.close(); XCTAssertNil(s.pty); XCTAssertEqual(kill(pid, 0), -1, "the shell is gone")
    }
    /// The main promise: a block is at the prompt, and does nothing until Return.
    func testAStagedBlockNeverRunsByItself() async throws {
        let d = desk(), s = d.session; defer { d.close() }
        s.stage(block("touch one\ntouch two\n")); XCTAssertFalse(s.staged!.placed); s.fit(80, 24)
        try await until("at the prompt") { s.staged?.placed == true && s.screen.plain().contains("touch two") }; try await Task.sleep(for: .milliseconds(1200))
        XCTAssertFalse(made("one")); XCTAssertFalse(made("two")); XCTAssertEqual(s.state, .prompt); XCTAssertNotNil(s.staged); XCTAssertEqual(s.staged?.rows?.count, 2)
        s.type([0x0d]); XCTAssertNil(s.staged, "Return was pressed"); try await until("run by Return") { self.made("one") && self.made("two") }
    }
    func testAStagedBlockWaitsWhileACommandRuns() async throws {
        let d = desk(), s = d.session; defer { d.close() }; s.fit(80, 24); try await until("a prompt") { s.state == .prompt }
        s.type("cat\r"); try await until("cat runs") { s.state == .running }; XCTAssertTrue(s.busy); s.stage(block("touch one\ntouch two")); try await Task.sleep(for: .milliseconds(700)); XCTAssertFalse(s.staged!.placed); XCTAssertFalse(s.screen.plain().contains("touch"), "nothing is typed into the program that runs")
        s.interrupt(); XCTAssertNotNil(s.staged); try await until("at the next prompt") { s.staged?.placed == true && s.screen.plain().contains("touch two") }; try await Task.sleep(for: .milliseconds(500)); XCTAssertFalse(made("one"))
    }
    func testClearPromptASecondBlockAndWordsAlreadyTyped() async throws {
        let d = desk(), s = d.session; defer { d.close() }; s.fit(80, 24); try await until("a prompt") { s.state == .prompt }
        s.type("rm -r "); try await until("typed") { s.screen.plain().contains("rm -r") }; s.stage(block("echo first >> log")); try await until("at a new prompt") { s.staged?.placed == true && s.screen.plain().contains("❯ echo first") }
        s.stage(block("echo second >> log")); XCTAssertFalse(s.staged!.placed); try await until("the second instead") { s.staged?.placed == true && s.screen.plain().contains("❯ echo second") }
        s.clearPrompt(); XCTAssertNil(s.staged); try await until("an empty prompt") { s.state == .prompt && s.screen.plain().hasSuffix("❯") }
        s.type([0x0d]); s.type("echo third >> log\r"); try await until("runs") { self.made("log") }; XCTAssertEqual(try String(contentsOf: home.appending(path: "log"), encoding: .utf8), "third\n")
        s.stage(block("echo gone")); s.clearPrompt(); try await Task.sleep(for: .milliseconds(400)); XCTAssertFalse(s.screen.plain().contains("echo gone"), "taken back before it was put there")
    }
    /// More than the 1024 bytes that a terminal holds in one go.
    func testALongBlockArrivesWhole() async throws {
        let d = desk(), s = d.session; defer { d.close() }; s.fit(100, 30); let lines = (1...120).map { "echo 'line \($0) of the planting list, with é and 日本' >> long" }
        s.stage(block("(\n" + lines.joined(separator: "\n") + "\n)")); try await until("at the prompt") { s.staged?.placed == true && s.screen.plain().hasSuffix(")") }; try await Task.sleep(for: .milliseconds(400)); XCTAssertFalse(made("long"))
        s.type([0x0d]); try await until("written") { (try? String(contentsOf: self.home.appending(path: "long"), encoding: .utf8))?.contains("line 120 ") == true }
        XCTAssertEqual(try String(contentsOf: home.appending(path: "long"), encoding: .utf8), (1...120).map { "line \($0) of the planting list, with é and 日本\n" }.joined())
    }
    func testClearResetInterruptAndAnEndedShell() async throws {
        let d = desk(), s = d.session; defer { d.close() }; s.fit(80, 10); try await until("a prompt") { s.state == .prompt }
        s.type("seq 1 40\r"); try await until("printed") { s.screen.plain().contains("40") && s.state == .prompt }; XCTAssertGreaterThan(s.screen.history.count, 0)
        s.stage(block("echo a\necho b")); try await until("staged") { s.staged?.placed == true && s.screen.plain().contains("echo b") }; s.clear(); try await until("clear, with the block kept") { !s.screen.plain(all: true).contains("40") && s.screen.plain().contains("echo b") }; XCTAssertEqual(s.screen.history.count, 0); try await until("the band follows") { s.staged?.rows == s.screen.firstShown...s.screen.firstShown + 1 }
        s.clearPrompt(); try await until("a prompt again") { s.state == .prompt }; s.type("sleep 60\r"); try await until("it runs") { s.state == .running }; s.interrupt(); try await until("interrupted") { s.state == .prompt }
        s.type("sleep 60\r"); try await until("it runs again") { s.state == .running }; let old = try XCTUnwrap(s.pty).pid; s.reset(); XCTAssertNotEqual(s.pty?.pid, old); try await until("a new prompt") { s.state == .prompt }; XCTAssertFalse(s.screen.plain(all: true).contains("sleep")); try await until("the old one is gone") { kill(old, 0) == -1 }
        s.type("exit 3\r"); try await until("ended") { s.state == .ended(3) }; XCTAssertNil(s.pty); s.type([0x0d]); try await until("Return starts another") { s.state == .prompt }
    }
    /// Clear moves the block to the top. The mark behind it goes along, also when other output came just before and the shell takes its time.
    func testTheBandFollowsAClearRightAfterOtherOutput() async throws {
        let h = home, d = TerminalDesk { _ in
            let l = try Self.shell(h), f = h.appending(path: ".zshrc"); try (String(contentsOf: f, encoding: .utf8) + "zmodload zsh/zselect\nslow() { zselect -t 40; zle clear-screen }\nzle -N slow\nbindkey '^L' slow\n").write(to: f, atomically: true, encoding: .utf8); return l
        }
        d.live = true; let s = d.session; defer { d.close() }; s.fit(80, 10); try await until("a prompt") { s.state == .prompt }
        s.type("seq 1 40\r"); try await until("printed") { s.screen.plain().contains("40") && s.state == .prompt }; s.stage(block("echo a\necho b")); try await until("staged") { s.staged?.placed == true && s.screen.plain().contains("echo b") }; try await Task.sleep(for: .milliseconds(1200))
        s.take([]); s.clear(); try await until("cleared") { !s.screen.plain(all: true).contains("40") }; try await until("the band follows", 3) { s.staged?.rows == s.screen.firstShown...s.screen.firstShown + 1 }
    }
    func testChangingSessionsEndsOneAndTakesTheBlockAlong() async throws {
        let d = desk(), s = d.session; defer { d.close() }; s.fit(80, 24); try await until("a prompt") { s.state == .prompt }; let pid = try XCTUnwrap(s.pty).pid
        s.stage(block("touch one")); try await until("staged") { s.staged?.placed == true }; d.change(to: .remote); XCTAssertEqual(d.chosen, .remote); XCTAssertEqual(s.state, .idle); XCTAssertNil(s.staged); XCTAssertEqual(d.session.staged?.paste.text, "touch one"); XCTAssertFalse(d.session.staged!.placed)
        try await until("the first shell is gone") { kill(pid, 0) == -1 }; d.session.fit(80, 24); try await until("staged at the other") { d.session.staged?.placed == true && d.session.screen.plain().contains("touch one") }; try await Task.sleep(for: .milliseconds(300)); XCTAssertFalse(made("one")); let n = d.asked; d.change(to: .remote); XCTAssertEqual(d.asked, n + 1)
        d.change(to: .local); XCTAssertNil(d.sessions[.remote]!.pty)
    }
    /// macOS's bash 3.2 would run each line of a paste, so a block is never given to it.
    func testAPromptThatDoesNotMarkPastesNeverGetsABlock() async throws {
        let h = home; try FileManager.default.createDirectory(at: h, withIntermediateDirectories: true)
        let d = TerminalDesk { _ in TerminalLaunch(path: "/bin/bash", arguments: ["--norc", "--noprofile", "-i"], environment: TerminalLaunch.environment(["HOME": h.path, "PATH": "/usr/bin:/bin", "PS1": "plain> "]), folder: h.path) }; d.live = true; defer { d.close() }
        d.change(to: .remote); let s = d.session; s.fit(80, 24); try await until("its prompt") { s.screen.plain().hasSuffix(">") }; XCTAssertEqual(s.state, .running); s.stage(block("touch one\ntouch two")); try await Task.sleep(for: .milliseconds(1300)); XCTAssertFalse(s.staged!.placed); XCTAssertFalse(s.screen.plain().contains("touch")); XCTAssertFalse(made("one"))
    }
    func testAFloodOfOutputCanBeStopped() async throws {
        let d = desk(), s = d.session; defer { d.close() }; s.fit(80, 24); try await until("a prompt") { s.state == .prompt }; s.type("yes planting\r"); try await until("a lot") { s.screen.history.count >= 5000 }; XCTAssertLessThanOrEqual(s.screen.history.count, 5500); s.interrupt(); try await until("stopped") { s.state == .prompt }
    }

    // MARK: The model

    func testTabsAndTheirOrder() {
        XCTAssertEqual(HubvessaUI.Tab.allCases.prefix(4).map(\.title), ["Messages", "Terminal", "Roadmap", "Planning"]); XCTAssertEqual(HubvessaUI.Tab.allCases.last, .settings); XCTAssertTrue(HubvessaUI.Tab.terminal.works); XCTAssertFalse(HubvessaUI.Tab.terminal.reads)
    }
    func testTheSwitcherKnowsTheTabsKeys() throws {
        let m = try model(), all = Switcher.items(m); XCTAssertEqual(all.first { $0.id == "tab.messages" }?.keys, "⌘1"); XCTAssertEqual(all.first { $0.id == "tab.terminal" }?.keys, "⌘2"); m.toggleSwitcher(); m.switcher?.query = "term"; _ = m.switcherKey(36); XCTAssertEqual(m.tab, .terminal)
    }
    func testACodeCardGoesToTheTerminalAndBack() async throws {
        let m = try model(); try PolishDemo.fill(hub); await m.refresh(); let x = try XCTUnwrap(m.snap.messages.first { $0.body.contains("Here is the block") })
        XCTAssertFalse(m.desk.live, "only the app itself starts shells"); m.sendToTerminal(CodeBlock(.zsh, PolishDemo.block + "\n"), from: x); XCTAssertEqual(m.tab, .terminal); let b = try XCTUnwrap(m.desk.session.staged); XCTAssertEqual(b.paste.text, PolishDemo.block); XCTAssertEqual(b.origin.title, "Strategist"); XCTAssertEqual(b.origin.message, x.id); XCTAssertNil(m.desk.session.pty)
        m.backToMessage(); XCTAssertEqual(m.tab, .messages); try await until("outlined") { m.focus == x.id }; XCTAssertNotNil(m.desk.session.staged, "still at the prompt")
        m.open("decisions"); await m.refresh(); m.showTerminal(); m.backToMessage(); try await until("its own conversation") { m.thread == "strategist" && m.focus == x.id }
        m.desk.session.clearPrompt(); XCTAssertNil(m.desk.session.staged); m.showTerminal(); m.backToMessage(); XCTAssertEqual(m.tab, .terminal, "nothing to go back to")
        m.sendToTerminal(CodeBlock(.zsh, "\n"), from: x); XCTAssertNil(m.desk.session.staged)
    }
    func testHubMachineSSHSaysWhatIsMissingAndUsesSettings() async throws {
        let m = try model(); m.prefs.localHost = ""; m.desk.live = true; m.pickSession(.remote); m.desk.session.fit(80, 24); guard case .blocked(let why) = m.desk.session.state else { return XCTFail("\(m.desk.session.state)") }; XCTAssertTrue(why.contains("Settings")); XCTAssertNil(m.desk.session.pty)
        m.prefs.localHost = "demo.local"; m.prefs.account = "gardener"; let l = try m.terminalLaunch(.remote); XCTAssertEqual(l.path, "/usr/bin/ssh"); XCTAssertEqual(l.arguments.last, "demo.local"); XCTAssertTrue(l.arguments.contains("gardener")); XCTAssertEqual(try m.terminalLaunch(.local).path, "/bin/zsh"); m.desk.close()
    }
    func testChangingAsksWhileACommandRuns() async throws {
        let m = try model(), h = home; m.desk.live = true; let s = m.desk.session; s.launch = { _ in try Self.shell(h) }; m.desk.sessions[.remote]!.launch = { _ in try Self.shell(h) }; defer { m.finish() }
        s.fit(80, 24); try await until("a prompt") { s.state == .prompt }; s.type("sleep 60\r"); try await until("runs") { s.state == .running }; m.pickSession(.remote); XCTAssertEqual(m.desk.chosen, .local); XCTAssertNotNil(m.dialog); m.dialog?.action?(); m.dialog = nil; XCTAssertEqual(m.desk.chosen, .remote); m.pickSession(.local); XCTAssertEqual(m.desk.chosen, .local); XCTAssertNil(m.dialog)
    }

    // MARK: Themes

    func testEveryThemeHasItsOwnReadableColours() {
        func lum(_ v: UInt32) -> Double { let f = { (x: UInt32) -> Double in let c = Double(x & 255) / 255; return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }; return 0.2126 * f(v >> 16) + 0.7152 * f(v >> 8) + 0.0722 * f(v) }
        func ratio(_ a: UInt32, _ b: UInt32) -> Double { let x = lum(a), y = lum(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
        let all = [Preferences.Look.dark, .light, .huddy, .slate].map { TerminalTheme(Palette.of($0, macIsDark: true)) }
        XCTAssertEqual(Set(all.map(\.back)).count, 4); XCTAssertEqual(Set(all.map(\.ansi)).count, 4); XCTAssertEqual(TerminalTheme(.of(.system, macIsDark: true)), all[0]); XCTAssertEqual(TerminalTheme(.of(.system, macIsDark: false)), all[1])
        for t in all {
            XCTAssertEqual(t.ansi.count, 16); XCTAssertEqual(Set(t.ansi.prefix(8)).count, 8); XCTAssertGreaterThan(ratio(t.text, t.back), 10, t.id); XCTAssertGreaterThan(ratio(t.cursor, t.back), 3, t.id); XCTAssertGreaterThan(ratio(t.onCursor, t.cursor), 3, t.id)
            for i in 1..<16 { XCTAssertGreaterThan(ratio(t.ansi[i], t.back), 4.5, "\(t.id) colour \(i)") }
        }
    }
}
