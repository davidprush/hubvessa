// The terminal's screen: its lines, the ones that scrolled away, the cursor, and what moves them. No window and no process.
import Foundation

public struct TerminalModes: Equatable, Sendable {
    public var arrowsForApps = false, autowrap = true, origin = false, insert = false, cursorShown = true
    /// The program at the prompt asked for pastes to be marked, so nothing in one is run.
    public var marksPastes = false
    /// A full-screen program such as an editor is showing.
    public var alternate = false
}
public struct TerminalSpot: Equatable, Comparable, Sendable {
    public var row: Int, column: Int
    public init(_ row: Int, _ column: Int) { self.row = row; self.column = column }
    public static func < (a: TerminalSpot, b: TerminalSpot) -> Bool { (a.row, a.column) < (b.row, b.column) }
}
/// Used from one thread at a time. Rows are counted from the first line ever shown, so a row keeps its number when it scrolls away.
public final class TerminalScreen {
    struct Cursor { var x = 0, y = 0, pen = TerminalCell(), lines = false, origin = false }
    public internal(set) var columns: Int, rows: Int
    public internal(set) var lines: [TerminalLine] = [], history: [TerminalLine] = []
    /// How many of the oldest lines were forgotten.
    public internal(set) var forgotten = 0
    public internal(set) var x = 0, y = 0
    public internal(set) var modes = TerminalModes()
    public internal(set) var title = ""
    /// Goes up each time a prompt asks for marked pastes.
    public internal(set) var prompts = 0
    /// What the terminal has to answer the program. Whoever feeds the screen sends it on.
    public internal(set) var answers: [UInt8] = []
    /// The theme's text and background, for programs that ask for them.
    public var text: UInt32 = 0xffffff, back: UInt32 = 0
    let limit: Int
    var pen = TerminalCell(), atEdge = false, top = 0, bottom = 0, kept = Cursor(), stops: [Bool] = []
    var main: (lines: [TerminalLine], cursor: Cursor)?
    var drawsLines = false, sets = [false, false], set = 0
    var joined: [String] = [], joinedAt: [String: UInt32] = [:]
    var reader = TerminalReader()

    public init(columns: Int = 80, rows: Int = 24, limit: Int = 5000) { self.columns = columns; self.rows = rows; self.limit = limit; clean() }

    /// Back to an empty screen, with nothing remembered.
    public func reset() { forgotten += history.count + lines.count; history = []; joined = []; joinedAt = [:]; reader = TerminalReader(); answers = []; clean() }
    func clean() {
        lines = (0..<rows).map { _ in TerminalLine(cells: Array(repeating: TerminalCell(), count: columns)) }
        x = 0; y = 0; modes = TerminalModes(); pen = TerminalCell(); atEdge = false; top = 0; bottom = rows - 1; kept = Cursor(); main = nil; sets = [false, false]; set = 0; drawsLines = false; title = ""; setStops()
    }
    func setStops() { stops = (0..<columns).map { $0 % 8 == 0 } }

    // MARK: Reading it

    public var first: Int { forgotten }
    public var firstShown: Int { forgotten + history.count }
    public var end: Int { firstShown + lines.count }
    public var cursorRow: Int { firstShown + y }
    public func line(_ row: Int) -> TerminalLine? {
        let i = row - forgotten; guard i >= 0 else { return nil }
        return i < history.count ? history[i] : i - history.count < lines.count ? lines[i - history.count] : nil
    }
    public func string(_ c: TerminalCell) -> String {
        if c.width == 0 || c.code == 0 { return "" }
        if c.code >= 0x110000 { let i = Int(c.code - 0x110000); return i < joined.count ? joined[i] : " " }
        return Unicode.Scalar(c.code).map { String(Character($0)) } ?? " "
    }
    /// The text between two places, the second one not included. Lines that only wrapped are joined again.
    public func text(_ a: TerminalSpot, _ b: TerminalSpot) -> String {
        let (a, b) = a < b ? (a, b) : (b, a); var out = ""
        for r in max(a.row, first)...max(min(b.row, end - 1), first) {
            guard let l = line(r) else { continue }
            let from = r == a.row ? min(a.column, l.cells.count) : 0, to = r == b.row ? min(b.column, l.cells.count) : l.cells.count
            var s = from < to ? l.cells[from..<to].map(string).joined() : ""
            if !l.wraps { while s.last == " " { s.removeLast() } }
            out += s; if r < b.row, !l.wraps { out += "\n" }
        }
        return out
    }
    /// Everything that is kept, or only what is on the screen.
    public func plain(all: Bool = false) -> String { text(TerminalSpot(all ? first : firstShown, 0), TerminalSpot(end - 1, .max)).trimmingCharacters(in: .newlines) }

