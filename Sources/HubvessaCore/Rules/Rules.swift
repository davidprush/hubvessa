// Standing rules, approval gates and deny rules: hub/rules/rules.md on HubMachine. Read only.
import Foundation

public struct Rule: Codable, Equatable, Identifiable, Sendable { public var name, meaning, note: String; public var id: String { name } }
public struct Rules: Codable, Equatable, Sendable {
    public var path: String, hard = "", hardText = "", standing: [Rule] = [], gates: [Rule] = [], deny: [Rule] = [], approve: [Rule] = [], source = ""
    public var count: Int { standing.count + gates.count + deny.count + approve.count }
    static func read(_ h: HubFolder) -> Rules? {
        let path = "rules/rules.md"
        guard let t = h.text(path) else { return nil }
        let s = Sheet(t); var r = Rules(path: path)
        func rows(_ n: String) -> [Rule] { (s.part(n)?.rows ?? []).map { Rule(name: $0.at(0), meaning: $0.at(1), note: $0.at(2)) } }
        r.standing = rows("Standing rules"); r.gates = rows("Approval gates"); r.deny = rows("Deny rules"); r.approve = rows("Who may approve")
        r.hard = s.part("Hard rule")?.value("Rule") ?? ""; r.hardText = s.part("Hard rule")?.value("Why") ?? ""; r.source = s.part("Source")?.text ?? ""
        return r
    }
}
