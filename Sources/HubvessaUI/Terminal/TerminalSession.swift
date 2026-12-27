// One shell and its screen. It starts when its view first has a size, and a block from Messages waits here until the prompt can take it.
import SwiftUI
import HubvessaCore

/// The message a block came from.
struct TerminalOrigin: Equatable { var message: String, thread: String, title: String, name: String, sent: Double }
struct StagedBlock: Equatable {
    let paste: TerminalPaste, origin: TerminalOrigin, language: String
    /// Rows it covers once it is at the prompt. Nil while it waits.
    var rows: ClosedRange<Int>?, column = 0
    var placed: Bool { rows != nil }
}
@MainActor final class TerminalSession: ObservableObject, Identifiable {
    enum State: Equatable { case idle, starting, prompt, running, ended(Int32), blocked(String) }
    /// What it is called and where it goes. Only the desk changes it.
    @Published var info: TerminalInfo
    let screen = TerminalScreen()
    nonisolated let id: TerminalInfo.ID
    var kind: TerminalInfo.Kind { info.kind }
    var name: String { info.name }
    @Published private(set) var state = State.idle
    @Published private(set) var staged: StagedBlock?
    /// Asks the view to draw again.
    var draw: () -> Void = {}
    var launch: (TerminalInfo) throws -> TerminalLaunch
    /// Off in tests and pictures unless they turn it on, so only the app itself starts shells.
    var live: () -> Bool
    private(set) var pty: PTY?
    private var run = 0, sized = false, typedAt = -1, settling: Task<Void, Never>?, readySince: Date?, measured = 0
    /// How long the prompt has to be quiet before a block is put there.
    static let quiet = 0.15

    init(_ info: TerminalInfo, live: @escaping () -> Bool, launch: @escaping (TerminalInfo) throws -> TerminalLaunch) { self.info = info; id = info.id; self.live = live; self.launch = launch }
    deinit { pty?.stop() }

    // MARK: Running

