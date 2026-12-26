// What a recorded decision says about itself: how it stands, when, by whom, and which versions or commits it names.
import Foundation

public struct DecisionReceipt: Equatable, Sendable, Identifiable {
    public enum Status: String, Sendable, CaseIterable { case recorded, approved, declined, answered, open
        public var title: String { rawValue.capitalized }
    }
    public let id: String, title: String, by: String, status: Status, at: Double, refs: [String]
    public init(_ m: Message) {
        let s = Self.status(m)
        id = m.id; title = Quote.line(m.body, file: m.files.first?.name); by = m.name; status = s
        at = s == .answered ? m.replied ?? m.sent : m.stored ?? m.sent; refs = Self.refs(m.body)
    }
    public var verb: String { switch status { case .answered: "answered"; case .open: "asked"; default: "recorded" } }
    public var short: String { String(id.prefix(8)).lowercased() }

    /// A line "Status: approved" says it outright. Otherwise a question is open until it is answered, and only words at the very start count as a yes or a no.
    static func status(_ m: Message) -> Status {
        for l in m.body.split(whereSeparator: \.isNewline) {
            let t = l.trimmingCharacters(in: CharacterSet(charactersIn: " *_-•\t")).lowercased().replacingOccurrences(of: "*", with: "")
            if t.hasPrefix("status:"), let s = Status(rawValue: String(t.dropFirst(7).trimmingCharacters(in: .whitespaces).prefix { $0.isLetter })) { return s }
        }
        let start = Quote.line(m.body).lowercased()
        func begins(_ w: [String]) -> Bool { !start.hasSuffix("?") && w.contains { start == $0 || start.hasPrefix($0) && !(start.dropFirst($0.count).first?.isLetter ?? false) } }
        if begins(["not approved", "rejected", "reject", "declined", "decline"]) { return .declined }
        if begins(["approved", "approve", "i approve", "go ahead"]) { return .approved }
        if SearchKind.asks(m.body) { return m.replied != nil ? .answered : .open }
        return .recorded
    }
    /// Versions such as 1.0.0 and commits of 7 to 40 letters and digits, three at most.
    static func refs(_ t: String) -> [String] {
        var out: [String] = []
        for p in ["\\bv?\\d+\\.\\d+\\.\\d+\\b(?!\\.\\d)", "\\b(?=[0-9a-f]*[a-f])(?=[0-9a-f]*[0-9])[0-9a-f]{7,40}\\b"] {
            var from = t.startIndex
            while out.count < 3, let r = t.range(of: p, options: .regularExpression, range: from..<t.endIndex) {
                let w = String(t[r]), s = w.contains(".") ? w : String(w.prefix(8)); if !out.contains(s) { out.append(s) }; from = r.upperBound
            }
        }
        return out
    }
}
