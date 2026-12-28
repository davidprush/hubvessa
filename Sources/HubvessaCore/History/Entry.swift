// The timeline: hub/history/*.jsonl, messages marked as decisions, and the build records. Read only and append-only, so there is no way to edit or delete.
import Foundation

public struct Entry: Codable, Equatable, Identifiable, Sendable {
    public var id: String, when: Double, project, kind, event, by: String, text = "", links: [String] = [], source: String
    static let most = 500
    static func logs(_ h: HubFolder) -> [String] { ((try? h.list("history"))?.files ?? []).filter { $0.name.hasSuffix(".jsonl") }.map(\.path) }

    private struct Line: Codable { var when: String, project: String?, kind: String?, event: String, by: String?, text: String?, links: [String]? }
    static func read(_ h: HubFolder, _ s: MessageStore) throws -> [Entry] {
        var all: [Entry] = []; let date = ISO8601DateFormatter()
        for p in logs(h) { for (i, l) in (h.text(p) ?? "").split(separator: "\n").enumerated() {
            guard let x = try? JSONDecoder().decode(Line.self, from: Data(l.utf8)), let d = date.date(from: x.when) else { continue }
            all.append(Entry(id: "\(p)#\(i)", when: d.timeIntervalSince1970, project: x.project ?? "All", kind: x.kind ?? "note", event: x.event, by: x.by ?? "", text: x.text ?? "", links: x.links ?? [], source: (p as NSString).lastPathComponent))
        } }
        for m in try s.decisions() { all.append(Entry(id: m.id, when: m.sent, project: "Messages", kind: "decision", event: m.preview, by: m.name, text: m.body, links: ["Message"] + m.cites, source: "Messages")) }
        for j in Job.read(h) { all.append(Entry(id: j.id, when: j.started, project: j.name, kind: j.kind == "soak" ? "soak" : "build", event: "\(j.kind.prefix(1).uppercased() + j.kind.dropFirst()): \(j.state)", by: HubNames.machine, text: j.detail, source: "build records")) }
        return all.sorted { $0.when > $1.when }
    }
    static func find(_ q: String, _ h: HubFolder, _ s: MessageStore) throws -> [Entry] {
        let w = Words(q); guard !w.isEmpty else { return [] }
        return Array(try read(h, s).filter { w.areIn([$0.project, $0.kind, $0.event, $0.by, $0.text].joined(separator: "\n") + $0.links.joined(separator: "\n")) }.prefix(most))
    }
}
extension MessageStore { func decisions() throws -> [Message] { try locked { try messages("WHERE m.decision=1 ORDER BY m.seq DESC LIMIT 500", []) } } }
