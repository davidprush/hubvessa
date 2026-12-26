// What an export of the library can hold. Each part can be left out.
import Foundation

public enum LibraryPart: String, Codable, Sendable, CaseIterable { case messages, attachments, plans, roadmap, skills, metadata
    public var title: String {
        switch self { case .messages: "Messages · Markdown"; case .attachments: "Attachments"; case .plans: "Plans and Today"; case .roadmap: "Roadmap, projects, history"; case .skills: "Skills, rules, scripts"; case .metadata: "JSON and SQLite copy" }
    }
    /// The hub's own folders that belong to this part. Folders named in sources.json are not part of the library.
    public var folders: [String] { switch self { case .plans: ["plans"]; case .roadmap: ["roadmap", "projects", "history"]; case .skills: ["skills", "rules", "scripts"]; default: [] } }
    /// Reads a list such as "messages,plans".
    public static func list(_ s: String) throws -> Set<LibraryPart> {
        let names = s.split(whereSeparator: { $0 == "," || $0.isWhitespace }).map { $0.lowercased() }
        guard !names.isEmpty else { throw HubError("--include needs parts: \(allCases.map(\.rawValue).joined(separator: ", ")).") }
        return try Set(names.map { n in guard let p = LibraryPart(rawValue: n) else { throw HubError("There is no part called \(n). The parts are \(allCases.map(\.rawValue).joined(separator: ", ")).") }; return p })
    }
}
/// One export: where it goes, what it holds, and whether a ZIP is made of it too.
public struct LibraryOrder: Sendable {
    public var to: URL, parts: Set<LibraryPart>, zip: Bool
    public init(to: URL, parts: Set<LibraryPart> = Set(LibraryPart.allCases), zip: Bool = false) { self.to = to; self.parts = parts; self.zip = zip }
    public static let name = "Hubvessa Library"
    public static var usual: URL { (FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Documents")).appending(path: name) }
}
public struct LibraryProgress: Equatable, Sendable {
    public var done: Int, total: Int, doing: String
    public init(_ done: Int, _ total: Int, _ doing: String) { self.done = done; self.total = total; self.doing = doing }
    /// Between 0 and 1, or nil until it is known how much there is.
    public var part: Double? { total > 0 ? min(1, Double(done) / Double(total)) : nil }
}
/// What an export did. It is given only when every file matched.
public struct LibraryResult: Codable, Equatable, Sendable {
    public var folder: String, at: Double, messages: Int, check: LibraryCheck, leftOut: [String] = []
    public var zip: String?, zipSize: Int?, zipSHA256: String?
    /// Where an earlier export with changes in it was put aside.
    public var kept: String?
}
