// The shared skill library: hub/skills/NAME/SKILL.md, with CHANGES.md beside it, and hub/skills/proposals.md. Read only.
import Foundation

public struct Skill: Codable, Equatable, Identifiable, Sendable {
    public var path, name, about, library, changed, by, version: String, usedBy: [String] = [], changes: [String] = [], body = ""
    public var id: String { path }
    static func read(_ h: HubFolder) -> [Skill] {
        ((try? h.list("skills"))?.folders ?? []).compactMap { f in
            let p = f.path + "/SKILL.md"
            guard let t = h.text(p) else { return nil }
            let s = Sheet(t), n = s.head["title"] ?? (s.title.isEmpty ? f.name : s.title), day = Date(timeIntervalSince1970: h.changed(p)).formatted(.iso8601.year().month().day())
            return Skill(path: p, name: n, about: s.head["description"] ?? s.part("When")?.text ?? "", library: s.head["library"] ?? "shared", changed: s.head["changed"] ?? day, by: s.head["changed by"] ?? "", version: s.head["version"] ?? "",
                         usedBy: (s.head["used by"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }, changes: h.text(f.path + "/CHANGES.md").map { Sheet($0).parts.flatMap(\.bullets) } ?? [], body: String(t.prefix(20_000)))
        }
    }
}
public struct Proposal: Codable, Equatable, Identifiable, Sendable {
    public var name, from, when, state: String; public var id: String { name + when }
    static func read(_ h: HubFolder) -> [Proposal] { (h.text("skills/proposals.md").map { Sheet($0).parts.flatMap(\.rows) } ?? []).map { Proposal(name: $0.at(0), from: $0.at(1), when: $0.at(2), state: $0.at(3)) } }
}
