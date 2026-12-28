// The terminal sessions and their names. The two that are always here can be renamed and never deleted, whoever asks.
import Foundation

public struct TerminalInfo: Codable, Equatable, Identifiable, Sendable {
    public struct ID: Hashable, Codable, Sendable {
        public let raw: String
        public init(_ raw: String) { self.raw = raw }
        public init(from d: Decoder) throws { raw = try d.singleValueContainer().decode(String.self) }
        public func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(raw) }
        public static let local = ID("local"), remote = ID("remote")
    }
    public enum Kind: String, Codable, Sendable { case local, remote }
    public let id: ID, kind: Kind
    /// Empty while it has its usual name.
    var given = ""
    /// Where ssh goes. Empty means what Settings, Connection says.
    public private(set) var host = "", account = ""
    public static let local = TerminalInfo(id: .local, kind: .local), remote = TerminalInfo(id: .remote, kind: .remote)

    init(id: ID, kind: Kind, given: String = "", host: String = "", account: String = "") { self.id = id; self.kind = kind; self.given = given; self.host = host; self.account = account }
    enum CodingKeys: String, CodingKey { case id, kind, given = "name", host, account }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self); id = try c.decode(ID.self, forKey: .id); kind = try c.decode(Kind.self, forKey: .kind)
        given = (try? c.decode(String.self, forKey: .given)).flatMap { try? TerminalList.clean($0) } ?? ""; host = (try? c.decode(String.self, forKey: .host)) ?? ""; account = (try? c.decode(String.self, forKey: .account)) ?? ""
    }
    /// Local zsh or HubMachine SSH itself, not one that was added.
    public var isBuiltIn: Bool { id == .local || id == .remote }
    public static func usualName(_ k: Kind) -> String { k == .local ? "Local zsh" : "\(HubNames.machine) SSH" }
    public var name: String { given.isEmpty ? Self.usualName(kind) : given }
}

public struct TerminalList: Codable, Equatable, Sendable {
    public static let file = "terminals.json", most = 24, longest = 40
    public private(set) var all: [TerminalInfo] = [.local, .remote]
    public init() {}

    enum CodingKeys: String, CodingKey { case version, sessions }
    private struct Loose: Decodable { let info: TerminalInfo?; init(from d: Decoder) throws { info = try? TerminalInfo(from: d) } }
    /// Entries that can't be read are left out, and the two built-in sessions are put back when they are missing.
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self), read = ((try? c.decode([Loose].self, forKey: .sessions)) ?? []).compactMap(\.info); var seen = Set<TerminalInfo.ID>()
        all = read.filter { !$0.id.raw.isEmpty && seen.insert($0.id).inserted }.map { $0.isBuiltIn ? TerminalInfo(id: $0.id, kind: $0.id == .local ? .local : .remote, given: $0.given) : $0 }
        if !seen.contains(.local) { all.insert(.local, at: 0) }
        if !seen.contains(.remote) { all.insert(.remote, at: all.firstIndex { $0.id == .local }! + 1) }
    }
    public func encode(to e: Encoder) throws { var c = e.container(keyedBy: CodingKeys.self); try c.encode(1, forKey: .version); try c.encode(all, forKey: .sessions) }

    public subscript(_ id: TerminalInfo.ID) -> TerminalInfo? { all.first { $0.id == id } }
    /// The name without spaces around it. One without anything to read is refused.
    public static func clean(_ s: String) throws -> String {
        let t = String(s.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ? " " : Character($0) }).trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.unicodeScalars.contains(where: { !$0.properties.isWhitespace && $0.properties.generalCategory != .format }) else { throw HubError("A session needs a name.") }
        return String(t.prefix(longest)).trimmingCharacters(in: .whitespaces)
    }
    /// A name nobody has yet: the words themselves, or with a number after them.
    private func free(_ s: String) -> String {
        let s = String(s.prefix(Self.longest - 3)), names = Set(all.map(\.name)); if !names.contains(s) { return s }
        var n = 2; while names.contains("\(s) \(n)") { n += 1 }; return "\(s) \(n)"
    }
    /// An empty name gets one of its own. An empty host means what Settings, Connection says when the session starts.
    @discardableResult public mutating func add(_ kind: TerminalInfo.Kind, name: String = "", host: String = "", account: String = "") throws -> TerminalInfo {
        guard all.count < Self.most else { throw HubError("There can be \(Self.most) sessions. Delete one first.") }
        var h = host.trimmingCharacters(in: .whitespaces), a = account.trimmingCharacters(in: .whitespaces)
        if a.isEmpty, let at = h.lastIndex(of: "@") { a = String(h[..<at]); h = String(h[h.index(after: at)...]); if h.isEmpty { throw HubError("Type a host after the @.") } }
        if kind == .local { h = ""; a = "" } else if !h.isEmpty || !a.isEmpty, let p = Address(host: h.isEmpty ? "x" : h, account: a).problem { throw HubError(p) }
        let blank = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let i = TerminalInfo(id: .init(UUID().uuidString.lowercased()), kind: kind, given: blank ? free(h.isEmpty ? TerminalInfo.usualName(kind) : h) : try Self.clean(name), host: h, account: a)
        all.append(i); return i
    }
    public mutating func rename(_ id: TerminalInfo.ID, _ name: String) throws {
        guard let i = all.firstIndex(where: { $0.id == id }) else { throw HubError("That session is not here any more.") }
        let t = try Self.clean(name); all[i].given = all[i].isBuiltIn && t == TerminalInfo.usualName(all[i].kind) ? "" : t
    }
    public mutating func remove(_ id: TerminalInfo.ID) throws {
        guard let i = all.firstIndex(where: { $0.id == id }) else { throw HubError("That session is not here any more.") }
        guard !all[i].isBuiltIn else { throw HubError("\(all[i].name) is always here. It can be renamed, not deleted.") }
        all.remove(at: i)
    }
}
