// The timeline: hub/history/*.jsonl, messages marked as decisions, and the build records. Read only and append-only, so there is no way to edit or delete.
import Foundation

public struct Entry: Codable, Equatable, Identifiable, Sendable {
    public var id: String, when: Double, project, kind, event, by: String, text = "", links: [String] = [], source: String
    static let most = 500
    static func logs(_ h: HubFolder) -> [String] { ((try? h.list("history"))?.files ?? []).filter { $0.name.hasSuffix(".jsonl") }.map(\.path) }

    private struct Line: Codable { var when: String, project: String?, kind: String?, event: String, by: String?, text: String?, links: [String]? }
    static func read(_ h: HubFolder, _ s: MessageStore) throws -> [Entry] {
        var all: [Entry] = []; let date = ISO8601DateFormatter()
        let listed = logs(h)
        let listedNames = Set(listed.map { ($0 as NSString).lastPathComponent })
        for p in listed {
            let name = (p as NSString).lastPathComponent
            guard let body = h.text(p) else {
                all.append(Entry(id: "\(p)#unreadable", when: h.changed(p), project: "History", kind: "unreadable", event: "\(name) could not be read", by: "", text: "The file is missing or larger than the reader allows.", links: [], source: name))
                continue
            }
            if h.badText(p) {
                all.append(Entry(id: "\(p)#badutf8", when: h.changed(p), project: "History", kind: "unreadable", event: "\(name) is not valid UTF-8", by: "", text: "This file is not valid UTF-8.", links: [], source: name))
            }
            var text = body
            if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
            for (i, raw) in text.components(separatedBy: .newlines).enumerated() {
                let l = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if l.isEmpty { continue }
                if let x = try? JSONDecoder().decode(Line.self, from: Data(l.utf8)), let d = Self.date(x.when, date) {
                    all.append(Entry(id: "\(p)#\(i)", when: d.timeIntervalSince1970, project: x.project ?? "All", kind: x.kind ?? "note", event: x.event, by: x.by ?? "", text: x.text ?? "", links: x.links ?? [], source: name))
                } else {
                    all.append(Entry(id: "\(p)#\(i)", when: h.changed(p), project: "History", kind: "unreadable", event: "Unreadable line \(i + 1) in \(name)", by: "", text: l, links: [], source: name))
                }
            }
        }
        for name in h.leftOut("history").filter({ $0.hasSuffix(".jsonl") && !listedNames.contains($0) }) {
            let p = "history/" + name
            all.append(Entry(id: "\(p)#unreadable", when: 0, project: "History", kind: "unreadable", event: "\(name) could not be read", by: "", text: "This file could not be read.", links: [], source: name))
        }
        for m in try s.decisions() { all.append(Entry(id: m.id, when: m.sent, project: "Messages", kind: "decision", event: m.preview, by: m.name, text: m.body, links: ["Message"] + m.cites, source: "Messages")) }
        for j in Job.read(h) { all.append(Entry(id: j.id, when: j.started, project: j.name, kind: j.kind == "soak" ? "soak" : "build", event: "\(j.kind.prefix(1).uppercased() + j.kind.dropFirst()): \(j.state)", by: HubNames.machine, text: j.detail, source: "build records")) }
        return all.sorted { $0.when > $1.when }
    }
    static func find(_ q: String, _ h: HubFolder, _ s: MessageStore) throws -> [Entry] {
        let w = Words(q); guard !w.isEmpty else { return [] }
        return Array(try read(h, s).filter { w.areIn([$0.project, $0.kind, $0.event, $0.by, $0.text].joined(separator: "\n") + $0.links.joined(separator: "\n")) }.prefix(most))
    }
}
extension Entry {
    static func date(_ raw: String, _ iso: ISO8601DateFormatter) -> Date? {
        if let d = iso.date(from: raw) { return d }
        let frac = ISO8601DateFormatter()
        frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = frac.date(from: raw) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd"] {
            f.dateFormat = format
            if let d = f.date(from: raw) { return d }
        }
        return nil
    }
}
extension MessageStore { func decisions() throws -> [Message] { try locked { try messages("WHERE m.decision=1 ORDER BY m.seq DESC LIMIT 500", []) } } }
