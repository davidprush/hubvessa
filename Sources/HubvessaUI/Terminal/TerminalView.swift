// Draws the terminal's screen and gives it the keyboard. Plain AppKit and Core Text.
import SwiftUI
import AppKit
import HubvessaCore

@MainActor struct TerminalFont {
    let plain, bold, italic, both: NSFont, cell: CGSize, rise: CGFloat
    /// macOS's own monospaced face. The signs that some prompts use come from a Nerd Font when one is installed.
    init(_ size: CGFloat = 12.5) {
        func face(_ w: NSFont.Weight, slanted: Bool = false) -> NSFont {
            var d = NSFont.monospacedSystemFont(ofSize: size, weight: w).fontDescriptor; if slanted { d = d.withSymbolicTraits(d.symbolicTraits.union(.italic)) }
            return NSFont(descriptor: d.addingAttributes([.cascadeList: Self.signs]), size: size) ?? .monospacedSystemFont(ofSize: size, weight: w)
        }
        plain = face(.regular); bold = face(.bold); italic = face(.regular, slanted: true); both = face(.bold, slanted: true)
        var g = CGGlyph(), c: UniChar = 0x30, a = CGSize.zero; CTFontGetGlyphsForCharacters(plain, &c, &g, 1); CTFontGetAdvancesForGlyphs(plain, .horizontal, &g, &a, 1)
        let up = CTFontGetAscent(plain), low = CTFontGetDescent(plain)
        cell = CGSize(width: a.width, height: ceil(up + low + CTFontGetLeading(plain)) + 2); rise = ((cell.height - up - low) / 2 + up).rounded()
    }
    static let shared = TerminalFont()
    private static let signs: [NSFontDescriptor] = {
        let all = NSFontManager.shared.availableFontFamilies
        let nerd = ["MesloLGS NF", "MesloLGS Nerd Font Mono", "JetBrainsMono Nerd Font Mono", "Symbols Nerd Font Mono"].first(where: all.contains) ?? all.first { $0.contains("Nerd Font Mono") } ?? all.first { $0.contains("Nerd Font") }
        return nerd.map { [NSFontDescriptor(fontAttributes: [.family: $0])] } ?? []
    }()
    func of(_ s: TerminalStyle) -> NSFont { s.contains(.bold) ? (s.contains(.italic) ? both : bold) : s.contains(.italic) ? italic : plain }
}

final class TerminalView: NSView, @preconcurrency NSTextInputClient {
    let session: TerminalSession, font = TerminalFont.shared
    var theme: TerminalTheme { didSet { if theme != oldValue { colours(); needsDisplay = true } } }
    /// Pictures draw the cursor as in the front window.
    var bright = false { didSet { if bright != oldValue { needsDisplay = true } } }
    /// Off while a dialog or the quick switcher is open, so no key reaches the shell behind it.
    var accepting = true
    var focusChanged: (Bool) -> Void = { _ in }, switcher: () -> Void = {}
    var asked = -1
    private var back = 0 { didSet { if back != oldValue { needsDisplay = true } } } // how many lines up from the end
    private var pick: (from: TerminalSpot, to: TerminalSpot)?, unit = 1, wheel: CGFloat = 0, marked = "", watch: [any NSObjectProtocol] = [], keys: Any?
    static let pad: CGFloat = 10