    /// Called whenever the view has a new size. The first one starts the shell.
    func fit(_ columns: Int, _ rows: Int) {
        guard columns >= 20, rows >= 4 else { return }
        sized = true
        if columns != screen.columns || rows != screen.rows { screen.resize(columns: columns, rows: rows); pty?.resize(columns: columns, rows: rows); draw() }
        if state == .idle { start() }
    }
    /// The tab was opened again: Settings may have changed since ssh could not be started.
    func looked() { if case .blocked = state { state = .idle }; if sized { fit(screen.columns, screen.rows) } }
    func start() {
        guard live(), pty == nil, sized else { return }
        run += 1; let mine = run
        do {
            let l = try launch(info)
            state = .starting
            pty = try PTY(l, columns: screen.columns, rows: screen.rows) { b in
                // Waits for the window, so a command that prints without end is slowed down instead of filling memory.
                DispatchQueue.main.sync { MainActor.assumeIsolated { [weak self] in if self?.run == mine { self?.take(b) } } }
            } ended: { code in DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in if self?.run == mine { self?.over(code) } } } }
        } catch { state = .blocked(error.localizedDescription) }
    }
    /// Ends the shell. What it still prints is not shown.
    func end() { run += 1; pty?.stop(); forget() }
    func endAndWait() { run += 1; pty?.stopAndWait(); forget() }
    private func forget() { pty = nil; settling?.cancel(); readySince = nil; typedAt = -1; staged = nil; state = .idle; screen.reset(); draw() }
    /// A new shell. A block that is still waiting goes to it; one that was already at the prompt goes away with the prompt.
    func reset() { let w = staged.flatMap { $0.placed ? nil : $0 }; end(); staged = w; start() }

    private func over(_ code: Int32) {
        pty = nil; settling?.cancel(); readySince = nil; if staged?.placed == true { staged = nil }
        screen.feed("\u{1b}[?1049l\u{1b}[?2004l\u{1b}[?25l\u{1b}[0m"); state = .ended(code); draw()
    }
    /// Text a program printed. Also used to draw made-up screens.
    func take(_ b: [UInt8]) {
        screen.feed(b)
        let a = screen.takeAnswers(); if !a.isEmpty { pty?.write(a) }
        look(); draw()
        if staged != nil || state == .starting { settle() }
    }
    private func look() {
        guard pty != nil else { return }
        let next: State = atPrompt ? .prompt : screen.modes.alternate || screen.prompts > 0 || kind == .remote ? .running : .starting // ssh has said something, and may be asking
        if next != state { state = next }
    }
    /// A prompt that takes pastes as text is showing, and nothing runs in front of it.
    var atPrompt: Bool { pty != nil && screen.modes.marksPastes && !screen.modes.alternate && (kind == .remote || pty!.shellInFront) }
    /// Something would be lost by ending it.
    var busy: Bool { pty != nil && !atPrompt && (screen.prompts > 0 || state == .running) }

    // MARK: Typing

    func type(_ b: [UInt8]) {
        guard let pty, !b.isEmpty else { if case .ended = state, b == [0x0d] { reset() }; return }
        if staged?.placed == true, b.contains(0x0d) || b == [TerminalKeys.interrupt] { staged = nil }
        typedAt = b.contains(0x0d) || b == [TerminalKeys.interrupt] ? -1 : screen.prompts
        pty.write(b)
    }
    func type(_ s: String) { type(Array(s.utf8)) }
    /// ⌘V. Where the prompt marks pastes nothing in the text is run; elsewhere it arrives as if typed, as in any terminal.
    func paste(_ s: String) {
        guard let p = TerminalPaste(s) else { return }
        if screen.modes.marksPastes { type(p.bytes) } else { type(p.text.replacingOccurrences(of: "\n", with: "\r")) }
    }
    func interrupt() { type([TerminalKeys.interrupt]) }
    /// ⌘K. The shell draws its prompt again at the top, with what is typed there. A look that was already on its way would come before that, so it is put off.
    func clear() {
        if atPrompt { if let r = staged?.rows { measured = screen.cursorRow - r.lowerBound + 1; settling?.cancel(); readySince = nil }; screen.forgetHistory(); pty?.write([TerminalKeys.redraw]) } else { screen.clear() }
        draw()
    }

    // MARK: A block from Messages

    /// Puts a block at the prompt, without a return, as soon as there is a prompt that takes it as text. It is never run from here.
    func stage(_ b: StagedBlock) {
        let old = staged; var b = b; b.rows = nil; staged = b
        // A block or words already at the prompt would run into the new one, so that line is given up first, as ⌃C does.
        if atPrompt, old?.placed == true || typedAt == screen.prompts { freshPrompt() }
        if state == .idle { start() }
        settle()
    }
    private func freshPrompt() { typedAt = -1; screen.expectPrompt(); readySince = nil; pty?.write([TerminalKeys.interrupt]); look() }
    /// Takes the block away: from the prompt with ⌃C, which runs nothing, or before it got there.
    func clearPrompt() {
        guard let s = staged else { return }
        if s.placed, atPrompt { freshPrompt() }
        staged = nil; draw()
    }
    /// Waits until the prompt has been drawn, then looks again.
    private func settle() {
        settling?.cancel()
        let ready = atPrompt; if !ready { readySince = nil } else if readySince == nil { readySince = Date() }
        // A prompt that keeps drawing itself is quiet enough after a second.
        let wait = readySince.map { min(Self.quiet, max(0, 1 + $0.timeIntervalSinceNow)) } ?? Self.quiet
        settling = Task { [weak self] in try? await Task.sleep(for: .seconds(wait)); if !Task.isCancelled { self?.settled() } }
    }
    private func settled() {
        look(); guard var s = staged else { return }
        if let r = s.rows {
            var from = min(r.lowerBound, screen.cursorRow); if measured > 0 { from = max(screen.firstShown, screen.cursorRow - measured + 1); measured = 0 }
            let to = max(screen.cursorRow, measuredEnd(r, from)); if from...to != r { s.rows = from...to; staged = s; draw() }
        } else if atPrompt, let pty {
            s.rows = screen.cursorRow...screen.cursorRow; s.column = screen.x; staged = s; typedAt = screen.prompts
            pty.write(s.paste.bytes); draw()
        }
    }
    private func measuredEnd(_ r: ClosedRange<Int>, _ from: Int) -> Int { from == r.lowerBound && r.upperBound < screen.end ? r.upperBound : from }

    /// For pictures: a block that looks as if it were at the prompt.
    func show(_ s: State, _ b: StagedBlock? = nil) { state = s; staged = b }
}
