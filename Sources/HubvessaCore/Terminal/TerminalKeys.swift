// What each key sends to the program in the terminal.
import Foundation

public enum TerminalKey: Equatable, Sendable {
    case up, down, right, left, home, end, pageUp, pageDown, delete, backspace, tab, enter, escape, function(Int)
    /// From a Mac keyboard's key code.
    public init?(code: UInt16) {
        switch code {
        case 126: self = .up; case 125: self = .down; case 124: self = .right; case 123: self = .left; case 115: self = .home; case 119: self = .end; case 116: self = .pageUp; case 121: self = .pageDown
        case 117: self = .delete; case 51: self = .backspace; case 48: self = .tab; case 36, 76: self = .enter; case 53: self = .escape
        default: guard let n = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111].firstIndex(of: code) else { return nil }; self = .function(n + 1)
        }
    }
    public func bytes(shift: Bool = false, option: Bool = false, control: Bool = false, forApps: Bool = false) -> [UInt8] {
        let m = 1 + (shift ? 1 : 0) + (option ? 2 : 0) + (control ? 4 : 0)
        func s(_ t: String) -> [UInt8] { [0x1b] + Array(t.utf8) }
        func letter(_ c: String) -> [UInt8] { m > 1 ? s("[1;\(m)\(c)") : s((forApps ? "O" : "[") + c) }
        func number(_ n: Int) -> [UInt8] { m > 1 ? s("[\(n);\(m)~") : s("[\(n)~") }
        switch self {
        case .up: return letter("A"); case .down: return letter("B")
        case .right: return m == 3 ? s("f") : letter("C"); case .left: return m == 3 ? s("b") : letter("D") // Option moves by a word
        case .home: return letter("H"); case .end: return letter("F"); case .pageUp: return number(5); case .pageDown: return number(6); case .delete: return number(3)
        case .backspace: return option ? [0x1b, 0x7f] : [0x7f]
        case .tab: return shift ? s("[Z") : [0x09]
        case .enter: return option ? [0x1b, 0x0d] : [0x0d]
        case .escape: return [0x1b]
        case .function(let n): return n <= 4 ? (m > 1 ? s("[1;\(m)" + ["P", "Q", "R", "S"][n - 1]) : s("O" + ["P", "Q", "R", "S"][n - 1])) : number([15, 17, 18, 19, 20, 21, 23, 24][min(n, 12) - 5])
        }
    }
}
public enum TerminalKeys {
    public static let interrupt: UInt8 = 0x03, endOfInput: UInt8 = 0x04, redraw: UInt8 = 0x0c
    /// Control with a letter or one of @ [ \ ] ^ _ and the space bar.
    public static func control(_ c: Character) -> UInt8? {
        if c == " " { return 0 }
        guard let v = c.uppercased().unicodeScalars.first?.value, v < 0x80 else { return nil }
        if (0x40...0x5f).contains(v) { return UInt8(v - 0x40) }
        return v == 0x2f ? 0x1f : v == 0x3f ? 0x7f : nil
    }
}