    init(_ s: TerminalSession, _ t: TerminalTheme) {
        session = s; theme = t; super.init(frame: .zero)
        wantsLayer = true; layerContentsRedrawPolicy = .onSetNeedsDisplay; colours()
        s.draw = { [weak self] in self?.changed() }
        setAccessibilityElement(true); setAccessibilityRole(.textArea); setAccessibilityLabel("Terminal, " + TerminalDesk.name(s.kind))
    }
    required init?(coder: NSCoder) { nil }
    private func colours() { session.screen.text = theme.text; session.screen.back = theme.back }
    private func changed() { back = min(back, session.screen.history.count); if let p = pick, p.from.row < session.screen.first || p.to.row < session.screen.first { pick = nil }; needsDisplay = true }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { accepting }
    override var needsPanelToBecomeKey: Bool { true }
    override func accessibilityValue() -> Any? { session.screen.plain() }
    override func becomeFirstResponder() -> Bool { focusChanged(true); needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { focusChanged(false); unmarkText(); needsDisplay = true; return true }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); watch.forEach(NotificationCenter.default.removeObserver); watch = []; if let keys { NSEvent.removeMonitor(keys) }; keys = nil
        guard let window else { focusChanged(false); return }
        for n in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] { watch.append(NotificationCenter.default.addObserver(forName: n, object: window, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.needsDisplay = true } }) }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.shortcut(e) == true ? nil : e }
        later { $0.session.looked(); $0.fit() }
    }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); needsDisplay = true; later { $0.fit() } }
    /// A new size is told once the window is done drawing, because it can start the shell and change what is shown.
    private func later(_ act: @escaping @MainActor (TerminalView) -> Void) { DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { if let self, self.window != nil { act(self) } } } }
    private func fit() { session.fit(Int((bounds.width - 2 * Self.pad) / font.cell.width), Int((bounds.height - 2 * Self.pad + 4) / font.cell.height)); needsDisplay = true }

    // MARK: Drawing

    private var topRow: Int { session.screen.firstShown - back }
    private var hasKeys: Bool { bright || window?.isKeyWindow == true && window?.firstResponder === self }
    override func draw(_ dirty: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let s = session.screen, w = font.cell.width, h = font.cell.height
        c.setFillColor(TerminalTheme.ink(theme.back)); c.fill(bounds)
        c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        let block = session.staged?.rows, from = session.staged?.column ?? 0
        if let block {
            let a = max(block.lowerBound, topRow), z = min(block.upperBound, topRow + s.rows - 1)
            if a <= z {
                let r = CGRect(x: Self.pad - 5, y: Self.pad + CGFloat(a - topRow) * h - 1, width: bounds.width - 2 * Self.pad + 10, height: CGFloat(z - a + 1) * h + 2)
                c.setFillColor(TerminalTheme.ink(theme.cursor, theme.staged)); c.fill(r); c.setFillColor(TerminalTheme.ink(theme.cursor)); c.fill(CGRect(x: r.minX, y: r.minY, width: 2.5, height: r.height))
            }
        }
        for v in 0..<s.rows {
            let row = topRow + v; guard let l = s.line(row) else { continue }
            let y = Self.pad + CGFloat(v) * h, chosen = selected(row, l.cells.count)
            var i = 0; let n = min(l.cells.count, s.columns)
            while i < n {
                let cell = l.cells[i]; var j = i + 1; let single = cell.code >= 0x7f || cell.width != 1
                if !single { while j < n, l.cells[j].code < 0x7f, l.cells[j].width == 1, l.cells[j].ink == cell.ink, l.cells[j].back == cell.back, l.cells[j].style == cell.style { j += 1 } } else if cell.width == 2 { j = min(i + 2, n) }
                // zsh turns pasted text around to show it; here the band behind the block does that.
                var style = cell.style; if let block, block.contains(row), row > block.lowerBound || i >= from { style.remove(.inverse) }
                var ink = cell.ink.rgb(theme.ansi, usual: theme.text), ground = cell.back.rgb(theme.ansi, usual: theme.back); let turned = style.contains(.inverse); if turned { swap(&ink, &ground) }
                let box = CGRect(x: Self.pad + CGFloat(i) * w, y: y, width: CGFloat(j - i) * w, height: h)
                if turned || cell.back != .usual { c.setFillColor(TerminalTheme.ink(ground)); c.fill(box) }
                if !style.contains(.hidden) {
                    let t = l.cells[i..<j].map(s.string).joined()
                    if t.contains(where: { $0 != " " }) { put(t, font.of(style), TerminalTheme.ink(ink, style.contains(.dim) ? 0.6 : 1), box.minX, y, c) }
                    if !style.isDisjoint(with: [.underline, .strike]) { c.setFillColor(TerminalTheme.ink(ink)); if style.contains(.underline) { c.fill(CGRect(x: box.minX, y: y + font.rise + 2, width: box.width, height: 1)) }; if style.contains(.strike) { c.fill(CGRect(x: box.minX, y: y + font.rise - 4, width: box.width, height: 1)) } }
                }
                i = j
            }
            if let r = chosen { c.setFillColor(TerminalTheme.ink(theme.cursor, theme.picked)); c.fill(CGRect(x: Self.pad + CGFloat(r.lowerBound) * w, y: y, width: CGFloat(r.count) * w, height: h)) }
        }
        let at = s.cursorRow - topRow
        if s.modes.cursorShown, (0..<s.rows).contains(at), session.state != .idle {
            let box = CGRect(x: Self.pad + CGFloat(s.x) * w, y: Self.pad + CGFloat(at) * h, width: w, height: h)
            if !marked.isEmpty { // an input method is still putting a character together
                let wide = CGFloat(marked.unicodeScalars.reduce(0) { $0 + ($1.properties.isIdeographic ? 2 : 1) }) * w
                c.setFillColor(TerminalTheme.ink(theme.back)); c.fill(CGRect(x: box.minX, y: box.minY, width: wide, height: h)); put(marked, font.plain, TerminalTheme.ink(theme.text), box.minX, box.minY, c); c.setFillColor(TerminalTheme.ink(theme.cursor)); c.fill(CGRect(x: box.minX, y: box.maxY - 2, width: wide, height: 1.5))
            } else if hasKeys {
                c.setFillColor(TerminalTheme.ink(theme.cursor)); c.fill(box)
                if let l = s.line(s.cursorRow), s.x < l.cells.count, l.cells[s.x].code != 32 { put(s.string(l.cells[s.x]), font.of(l.cells[s.x].style), TerminalTheme.ink(theme.onCursor), box.minX, box.minY, c) }
            } else { c.setStrokeColor(TerminalTheme.ink(theme.cursor)); c.setLineWidth(1); c.stroke(box.insetBy(dx: 0.5, dy: 0.5)) }
        }
        if back > 0 { // where in the kept lines this is
            let whole = CGFloat(s.history.count + s.rows), room = bounds.height - 8, tall = max(24, room * CGFloat(s.rows) / whole), y = 4 + (room - tall) * CGFloat(s.history.count - back) / CGFloat(max(1, s.history.count))
            c.setFillColor(TerminalTheme.ink(theme.text, 0.35)); c.addPath(CGPath(roundedRect: CGRect(x: bounds.width - 8, y: y, width: 5, height: tall), cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)); c.fillPath()
        }
    }
    private func put(_ t: String, _ f: NSFont, _ ink: CGColor, _ x: CGFloat, _ y: CGFloat, _ c: CGContext) {
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.font: f, .init(kCTForegroundColorAttributeName as String): ink, .ligature: 0]))
        c.textPosition = CGPoint(x: x, y: y + font.rise); CTLineDraw(l, c)
    }

    // MARK: Keys

    override func keyDown(with e: NSEvent) {
        guard accepting else { return }
        let f = e.modifierFlags, shift = f.contains(.shift), option = f.contains(.option), control = f.contains(.control)
        if hasMarkedText() { interpretKeyEvents([e]); return }
        if let k = TerminalKey(code: e.keyCode), !f.contains(.command) {
            if shift, k == .pageUp || k == .pageDown { scroll(k == .pageUp ? session.screen.rows - 1 : 1 - session.screen.rows); return }
            type(k.bytes(shift: shift, option: option, control: control, forApps: session.screen.modes.arrowsForApps)); return
        }
        if control, let c = e.charactersIgnoringModifiers?.first, let b = TerminalKeys.control(c) { type([b]); return }
        // A plain letter goes straight to the shell, so holding its key repeats it. Accents and input methods go through macOS.
        if let t = e.characters, t.utf8.count == 1, let b = t.utf8.first, (0x20..<0x7f).contains(b), inputContext?.selectedKeyboardInputSource?.hasPrefix("com.apple.keylayout.") ?? true { type([b]); return }
        interpretKeyEvents([e])
    }
    private func type(_ b: [UInt8]) { back = 0; pick = nil; session.type(b) }
    /// Seen before the menus, and only while the terminal has the keyboard. True when the key was used.
    func shortcut(_ e: NSEvent) -> Bool {
        guard accepting, let window, e.window === window, window.firstResponder === self else { return false }
        let f = e.modifierFlags.intersection([.command, .option, .control, .shift]), c = e.charactersIgnoringModifiers?.lowercased()
        if f == .command {
            if c == "k" { clear(); return true }
            switch e.keyCode { case 123: type([0x01]); return true; case 124: type([0x05]); return true; case 51: type([0x15]); return true; default: break }
        }
        if f == [.command, .shift], c == "k" { switcher(); return true }
        return false
    }
    func clear() { back = 0; pick = nil; session.clear() }

    // What macOS's text input needs.
    func insertText(_ s: Any, replacementRange: NSRange) { marked = ""; let t = (s as? NSAttributedString)?.string ?? s as? String ?? ""; type(Array(t.unicodeScalars.filter { $0.value >= 0x20 && !(0x7f...0x9f).contains($0.value) }.map(String.init).joined().utf8)) }
    override func doCommand(by s: Selector) {}
    func setMarkedText(_ s: Any, selectedRange: NSRange, replacementRange: NSRange) { marked = (s as? NSAttributedString)?.string ?? s as? String ?? ""; needsDisplay = true }
    func unmarkText() { if !marked.isEmpty { marked = ""; needsDisplay = true } }
    func hasMarkedText() -> Bool { !marked.isEmpty }
    func markedRange() -> NSRange { marked.isEmpty ? NSRange(location: NSNotFound, length: 0) : NSRange(location: 0, length: marked.utf16.count) }
    func selectedRange() -> NSRange { NSRange(location: 0, length: 0) }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func attributedSubstring(forProposedRange r: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func characterIndex(for p: NSPoint) -> Int { 0 }
    func firstRect(forCharacterRange r: NSRange, actualRange: NSRangePointer?) -> NSRect {
        let s = session.screen, b = CGRect(x: Self.pad + CGFloat(s.x) * font.cell.width, y: Self.pad + CGFloat(s.cursorRow - topRow) * font.cell.height, width: font.cell.width, height: font.cell.height)
        return window?.convertToScreen(convert(b, to: nil)) ?? .zero
    }

    // MARK: Copy, paste and the mouse

    var picked: String? { pick.flatMap { $0.from == $0.to ? nil : session.screen.text($0.from, $0.to) }.flatMap { $0.isEmpty ? nil : $0 } }
    @objc func copy(_ sender: Any?) { if let t = picked { Clip.copy(t) } }
    @objc func paste(_ sender: Any?) { if accepting, let t = NSPasteboard.general.string(forType: .string) { back = 0; session.paste(t) } }
    override func selectAll(_ sender: Any?) { let s = session.screen; pick = (TerminalSpot(s.first, 0), TerminalSpot(s.cursorRow, s.columns)); needsDisplay = true }
    @objc func validateMenuItem(_ i: NSMenuItem) -> Bool { i.action == #selector(copy(_:)) ? picked != nil : i.action == #selector(paste(_:)) ? session.pty != nil : true }
    private func selected(_ row: Int, _ count: Int) -> Range<Int>? {
        guard let p = pick, p.from != p.to else { return nil }; let a = min(p.from, p.to), b = max(p.from, p.to); guard (a.row...b.row).contains(row) else { return nil }
        let x = row == a.row ? a.column : 0, z = row == b.row ? b.column : session.screen.columns; return x < z ? x..<z : nil
    }
    private func spot(_ e: NSEvent) -> TerminalSpot {
        let p = convert(e.locationInWindow, from: nil), s = session.screen
        return TerminalSpot(min(max(topRow + Int(floor((p.y - Self.pad) / font.cell.height)), s.first), s.end - 1), min(max(Int(((p.x - Self.pad) / font.cell.width).rounded()), 0), s.columns))
    }
    /// The word or line around a place.
    private func around(_ p: TerminalSpot) -> (TerminalSpot, TerminalSpot) {
        guard unit > 1, let l = session.screen.line(p.row) else { return (p, p) }
        if unit > 2 { return (TerminalSpot(p.row, 0), TerminalSpot(p.row, session.screen.columns)) }
        func word(_ i: Int) -> Bool { l.cells.indices.contains(i) && session.screen.string(l.cells[i]).unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "-_./~+:@%=".unicodeScalars.contains($0) } }
        var a = min(p.column, max(0, l.cells.count - 1)), b = a; guard word(a) else { return (TerminalSpot(p.row, a), TerminalSpot(p.row, a + 1)) }
        while word(a - 1) { a -= 1 }; while word(b) { b += 1 }; return (TerminalSpot(p.row, a), TerminalSpot(p.row, b))
    }
    private var held: (TerminalSpot, TerminalSpot)?
    override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self); unit = min(e.clickCount, 3); let r = around(spot(e)); held = r; pick = (r.0, r.1); needsDisplay = true }
    override func mouseDragged(with e: NSEvent) {
        guard let held else { return }
        let y = convert(e.locationInWindow, from: nil).y; if y < 0 { scroll(1) } else if y > bounds.height { scroll(-1) }
        let r = around(spot(e)); pick = r.0 < held.0 ? (held.1, r.0) : (held.0, max(r.1, held.1)); if unit == 1 { pick = (held.0, r.0) }; needsDisplay = true
    }
    override func menu(for e: NSEvent) -> NSMenu? {
        let m = NSMenu(); m.addItem(withTitle: "Copy", action: #selector(copy(_:)), keyEquivalent: ""); m.addItem(withTitle: "Paste", action: #selector(paste(_:)), keyEquivalent: ""); m.addItem(withTitle: "Select All", action: #selector(selectAll(_:)), keyEquivalent: ""); m.items.forEach { $0.target = self }; return m
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .iBeam) }
    private func scroll(_ n: Int) { back = min(max(back + n, 0), session.screen.history.count) }
    override func scrollWheel(with e: NSEvent) {
        wheel += e.hasPreciseScrollingDeltas ? e.scrollingDeltaY / font.cell.height : e.scrollingDeltaY * 3
        let n = Int(wheel); guard n != 0 else { return }; wheel -= CGFloat(n)
        // A full-screen program keeps no lines, so it gets the arrow keys, as in other terminals.
        if session.screen.modes.alternate { if accepting { let k: TerminalKey = n > 0 ? .up : .down; session.type(Array(repeating: k.bytes(forApps: session.screen.modes.arrowsForApps), count: min(abs(n), 20)).flatMap { $0 }) } } else { scroll(n) }
    }
}
struct TerminalSurface: NSViewRepresentable {
    @ObservedObject var desk: TerminalDesk
    let session: TerminalSession, theme: TerminalTheme, accepting: Bool, bright: Bool, switcher: () -> Void
    func makeNSView(context: Context) -> TerminalView { let v = TerminalView(session, theme); v.asked = desk.asked - 1; updateNSView(v, context: context); return v }
    func updateNSView(_ v: TerminalView, context: Context) {
        v.theme = theme; v.bright = bright; v.switcher = switcher
        v.focusChanged = { [weak desk] on in DispatchQueue.main.async { MainActor.assumeIsolated { if desk?.focused != on { desk?.focused = on } } } }
        let returned = accepting && !v.accepting; v.accepting = accepting
        if !accepting { if let w = v.window, w.firstResponder === v { w.makeFirstResponder(nil) } }
        else if returned || v.asked != desk.asked { v.asked = desk.asked; DispatchQueue.main.async { [weak v] in if let v, v.accepting { v.window?.makeFirstResponder(v) } } }
    }
    static func dismantleNSView(_ v: TerminalView, coordinator: ()) { v.focusChanged(false); v.session.draw = {} }
}
