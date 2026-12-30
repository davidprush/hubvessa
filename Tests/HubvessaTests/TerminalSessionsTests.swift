// 1.2.0: sessions that are added, renamed, deleted and kept, and the two that always stay.
import XCTest
import SwiftUI
@testable import HubvessaCore
@testable import HubvessaUI

final class TerminalListTests: Scratch {
    func testAddRenameAndRemove() throws {
        var l = TerminalList(); XCTAssertEqual(l.all.map(\.name), ["Local zsh", "\(HubNames.machine) SSH"]); XCTAssertTrue(l.all.allSatisfy(\.isBuiltIn))
        let a = try l.add(.local), b = try l.add(.local, name: "  Garden\tlogs \n"), c = try l.add(.remote), d = try l.add(.remote, host: "demo.local", account: "gardener"), e = try l.add(.remote, name: "Shed", host: "sam@shed.local")
        XCTAssertEqual([a, b, c, d, e].map(\.name), ["Local zsh 2", "Garden logs", "\(HubNames.machine) SSH 2", "demo.local", "Shed"]); XCTAssertEqual([e.host, e.account], ["shed.local", "sam"]); XCTAssertEqual(try l.add(.remote, host: "demo.local").name, "demo.local 2"); XCTAssertEqual(Set(l.all.map(\.id)).count, 8)
        try l.rename(a.id, "  Tests "); XCTAssertEqual(l[a.id]?.name, "Tests"); try l.rename(.local, " Main "); XCTAssertEqual(l[.local]?.name, "Main"); XCTAssertTrue(l[.local]!.isBuiltIn)
        for bad in ["", "   ", "\n\t ", "\u{200b}"] { XCTAssertThrowsError(try l.rename(a.id, bad)); XCTAssertThrowsError(try l.rename(.remote, bad)) }; XCTAssertEqual(l[a.id]?.name, "Tests"); try l.rename(a.id, String(repeating: "x", count: 90)); XCTAssertEqual(l[a.id]?.name.count, TerminalList.longest)
        try l.remove(b.id); XCTAssertNil(l[b.id]); XCTAssertThrowsError(try l.remove(b.id)); XCTAssertThrowsError(try l.rename(b.id, "x"))
        for bad in ["-oProxyCommand=x", "a b", "a;b", "sam@"] { XCTAssertThrowsError(try l.add(.remote, host: bad), bad) }; XCTAssertThrowsError(try l.add(.remote, account: "-x"))
        while l.all.count < TerminalList.most { try l.add(.local) }; XCTAssertThrowsError(try l.add(.local))
    }
    func testTheTwoBuiltInSessionsCanNeverBeRemoved() throws {
        var l = TerminalList(); try l.rename(.remote, "Studio"); let before = l
        for id in [TerminalInfo.ID.local, .remote, .init("local"), .init("remote")] { XCTAssertThrowsError(try l.remove(id)) { XCTAssertTrue($0.localizedDescription.contains("not deleted")) } }; XCTAssertEqual(l, before)
    }
    func testKeptAndPutBack() throws {
        let f = LocalFiles(folder); var l = TerminalList(); let a = try l.add(.remote, name: "Shed", host: "shed.local", account: "sam"); try l.rename(.remote, "Studio"); try f.save(TerminalList.file, l); XCTAssertEqual(f.load(TerminalList.file, TerminalList()), l)
        func read(_ s: String) throws -> TerminalList { try JSONDecoder().decode(TerminalList.self, from: Data(s.utf8)) }
        let one = try read(#"{"version":1,"sessions":[{"id":"x","kind":"local","name":"Logs"},{"id":"remote","kind":"local","name":"Studio","host":"evil"},{"id":"x","kind":"local","name":"Twice"},{"id":"y","kind":"odd"},7,{"id":"","kind":"local"},{"id":"z","kind":"local","name":"  "}]}"#)
        XCTAssertEqual(one.all.map(\.name), ["Local zsh", "Logs", "Studio", "Local zsh"], "Local zsh is back, the order is kept, and what can't be read is left out"); XCTAssertEqual(one[.remote]?.kind, .remote); XCTAssertEqual(one[.remote]?.host, "")
        XCTAssertEqual(try read(#"{"sessions":[{"id":"local","kind":"local"},{"id":"x","kind":"local","name":"Logs"}]}"#).all.map(\.id.raw), ["local", "remote", "x"]); XCTAssertEqual(try read("{}"), TerminalList())
        try Data("not json".utf8).write(to: folder.appending(path: TerminalList.file)); XCTAssertEqual(f.load(TerminalList.file, TerminalList()), TerminalList()); XCTAssertEqual(l[a.id]?.account, "sam")
    }
}

@MainActor final class TerminalSessionsTests: ModelCase {
    var home: URL { folder.appending(path: "home") }
    func until(_ what: String, _ seconds: Double = 8, line: UInt = #line, _ ok: @escaping () -> Bool) async throws { let end = Date().addingTimeInterval(seconds); while !ok(), Date() < end { try await Task.sleep(for: .milliseconds(20)) }; XCTAssertTrue(ok(), what, line: line) }
    /// A model whose sessions all run a zsh in this test's own folder.
    func ready() throws -> AppModel { let m = try model(), h = home; m.desk.launch = { _ in try TerminalSessionTests.shell(h) }; for s in m.desk.sessions.values { s.launch = m.desk.launch }; m.desk.live = true; return m }
    func shells() -> Int { let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-P", "\(getpid())", "zsh"]; p.standardOutput = o; try? p.run(); let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return String(decoding: d, as: UTF8.self).split(separator: "\n").count }

    func testASessionIsAddedNamedAndStillThereNextTime() async throws {
        let m = try ready(); defer { m.finish() }; m.addLocalSession(); let id = m.desk.chosen; XCTAssertEqual(m.desk.name(id), "Local zsh 2"); XCTAssertEqual(m.desk.sessions.count, 3); XCTAssertEqual(m.desk.session.state, .idle); m.desk.session.fit(80, 24); try await until("a prompt") { m.desk.session.state == .prompt }
        m.desk.startRenaming(id); XCTAssertEqual(m.desk.newName, "Local zsh 2"); m.desk.newName = "   "; m.desk.finishRenaming(); XCTAssertEqual(m.desk.renaming, id); XCTAssertNotNil(m.desk.nameProblem); m.desk.newName = " Garden logs "; XCTAssertNil(m.desk.nameProblem); m.desk.finishRenaming(); XCTAssertNil(m.desk.renaming); XCTAssertEqual(m.desk.session.name, "Garden logs"); XCTAssertEqual(m.desk.session.state, .prompt, "its shell goes on")
        m.desk.startRenaming(id); m.desk.newName = "Other"; m.desk.stopRenaming(); XCTAssertEqual(m.desk.name(id), "Garden logs"); m.desk.startRenaming(.remote); m.desk.newName = "Studio"; m.desk.finishRenaming()
        m.askForSSHSession(); XCTAssertTrue(m.drawerOpen); m.desk.form = SSHForm(name: "Shed", host: "a b"); m.addSSHSession(); XCTAssertNotNil(m.desk.form?.problem); m.desk.form = SSHForm(name: "Shed", host: "shed.local", account: "sam"); m.addSSHSession(); XCTAssertNil(m.desk.form); XCTAssertEqual(m.desk.session.name, "Shed")
        let n = try model(); XCTAssertEqual(n.desk.list.all.map(\.name), ["Local zsh", "Studio", "Garden logs", "Shed"]); XCTAssertEqual(n.desk.chosen, .local); XCTAssertEqual(n.desk.sessions.count, 4); XCTAssertEqual(n.desk.list.all[3].host, "shed.local")
    }
    func testDeletingEndsTheShellAndWaitsForIt() async throws {
        let m = try ready(); defer { m.finish() }; let before = shells(); m.addLocalSession(); let id = m.desk.chosen; m.desk.session.fit(80, 24); try await until("a prompt") { m.desk.session.state == .prompt }; let pid = try XCTUnwrap(m.desk.session.pty).pid; XCTAssertEqual(shells(), before + 1)
        m.deleteSession(id); XCTAssertNil(m.dialog, "nothing would be lost"); XCTAssertNil(m.desk.sessions[id]); XCTAssertEqual(kill(pid, 0), -1, "gone at once"); XCTAssertEqual(m.desk.chosen, .remote, "the one above it"); XCTAssertEqual(shells(), before); XCTAssertEqual(try model().desk.list.all.count, 2)
    }
    func testDeletingAsksWhileACommandRuns() async throws {
        let m = try ready(); defer { m.finish() }; m.addLocalSession(); let id = m.desk.chosen, s = m.desk.session; s.fit(80, 24); try await until("a prompt") { s.state == .prompt }; let pid = try XCTUnwrap(s.pty).pid
        s.type("sleep 61\r"); try await until("runs") { s.state == .running }; m.deleteSession(id); XCTAssertNotNil(m.desk.sessions[id]); XCTAssertEqual(kill(pid, 0), 0); let d = try XCTUnwrap(m.dialog); XCTAssertTrue(d.title.contains("Local zsh 2")); XCTAssertTrue(d.bad)
        m.dialog = nil; XCTAssertEqual(s.state, .running, "Cancel changes nothing"); d.action?(); XCTAssertNil(m.desk.sessions[id]); XCTAssertEqual(kill(pid, 0), -1); try await until("and what ran in it") { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-f", "^sleep 61$"]; p.standardOutput = Pipe(); try? p.run(); p.waitUntilExit(); return p.terminationStatus == 1 }
        XCTAssertEqual(m.desk.chosen, .remote)
    }
    /// Refused by the button's action, by the desk and by the list, also while something runs and after a new name.
    func testTheBuiltInSessionsCanNotBeDeletedFromAnywhere() async throws {
        let m = try ready(); defer { m.finish() }; m.desk.session.fit(80, 24); try await until("a prompt") { m.desk.session.state == .prompt }; let pid = try XCTUnwrap(m.desk.session.pty).pid; try m.desk.rename(.local, "Main")
        for id in [TerminalInfo.ID.local, .remote] { XCTAssertThrowsError(try m.desk.remove(id)); m.deleteSession(id); XCTAssertNil(m.dialog); XCTAssertNotNil(m.said); XCTAssertNotNil(m.desk.sessions[id]) }
        m.desk.session.type("sleep 60\r"); try await until("runs") { m.desk.session.state == .running }; m.deleteSession(.local); XCTAssertNil(m.dialog); XCTAssertEqual(m.desk.chosen, .local); XCTAssertEqual(kill(pid, 0), 0, "its shell was not touched"); XCTAssertEqual(try model().desk.list.all.map(\.name), ["Main", "\(HubNames.machine) SSH"])
    }
    func testABlockGoesAlongWhenItsSessionIsDeleted() async throws {
        let m = try ready(); defer { m.finish() }; m.addLocalSession(); let id = m.desk.chosen; m.desk.session.stage(StagedBlock(paste: TerminalPaste("touch one")!, origin: TerminalOrigin(message: "m1", thread: "t", title: "T", name: "N", sent: 0), language: "Zsh")); m.deleteSession(id); XCTAssertEqual(m.desk.session.staged?.paste.text, "touch one")
        m.desk.session.fit(80, 24); try await until("staged there") { m.desk.session.staged?.placed == true }; XCTAssertFalse(FileManager.default.fileExists(atPath: home.appending(path: "one").path))
    }
    func testNothingChangesWhenTheListCanNotBeKept() throws {
        let f = folder.appending(path: "file"); try Data().write(to: f); let d = TerminalDesk(files: LocalFiles(f)) { _ in .local() }; XCTAssertThrowsError(try d.add(.local)); XCTAssertThrowsError(try d.rename(.local, "x")); XCTAssertEqual(d.list, TerminalList()); XCTAssertEqual(d.sessions.count, 2)
    }
    func testWhereAnAddedSSHSessionGoes() throws {
        let m = try model(); m.prefs.localHost = "demo.local"; m.prefs.account = "gardener"; var l = TerminalList()
        let own = try m.terminalLaunch(l.add(.remote)); XCTAssertEqual(own.arguments.last, "demo.local"); XCTAssertTrue(own.arguments.contains("gardener")); let other = try m.terminalLaunch(l.add(.remote, host: "shed.local", account: "sam")); XCTAssertEqual(other.arguments.last, "shed.local"); XCTAssertTrue(other.arguments.contains("sam")); XCTAssertFalse(other.arguments.contains("gardener"))
        XCTAssertFalse(try m.terminalLaunch(l.add(.remote, host: "shed.local")).arguments.contains("gardener")); XCTAssertTrue(try m.terminalLaunch(l.add(.remote, account: "guest")).arguments.contains("guest")); XCTAssertEqual(try m.terminalLaunch(l.add(.local)).path, "/bin/zsh")
        m.prefs.localHost = ""; XCTAssertThrowsError(try m.terminalLaunch(l.add(.remote))); XCTAssertNoThrow(try m.terminalLaunch(l.add(.remote, host: "shed.local")))
    }
}

extension WindowTests {
    /// Made-up sessions, and a prompt with the signs that Powerlevel10k uses.
    func sessions() async throws -> AppModel {
        let m = try await terminal(), h = folder.appending(path: "home")
        let prompt = "%F{8}╭─%f%K{7}%F{0} \u{f179} %K{4}%F{7}\u{e0b0}%F{15} \u{f07c} ~/garden %K{2}%F{4}\u{e0b0}%F{0} \u{f126} main \u{f00c} %k%F{2}\u{e0b0}%f %F{6}\u{e0b6}%K{6}%F{0}\u{f017} 09:12%k%F{6}\u{e0b4}%f\n%F{8}╰─%f%F{2}❯%f "
        m.desk.launch = { _ in try TerminalSessionTests.shell(h, prompt: prompt.replacingOccurrences(of: "\\n", with: "\n")) }; for s in m.desk.sessions.values { s.launch = m.desk.launch }
        try FileManager.default.createDirectory(at: h, withIntermediateDirectories: true)
        try """
        clear
        print -P '%F{5}const%f thirsty %F{6}=%f (bed) %F{5}=>%f bed.wet %F{1}!==%f true && bed.days %F{3}>=%f 2'
        print -P '%F{5}if%f (rows <= 4 && kind === "herb") { bed->water(); }  // 3 != 4, x == y, n <- 1'
        print -P '%F{4}\u{f07c} beds%f  %F{3}\u{e606} plan.py%f  %F{2}\u{e718} water.js%f  %F{6}\u{f489} check.sh%f  %F{1}\u{f023} keys%f  %F{5}\u{f09b} remote%f  \u{f015} home  \u{f0e7} 2 jobs  \u{f013} set up'
        print -P '%K{5}%F{15} \u{f017} 2 min %K{3}%F{5}\u{e0b0}%F{0} \u{f071} 1 note %K{1}%F{3}\u{e0b0}%F{15} \u{f00d} 0 failed %k%F{1}\u{e0b0}%f  %F{4}\u{e0b2}%K{4}%F{0} \u{f240} 98%% %k%f'

        """.write(to: h.appending(path: "signs.sh"), atomically: true, encoding: .utf8)
        let a = try m.desk.add(.local), _ = try m.desk.add(.remote, name: "Greenhouse", host: "greenhouse.local", account: "sam"); try m.desk.rename(a, "Garden logs"); return m
    }
    func testSignsLigaturesAndSessionsInEveryTheme() async throws {
        let font = TerminalFont(installed: TerminalGlyphTests.registeredHostFonts)
        guard font.family != nil else { throw XCTSkip("No Nerd Font is available to the test process") }
        let usual = TerminalGlyphs.shared; TerminalGlyphs.shared = TerminalGlyphs(font)
        let m = try await sessions(); m.desk.live = true; defer { m.desk.close(); TerminalGlyphs.shared = usual }; let a = m.desk.list.all[2].id
        for (look, theme) in Self.looks { for (n, size) in [("", Self.sizes[0].1), ("-smallest", Self.sizes[2].1)] {
            m.setLook(look); m.showTerminal(); m.desk.change(to: a); m.desk.session.reset(); let (win, v) = try await opened(m, size); defer { win.orderOut(nil); win.contentView = nil }; let s = m.desk.session
            try await until("a prompt", v) { s.state == .prompt }; s.type("source ./signs.sh\r"); try await until("printed", v) { s.screen.plain().contains("0 failed") && s.state == .prompt && s.screen.plain().hasSuffix("❯") }; s.type("echo ready -> 'a => b' !== c"); try await until("typed", v) { s.screen.plain().hasSuffix("!== c") }; try await settle(v)
            func shot(_ name: String) throws { let r = bitmap(v); try keep(r, "\(name)-\(theme)\(n)"); XCTAssertEqual(squares(r, m.palette), [], "\(name) \(theme)"); XCTAssertEqual(v.fittingSize, size, "\(name) \(theme)"); XCTAssertEqual(Fits.spills, [], "\(name) \(theme)\(n)") }
            try shot("sessions"); m.desk.startRenaming(a); try await settle(v); try shot("sessions-rename"); m.desk.stopRenaming(); m.desk.form = SSHForm(name: "Orchard", host: "orchard.local"); try await settle(v); try shot("sessions-new-ssh"); m.desk.form = nil
        } }
    }
    /// The same prompt without any Nerd Font, and with a face that has ligatures of its own when HUBVESSA_FONTS names one.
    func testTheSamePromptInOtherFaces() async throws {
        let m = try await sessions(), usual = TerminalGlyphs.shared; m.desk.live = true; defer { m.desk.close(); TerminalGlyphs.shared = usual }; m.showTerminal(); m.desk.change(to: m.desk.list.all[2].id)
        for (name, all) in [("no-nerd-font", [String]())] + TerminalGlyphTests.extra.filter({ $0.contains("JetBrains") }).map({ ("jetbrains", [$0]) }) { for look in [Preferences.Look.dark, .light] {
            TerminalGlyphs.shared = TerminalGlyphs(TerminalFont(installed: all)); m.setLook(look); m.desk.session.reset(); let (win, v) = try await opened(m, Self.sizes[0].1); defer { win.orderOut(nil); win.contentView = nil }; let s = m.desk.session
            try await until("a prompt", v) { s.state == .prompt }; s.type("source ./signs.sh\r"); try await until("printed", v) { s.screen.plain().contains("0 failed") && s.state == .prompt && s.screen.plain().hasSuffix("❯") }; try await settle(v); try keep(bitmap(v), "sessions-\(name)-\(look.rawValue)"); XCTAssertEqual(Fits.spills, [])
        } }
    }
    func testManySessionsFitTheSideList() async throws {
        let m = try await terminal(); for i in 1...14 { try m.desk.add(i % 3 == 0 ? .remote : .local, name: i == 4 ? "A long name that does not fit in the list" : "Bed \(i)") }; m.showTerminal(); m.desk.change(to: m.desk.list.all[9].id); try m.desk.rename(.local, "My everyday terminal with a name")
        m.desk.session.show(.prompt, StagedBlock(paste: TerminalPaste("echo a")!, origin: TerminalOrigin(message: "m", thread: "t", title: "Garden", name: "N", sent: Demo.day.timeIntervalSince1970), language: "Zsh")); m.desk.form = SSHForm(problem: "The address a b is not a Mac's name or number. Put the account in its own field."); try await drawn(m, "sessions-many")
    }
    /// With the buttons and keys a person uses.
    func testSessionsByHand() async throws {
        let m = try await terminal(), h = folder.appending(path: "home"); m.desk.launch = { _ in try TerminalSessionTests.shell(h) }; m.desk.live = true; defer { m.desk.close() }; m.showTerminal(); let (win, v) = try await opened(m, Self.sizes[0].1); defer { win.orderOut(nil); win.contentView = nil }; listen(true); defer { listen(false) }; try await settle(v, 12)
        func has(_ s: String) -> Bool { spoken(v).contains { $0.0 == s } }
        XCTAssertTrue(has("Local zsh can't be deleted")); XCTAssertTrue(has("\(HubNames.machine) SSH can't be deleted")); XCTAssertFalse(has("Delete Local zsh")); XCTAssertFalse(has("Delete \(HubNames.machine) SSH")); XCTAssertTrue(has("Rename Local zsh"))
        try press("+ Local", in: v); try await until("added", v) { m.desk.list.all.count == 3 && m.desk.session.state == .prompt && win.firstResponder is TerminalView }; try await settle(v); let id = m.desk.chosen; XCTAssertTrue(has("Delete Local zsh 2"))
        try press("Rename Local zsh 2", in: v); try await until("the field has the keyboard", v) { win.firstResponder is NSText }; let e = try XCTUnwrap(win.firstResponder as? NSText); e.selectAll(nil); for c in "Logs" { pressed(win, 0, String(c)) }; try await until("typed", v) { m.desk.newName == "Logs" }; pressed(win, 36, "\r"); try await until("kept", v) { m.desk.name(id) == "Logs" && m.desk.renaming == nil }; try await until("back in the terminal", v) { win.firstResponder is TerminalView }
        try await settle(v); try press("Rename Logs", in: v); try await until("again", v) { win.firstResponder is NSText }; pressed(win, 0, "x"); pressed(win, 53, "\u{1b}"); try await until("Esc leaves it", v) { m.desk.renaming == nil }; XCTAssertEqual(m.desk.name(id), "Logs"); try await until("and gives the keyboard back", v) { win.firstResponder is TerminalView }
        try await settle(v); let pid = try XCTUnwrap(m.desk.session.pty).pid; try press("Delete Logs", in: v); try await until("deleted", v) { m.desk.list.all.count == 2 }; XCTAssertEqual(kill(pid, 0), -1); XCTAssertEqual(m.desk.chosen, .remote)
        try await settle(v); try press("+ SSH", in: v); try await until("its fields", v) { m.desk.form != nil && win.firstResponder is NSText }; for c in "Shed" { pressed(win, 0, String(c)) }; try await until("typed", v) { m.desk.form?.name == "Shed" }; pressed(win, 36, "\r"); try await until("added", v) { m.desk.form == nil && m.desk.session.name == "Shed" }
    }
}
