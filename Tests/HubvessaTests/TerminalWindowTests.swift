// 1.1.0 in the window: the Terminal tab and the code card's button, drawn in every theme and used with real keys.
import XCTest
import SwiftUI
@testable import HubvessaCore
@testable import HubvessaUI

extension WindowTests {
    /// The Terminal tab with a real zsh in this test's own folder, and a made-up conversation.
    func terminal() async throws -> AppModel {
        let m = try await polished(), h = folder.appending(path: "home"); for s in m.desk.sessions.values { s.launch = { _ in try TerminalSessionTests.shell(h) } }
        m.prefs.localHost = "demo.local"; return m
    }
    func views(_ v: NSView) -> [TerminalView] { ((v as? TerminalView).map { [$0] } ?? []) + v.subviews.flatMap(views) }
    func pressed(_ win: NSWindow, _ code: UInt16, _ c: String, _ f: NSEvent.ModifierFlags = []) { NSApp.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code)!) }
    static let greeting = "print -P '%F{8}Last login: Sat Jan 31 09:12:08 on ttys004%f'; print -P 'garden-plan 2.1  %F{green}ready%f  %F{yellow}2 notes%f  %F{red}0 problems%f  %F{magenta}4 beds%f'; ls -1; print -P '%F{green}b8b6645f4130cf7fde944486254442cfd0cf5337b81af80f91cb8a7fcf73da1e%f  Planner.dmg'"

    func testTheTerminalInEveryTheme() async throws {
        let m = try await terminal(); m.desk.live = true; defer { m.desk.close() }
        let h = folder.appending(path: "home"); try FileManager.default.createDirectory(at: h, withIntermediateDirectories: true); for n in ["herbs.md", "roses.md", "SHA256SUMS"] { try Data().write(to: h.appending(path: n)) }
        try "clear\n\(Self.greeting)\n".write(to: h.appending(path: "check.sh"), atomically: true, encoding: .utf8)
        let x = try XCTUnwrap(m.snap.messages.first { $0.body.contains("Here is the block") })
        for (look, theme) in Self.looks { for (n, size) in [("", Self.sizes[0].1), ("-smallest", Self.sizes[2].1)] {
            m.setLook(look); m.showTerminal(); m.desk.session.reset()
            let (win, v) = try await opened(m, size); defer { win.orderOut(nil); win.contentView = nil }; let s = m.desk.session
            try await until("a prompt", v) { s.state == .prompt }; s.type("source ./check.sh\r"); try await until("printed", v) { s.screen.plain().contains("Planner.dmg") && s.state == .prompt && s.screen.plain().hasSuffix("❯") }; try await settle(v)
            func shot(_ name: String) throws { let r = bitmap(v); try keep(r, "\(name)-\(theme)\(n)"); XCTAssertEqual(squares(r, m.palette), [], "\(name) \(theme)"); XCTAssertEqual(v.fittingSize, size, "\(name) \(theme)"); XCTAssertEqual(Fits.spills, [], "\(name) \(theme)\(n)") }
            try shot("terminal"); m.sendToTerminal(CodeBlock(.zsh, RichDemo.zsh), from: x); try await until("staged", v) { s.staged?.placed == true && s.screen.plain().hasSuffix(")") }; try await settle(v, 12); XCTAssertEqual(s.state, .prompt); try shot("terminal-staged")
        } }
    }
    func testTheOtherTerminalStatesInEveryTheme() async throws {
        let m = try await terminal(); m.prefs.localHost = ""; m.showTerminal(); let s = m.desk.sessions[.remote]!; m.desk.change(to: .remote)
        s.launch = { [unowned m] in try m.terminalLaunch($0) }; m.desk.live = true; try await drawn(m, "terminal-not-set-up"); guard case .blocked = s.state else { return XCTFail("\(s.state)") }; m.desk.live = false; m.prefs.localHost = "demo.local"
        let x = m.snap.messages[0], b = StagedBlock(paste: TerminalPaste("echo a\u{7}\necho b")!, origin: TerminalOrigin(message: x.id, thread: HubNames.key, title: HubNames.bot, name: HubNames.bot, sent: x.sent), language: "Zsh")
        s.show(.ended(255), b); s.take(Array("ssh: connect to host demo.local port 22: Connection refused\r\n\u{1b}[?25l".utf8)); try await drawn(m, "terminal-ended")
    }
    func testSendToTerminalOnACodeCardInEveryTheme() async throws { try await drawn(try await polished(), "messages-handoff") }

    /// The narrowest cards still show every button inside themselves.
    func testACodeCardFitsWhereItIs() async throws {
        let m = try await polished(), x = m.snap.messages[0]
        for (look, theme) in Self.looks { for w in [230.0, 300, 380, 430, 474, 560, 700] { for l in [CodeLanguage.zsh, .swift] {
            let v = NSHostingController(rootView: CodeCard(block: CodeBlock(l, "a\nb")).environment(\.handoff, Handoff(model: m, message: x)).environment(\.pal, .of(look, macIsDark: true))).sizeThatFits(in: CGSize(width: w, height: 400)); XCTAssertLessThanOrEqual(v.width, w, "\(theme) \(w) \(l)")
        } } }
    }
    func testEveryCodeCardHasTheButtonAndItWorks() async throws {
        let m = try await terminal(); m.desk.live = true; defer { m.desk.close() }; let (win, v) = try await opened(m, Self.sizes[0].1); defer { win.orderOut(nil); win.contentView = nil }; listen(true); defer { listen(false) }; try await settle(v, 12)
        let said = spoken(v).map(\.0); XCTAssertEqual(said.filter { $0 == "Send to Terminal" }.count, 1); XCTAssertTrue(said.contains("Copy paste block")); try press("Send to Terminal", in: v)
        let s = m.desk.session; try await until("at the prompt", v) { m.tab == .messages && m.drawerOpen && s.staged?.placed == true && s.screen.plain().contains("open Planner.dmg") }; try await until("the keyboard", v) { win.firstResponder is TerminalView && m.desk.focused }
        let now = spoken(v).map(\.0); for n in ["Clear Prompt", "Back to message", "Interrupt", "Clear", "Reset", "Local zsh", "\(HubNames.machine) SSH"] { XCTAssertTrue(now.contains { $0.contains(n) }, n) }
        try press("Back to message", in: v); try await until("back at it", v) { m.tab == .messages && m.focus == s.staged?.origin.message }; m.showTerminal(); try await settle(v, 12); XCTAssertNotNil(s.staged); XCTAssertTrue(s.screen.plain().contains("open Planner.dmg")); try press("Clear Prompt", in: v); try await until("empty", v) { s.staged == nil && s.state == .prompt }
    }
    func testKeysInTheTerminal() async throws {
        let m = try await terminal(); m.desk.live = true; defer { m.desk.close() }; m.showTerminal(); let (win, v) = try await opened(m, Self.sizes[0].1); defer { win.orderOut(nil); win.contentView = nil }; let s = m.desk.session
        try await until("a prompt with the keyboard", v) { s.state == .prompt && win.firstResponder is TerminalView }
        for c in "echo ab" { pressed(win, c == " " ? 49 : 0, String(c)) }; pressed(win, 51, "\u{7f}"); pressed(win, 0, "c"); pressed(win, 123, "\u{F702}"); pressed(win, 0, "-"); pressed(win, 36, "\r"); try await until("ran", v) { s.screen.plain().contains("\na-c") }
        for c in "sleep 60" { pressed(win, 0, String(c)) }; pressed(win, 36, "\r"); try await until("runs", v) { s.state == .running }; pressed(win, 8, "c", .control); try await until("stopped", v) { s.state == .prompt }; pressed(win, 126, "\u{F700}"); try await until("the last command", v) { s.screen.plain().hasSuffix("sleep 60") }
        // ⌘K clears here and opens the switcher everywhere else; ⇧⌘K opens it from here.
        pressed(win, 40, "k", .command); try await until("cleared", v) { !s.screen.plain(all: true).contains("a-c") && s.screen.plain().hasSuffix("sleep 60") }; XCTAssertNil(m.switcher)
        pressed(win, 40, "k", [.command, .shift]); try await until("switcher", v) { m.switcher != nil && win.firstResponder is NSText }; pressed(win, 0, "z"); try await until("typed there", v) { m.switcher?.query == "z" }; XCTAssertFalse(s.screen.plain().contains("z")); m.switcher = nil; try await until("the keyboard is back", v) { win.firstResponder is TerminalView }
        // With a dialog open no key reaches the shell.
        m.dialog = Dialog(title: "Sure?", text: "", ok: "OK", action: nil); try await until("the dialog has it", v) { !(win.firstResponder is TerminalView) }; pressed(win, 0, "q"); pressed(win, 36, "\r"); try await settle(v); XCTAssertEqual(s.state, .prompt); XCTAssertTrue(s.screen.plain().hasSuffix("sleep 60")); m.dialog = nil
        let t = try XCTUnwrap(views(v).first); try await until("and again", v) { win.firstResponder === t }; t.selectAll(nil); XCTAssertTrue(try XCTUnwrap(t.picked).contains("sleep 60")); t.insertText("é", replacementRange: NSRange(location: NSNotFound, length: 0)); try await until("an accent", v) { s.screen.plain().hasSuffix("sleep 60é") }
        t.setMarkedText("´", selectedRange: NSRange(), replacementRange: NSRange()); XCTAssertTrue(t.hasMarkedText()); t.insertText("á", replacementRange: NSRange()); XCTAssertFalse(t.hasMarkedText())
        m.toggleDrawer(); try await until("let go", v) { !m.desk.focused }; XCTAssertTrue(s.pty != nil, "the shell goes on while drawer is collapsed"); m.showTerminal(); try await until("the same shell", v) { s.screen.plain().contains("sleep 60é") && win.firstResponder is TerminalView }
    }
}