    /// The prompt on the screen is being given up. The next one says for itself that it marks pastes.
    public func expectPrompt() { modes.marksPastes = false }

    // MARK: Size

    /// Lines keep what a narrower window hides. Shells draw their prompt again by themselves.
    public func resize(columns c: Int, rows r: Int) {
        guard c > 1, r > 1, c != columns || r != rows else { return }
        func fit(_ l: inout [TerminalLine], _ at: inout Int, remembers: Bool) {
            while l.count > r, at < l.count - 1, l.last!.cells.allSatisfy(\.isBlank) { l.removeLast() }
            while l.count > r { let gone = l.removeFirst(); at = max(0, at - 1); if remembers { remember(gone) } }
            for i in l.indices where l[i].cells.count < c { l[i].cells += Array(repeating: TerminalCell(), count: c - l[i].cells.count) }
            while l.count < r { l.append(TerminalLine(cells: Array(repeating: TerminalCell(), count: c))) }
            at = min(at, r - 1)
        }
        if var m = main { fit(&m.lines, &m.cursor.y, remembers: true); m.cursor.x = min(m.cursor.x, c - 1); main = m; fit(&lines, &y, remembers: false) } else { fit(&lines, &y, remembers: true) }
        columns = c; rows = r; x = min(x, c - 1); atEdge = false; top = 0; bottom = r - 1; kept.x = min(kept.x, c - 1); kept.y = min(kept.y, r - 1); setStops()
    }
    func remember(_ l: TerminalLine) {
        history.append(l.trimmed())
        if history.count > limit + limit / 10 { let n = history.count - limit; history.removeFirst(n); forgotten += n }
    }
    public func forgetHistory() { forgotten += history.count; history = [] }

    /// Forgets what scrolled away and puts the cursor's line at the top.
    public func clear() {
        forgetHistory(); guard !modes.alternate, y > 0 else { return }
        forgotten += y; lines.removeFirst(y); lines += (0..<y).map { _ in TerminalLine(cells: Array(repeating: TerminalCell(), count: columns)) }; y = 0
    }

    // MARK: Writing on it

    var blank: TerminalCell { var c = TerminalCell(); c.back = pen.back; return c }
    var blankLine: TerminalLine { TerminalLine(cells: Array(repeating: blank, count: columns)) }

