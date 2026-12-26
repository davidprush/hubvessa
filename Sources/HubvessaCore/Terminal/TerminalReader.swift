// Reads what a program prints: text, line ends, colours and cursor moves, as xterm understands them.
import Foundation

/// Where in a sequence the reader is.
struct TerminalReader {
    enum State { case text, escape, choose, skip, control, string, stringEnd }
    var state = State.text, need = 0, held: UInt32 = 0
    var numbers: [Int] = [], sub: [Bool] = [], digits = false, mark: UInt8 = 0, middle: UInt8 = 0
    var kind: UInt8 = 0, body: [UInt8] = [], slot = 0
}
extension TerminalScreen {
    public func feed(_ bytes: some Sequence<UInt8>) { for b in bytes { step(b) } }
    public func feed(_ s: String) { feed(Array(s.utf8)) }
    /// What has to be sent back to the program, once.
    public func takeAnswers() -> [UInt8] { defer { answers = [] }; return answers }

    private func step(_ b: UInt8) {
        switch reader.state {
        case .text:
            if reader.need > 0 {
                if b & 0xc0 == 0x80 { reader.held = reader.held << 6 | UInt32(b & 0x3f); reader.need -= 1; if reader.need == 0, !(0x80...0x9f).contains(reader.held) { put(Unicode.Scalar(reader.held) ?? "\u{fffd}") }; return }
                reader.need = 0; put("\u{fffd}")
            }
            if b < 0x20 || b == 0x7f { single(b) }
            else if b < 0x80 { put(Unicode.Scalar(b)) }
            else if b & 0xe0 == 0xc0 { reader.held = UInt32(b & 0x1f); reader.need = 1 }
            else if b & 0xf0 == 0xe0 { reader.held = UInt32(b & 0x0f); reader.need = 2 }
            else if b & 0xf8 == 0xf0 { reader.held = UInt32(b & 0x07); reader.need = 3 }
            else { put("\u{fffd}") }
        case .escape: escape(b)
        case .choose: if b >= 0x20 { reader.state = .text; if reader.slot < 2 { sets[reader.slot] = b == UInt8(ascii: "0"); drawsLines = sets[set] } } else { single(b) }
        case .skip: reader.state = .text
        case .control: control(b)
        case .string:
            switch b {
            case 0x07 where reader.kind == UInt8(ascii: "]"): finishString(); reader.state = .text
            case 0x1b: reader.state = .stringEnd
            case 0x18, 0x1a: reader.state = .text
            default: if reader.body.count < 4096 { reader.body.append(b) }
            }
        case .stringEnd: finishString(); if b == UInt8(ascii: "\\") { reader.state = .text } else { reader.state = .escape; escape(b) }
        }
    }
    private func single(_ b: UInt8) {
        switch b {
        case 0x08: if x > 0 { x -= 1 }; atEdge = false
        case 0x09: atEdge = false; repeat { x += 1 } while x < columns - 1 && !stops[x]; x = min(x, columns - 1)
        case 0x0a, 0x0b, 0x0c: atEdge = false; down()
        case 0x0d: x = 0; atEdge = false
        case 0x0e, 0x0f: set = b == 0x0e ? 1 : 0; drawsLines = sets[set]
        case 0x18, 0x1a: reader.state = .text
        case 0x1b: reader.state = .escape
        default: break
        }
    }
    private func escape(_ b: UInt8) {
        reader.state = .text
        switch Unicode.Scalar(b) {
        case "[": reader.numbers = []; reader.sub = []; reader.digits = false; reader.mark = 0; reader.middle = 0; reader.state = .control
        case "]", "P", "X", "^", "_": reader.kind = b; reader.body = []; reader.state = .string
        case "(", ")", "*", "+": reader.slot = Int(b) - 0x28; reader.state = .choose
        case "#", "%", " ": reader.state = .skip
        case "7": keep()
        case "8": bringBack(kept)
        case "D": atEdge = false; down()
        case "E": x = 0; atEdge = false; down()
        case "H": stops[x] = true
        case "M": atEdge = false; up()
        case "Z": answer("\u{1b}[?62;22c")
        case "c": let n = prompts; forgetHistory(); clean(); prompts = n
        case "\u{1b}": reader.state = .escape
        default: if b < 0x20 { single(b) }
        }
    }
    private func finishString() {
        guard reader.kind == UInt8(ascii: "]") else { return }
        let s = String(decoding: reader.body, as: UTF8.self), cut = s.firstIndex(of: ";") ?? s.endIndex, code = s[..<cut], rest = cut < s.endIndex ? String(s[s.index(after: cut)...]) : ""
        switch code { // the clipboard, links and everything else a program could ask for are left alone
        case "0", "2": title = String(String.UnicodeScalarView(rest.unicodeScalars.filter { $0.value >= 0x20 && !(0x7f...0x9f).contains($0.value) }.prefix(120)))
        case "10", "11": if rest == "?" { let c = code == "10" ? text : back; answer("\u{1b}]\(code);rgb:" + [16, 8, 0].map { let v = c >> $0 & 255; return String(format: "%02x%02x", v, v) }.joined(separator: "/") + "\u{1b}\\") }
        default: break
        }
    }
    private func answer(_ s: String) { if answers.count < 4096 { answers += Array(s.utf8) } }

    private func control(_ b: UInt8) {
        switch b {
        case 0x30...0x39:
            if !reader.digits { if reader.numbers.isEmpty { reader.numbers = [0]; reader.sub = [false] }; reader.digits = true }
            reader.numbers[reader.numbers.count - 1] = min(reader.numbers.last! * 10 + Int(b - 0x30), 65535)
        case 0x3a, 0x3b:
            if reader.numbers.isEmpty { reader.numbers = [0]; reader.sub = [false] }
            guard reader.numbers.count < 32 else { return }
            reader.numbers.append(0); reader.sub.append(b == 0x3a); reader.digits = true
        case 0x3c...0x3f: reader.mark = b
        case 0x20...0x2f: reader.middle = b
        case 0x40...0x7e: reader.state = .text; run(Unicode.Scalar(b))
        case 0x7f...: break
        default: single(b)
        }
    }
    private func run(_ c: Unicode.Scalar) {
        func n(_ i: Int, _ none: Int = 1) -> Int { i < reader.numbers.count && reader.numbers[i] > 0 ? reader.numbers[i] : none }
        let mark = Unicode.Scalar(reader.mark), middle = Unicode.Scalar(reader.middle)
        guard reader.middle == 0 else { if middle == "!", c == "p" { modes.insert = false; modes.origin = false; modes.autowrap = true; modes.cursorShown = true; modes.arrowsForApps = false; top = 0; bottom = rows - 1; pen = TerminalCell() }; return }
        if mark == "?" { if c == "h" || c == "l" { for m in reader.numbers { mode(m, c == "h") } }; if c == "J" || c == "K" { reader.mark = 0; run(c) }; return }
        if mark == ">" { if c == "c" { answer("\u{1b}[>1;10;0c") }; return }
        guard reader.mark == 0 else { return }
        switch c {
        case "@": let k = min(n(0), columns - x); lines[y].cells.insert(contentsOf: Array(repeating: blank, count: k), at: x); lines[y].cells.removeSubrange(columns..<columns + k); atEdge = false
        case "P": let k = min(n(0), columns - x); lines[y].cells.removeSubrange(x..<x + k); lines[y].cells.insert(contentsOf: Array(repeating: blank, count: k), at: columns - k); atEdge = false
        case "A": let low = y >= top ? top : 0; y = max(low, y - n(0)); atEdge = false
        case "B", "e": let high = y <= bottom ? bottom : rows - 1; y = min(high, y + n(0)); atEdge = false
        case "C", "a": x = min(columns - 1, x + n(0)); atEdge = false
        case "D": x = max(0, x - n(0)); atEdge = false
        case "E": x = 0; y = min(y <= bottom ? bottom : rows - 1, y + n(0)); atEdge = false
        case "F": x = 0; y = max(y >= top ? top : 0, y - n(0)); atEdge = false
        case "G", "\u{60}": x = min(columns, n(0)) - 1; atEdge = false
        case "H", "f": move(n(1) - 1, n(0) - 1 + (modes.origin ? top : 0))
        case "d": move(x, n(0) - 1 + (modes.origin ? top : 0))
        case "I": for _ in 0..<min(n(0), columns) { single(9) }
        case "Z": for _ in 0..<min(n(0), columns) where x > 0 { repeat { x -= 1 } while x > 0 && !stops[x] }; atEdge = false
        case "J":
            switch n(0, 0) {
            case 0: erase(y, x, columns); for r in y + 1..<max(rows, y + 1) { erase(r, 0, columns) }
            case 1: for r in 0..<y { erase(r, 0, columns) }; erase(y, 0, x + 1)
            case 2: for r in 0..<rows { erase(r, 0, columns) }
            case 3: if !modes.alternate { forgetHistory() }
            default: break
            }
            atEdge = false
        case "K": switch n(0, 0) { case 0: erase(y, x, columns); case 1: erase(y, 0, x + 1); case 2: erase(y, 0, columns); default: break }; atEdge = false
        case "X": erase(y, x, min(columns, x + n(0)))
        case "L": if (top...bottom).contains(y) { for _ in 0..<min(n(0), bottom - y + 1) { lines.remove(at: bottom); lines.insert(blankLine, at: y) }; x = 0; atEdge = false }
        case "M": if (top...bottom).contains(y) { for _ in 0..<min(n(0), bottom - y + 1) { lines.remove(at: y); lines.insert(blankLine, at: bottom) }; x = 0; atEdge = false }
        case "S": scrollUp(n(0))
        case "T": if reader.numbers.count < 2 { scrollDown(n(0)) }
        case "b": if x > 0 { let l = lines[y].cells[x - 1]; if l.width == 1, l.code < 0x110000, let s = Unicode.Scalar(l.code) { for _ in 0..<min(n(0), columns * rows) { put(s) } } }
        case "g": if n(0, 0) == 0 { stops[x] = false } else if n(0, 0) == 3 { stops = Array(repeating: false, count: columns) }
        case "r": let a = n(0) - 1, z = min(n(1, rows), rows) - 1; if a < z { top = a; bottom = z; move(0, modes.origin ? top : 0) }
        case "s": keep()
        case "u": bringBack(kept)
        case "h", "l": if reader.numbers.contains(4) { modes.insert = c == "h" }
        case "c": answer("\u{1b}[?62;22c")
        case "n": if n(0, 0) == 5 { answer("\u{1b}[0n") } else if n(0, 0) == 6 { answer("\u{1b}[\(y - (modes.origin ? top : 0) + 1);\(x + 1)R") }
        case "m": colours()
        default: break
        }
    }
    private func mode(_ m: Int, _ on: Bool) {
        switch m {
        case 1: modes.arrowsForApps = on
        case 6: modes.origin = on; move(0, on ? top : 0)
        case 7: modes.autowrap = on
        case 25: modes.cursorShown = on
        case 47, 1047, 1049: showAlternate(on)
        case 1048: if on { keep() } else { bringBack(kept) }
        case 2004: modes.marksPastes = on; if on { prompts += 1 }
        default: break
        }
    }
    private func colours() {
        let v = reader.numbers.isEmpty ? [0] : reader.numbers, sub = reader.sub.isEmpty ? [false] : reader.sub; var i = 0
        while i < v.count {
            var j = i + 1; while j < v.count, sub[j] { j += 1 }
            let under = Array(v[(i + 1)..<j])
            switch v[i] {
            case 0: pen = TerminalCell()
            case 1: pen.style.insert(.bold); case 2: pen.style.insert(.dim); case 3: pen.style.insert(.italic); case 7: pen.style.insert(.inverse); case 8: pen.style.insert(.hidden); case 9: pen.style.insert(.strike)
            case 4: if under.first == 0 { pen.style.remove(.underline) } else { pen.style.insert(.underline) }
            case 21: pen.style.insert(.underline)
            case 22: pen.style.subtract([.bold, .dim]); case 23: pen.style.remove(.italic); case 24: pen.style.remove(.underline); case 27: pen.style.remove(.inverse); case 28: pen.style.remove(.hidden); case 29: pen.style.remove(.strike)
            case 30...37: pen.ink = .number(v[i] - 30); case 39: pen.ink = .usual; case 90...97: pen.ink = .number(v[i] - 82)
            case 40...47: pen.back = .number(v[i] - 40); case 49: pen.back = .usual; case 100...107: pen.back = .number(v[i] - 92)
            case 38, 48, 58:
                var c: TerminalColor?
                if !under.isEmpty { if under[0] == 5, under.count > 1 { c = .number(under[1]) } else if under[0] == 2, under.count > 3 { let r = under.suffix(3).map { $0 }; c = .exact(r[0], r[1], r[2]) } }
                else if j < v.count { if v[j] == 5, j + 1 < v.count { c = .number(v[j + 1]); j += 2 } else if v[j] == 2, j + 3 < v.count { c = .exact(v[j + 1], v[j + 2], v[j + 3]); j += 4 } else { j = v.count } }
                if let c { if v[i] == 38 { pen.ink = c } else if v[i] == 48 { pen.back = c } }
            default: break
            }
            i = j
        }
    }
}