    func put(_ s: Unicode.Scalar) {
        var s = s; if drawsLines, let d = Self.drawing[s.value] { s = d }
        let w = s.value < 0x7f ? 1 : TerminalWidth.of(s)
        let before = atEdge ? x : x - 1
        if w == 0 || before >= 0 && lines[y].cells[before].code >= 0x110000 && string(lines[y].cells[before]).unicodeScalars.last?.value == 0x200d { join(s, at: before); return }
        if atEdge, modes.autowrap { lines[y].wraps = true; x = 0; atEdge = false; down() }
        if w == 2, x == columns - 1 { guard modes.autowrap else { return }; lines[y].cells[x].code = 0; lines[y].wraps = true; x = 0; down() } // the place left over is not text
        if modes.insert { for _ in 0..<w { lines[y].cells.insert(blank, at: x); lines[y].cells.remove(at: columns) } }
        part(x); if w == 2 { part(x + 1) }
        var c = pen; c.code = s.value; c.width = UInt8(w); lines[y].cells[x] = c
        if w == 2 { c.code = 32; c.width = 0; lines[y].cells[x + 1] = c }
        if x + w >= columns { x = columns - 1; atEdge = true } else { x += w }
    }
    /// Writing over half of a wide character removes the other half.
    private func part(_ i: Int) {
        let c = lines[y].cells[i]
        if c.width == 0, i > 0 { lines[y].cells[i - 1].code = 32; lines[y].cells[i - 1].width = 1 }
        if c.width == 2, i + 1 < lines[y].cells.count { lines[y].cells[i + 1].code = 32; lines[y].cells[i + 1].width = 1 }
    }
    private func join(_ s: Unicode.Scalar, at i: Int) {
        guard i >= 0 else { return }
        let i = lines[y].cells[i].width == 0 && i > 0 ? i - 1 : i
        var t = string(lines[y].cells[i]); guard t.unicodeScalars.count < 12 else { return }; t.unicodeScalars.append(s)
        if let n = joinedAt[t] { lines[y].cells[i].code = n } else if joined.count < 20_000 { let n = 0x110000 + UInt32(joined.count); joined.append(t); joinedAt[t] = n; lines[y].cells[i].code = n }
    }
    func down() { if y == bottom { scrollUp(1) } else if y < rows - 1 { y += 1 } }
    func up() { if y == top { scrollDown(1) } else if y > 0 { y -= 1 } }
    func scrollUp(_ n: Int) { for _ in 0..<min(n, bottom - top + 1) { let l = lines.remove(at: top); if top == 0, !modes.alternate { remember(l) }; lines.insert(blankLine, at: bottom) } }
    func scrollDown(_ n: Int) { for _ in 0..<min(n, bottom - top + 1) { lines.remove(at: bottom); lines.insert(blankLine, at: top) } }
    func erase(_ row: Int, _ a: Int, _ b: Int) { // up to b, or with columns or more to the end of the line
        let n = lines[row].cells.count, b = b >= columns ? n : b; guard a < b else { return }
        if a > 0, lines[row].cells[a].width == 0 { lines[row].cells[a - 1].code = 32; lines[row].cells[a - 1].width = 1 }
        if b < n, lines[row].cells[b].width == 0 { lines[row].cells[b].width = 1 }
        for i in a..<b { lines[row].cells[i] = blank }
        if b == n { lines[row].wraps = false }
    }
    func move(_ nx: Int, _ ny: Int) {
        let low = modes.origin ? top : 0, high = modes.origin ? bottom : rows - 1
        x = min(max(nx, 0), columns - 1); y = min(max(ny, low), high); atEdge = false
    }
    func keep() { kept = Cursor(x: x, y: y, pen: pen, lines: drawsLines, origin: modes.origin) }
    func bringBack(_ c: Cursor) { x = min(c.x, columns - 1); y = min(c.y, rows - 1); pen = c.pen; drawsLines = c.lines; modes.origin = c.origin; atEdge = false }
    func showAlternate(_ on: Bool) {
        guard on != modes.alternate else { return }
        if on { main = (lines, Cursor(x: x, y: y, pen: pen, lines: drawsLines, origin: modes.origin)); pen = TerminalCell(); lines = (0..<rows).map { _ in blankLine } }
        else if let m = main { lines = m.lines; bringBack(m.cursor); main = nil }
        modes.alternate = on; top = 0; bottom = rows - 1
    }
    static let drawing: [UInt32: Unicode.Scalar] = Dictionary(uniqueKeysWithValues: zip(UInt32(0x60)...0x7e, "◆▒␉␌␍␊°±␤␋┘┐┌└┼⎺⎻─⎼⎽├┤┴┬│≤≥π≠£·".unicodeScalars))
}
