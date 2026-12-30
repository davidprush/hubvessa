// Roadmap versions: hub/roadmap/*roadmap*-1.2.3.md on HubMachine. Read only.
import Foundation

public struct Stage: Codable, Equatable, Identifiable, Sendable {
    public var label, title, status, summary, depends, changes, models, done: String, points: [String]
    /// Where the stage stands in its roadmap, so two rows that share a label and a title stay two rows.
    public var order = 0
    public var id: String { "\(order):" + label + title }
    public init(label: String, title: String, status: String, summary: String, depends: String, changes: String, models: String, done: String, points: [String], order: Int = 0) {
        self.label = label; self.title = title; self.status = status; self.summary = summary; self.depends = depends; self.changes = changes; self.models = models; self.done = done; self.points = points; self.order = order
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = try c.decode(String.self, forKey: .label)
        title = try c.decode(String.self, forKey: .title)
        status = try c.decode(String.self, forKey: .status)
        summary = try c.decode(String.self, forKey: .summary)
        depends = try c.decode(String.self, forKey: .depends)
        changes = try c.decode(String.self, forKey: .changes)
        models = try c.decode(String.self, forKey: .models)
        done = try c.decode(String.self, forKey: .done)
        points = try c.decodeIfPresent([String].self, forKey: .points) ?? []
        order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 0
    }
}
public struct Project: Codable, Equatable, Identifiable, Sendable { public var name, state, changed, next: String; public var id: String { name } }
public struct Roadmap: Codable, Equatable, Identifiable, Sendable {
    public var version, title, path: String, changed: Double, stages: [Stage] = [], projects: [Project] = [], notes: [String] = []
    /// Headings of the file that are not shown. Left out when there are none.
    public var unread: [String]?
    public var id: String { path }
    public init(version: String, title: String, path: String, changed: Double, stages: [Stage] = [], projects: [Project] = [], notes: [String] = [], unread: [String]? = nil) {
        self.version = version; self.title = title; self.path = path; self.changed = changed; self.stages = stages; self.projects = projects; self.notes = notes; self.unread = unread
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(String.self, forKey: .version)
        title = try c.decode(String.self, forKey: .title)
        path = try c.decode(String.self, forKey: .path)
        changed = try c.decode(Double.self, forKey: .changed)
        var decoded = try c.decodeIfPresent([Stage].self, forKey: .stages) ?? []
        if (decoded.count > 1 && decoded.allSatisfy { $0.order == 0 }) || Set(decoded.map(\.id)).count < decoded.count {
            for i in decoded.indices { decoded[i].order = i }
        }
        stages = decoded
        projects = try c.decodeIfPresent([Project].self, forKey: .projects) ?? []
        notes = try c.decodeIfPresent([String].self, forKey: .notes) ?? []
        unread = try c.decodeIfPresent([String].self, forKey: .unread)
    }

    static func read(_ h: HubFolder) -> [Roadmap] {
        let files = ((try? h.list("roadmap"))?.files ?? []).filter { $0.name.lowercased().contains("roadmap") && $0.name.hasSuffix(".md") }
        // A roadmap the list leaves out, such as a link that leads outside the hub, is still named.
        let hidden = h.leftOut("roadmap").filter { $0.lowercased().contains("roadmap") && $0.hasSuffix(".md") }
        let all = files.compactMap { f in f.name.firstMatch(of: /(\d+(?:\.\d+)+)/).map { (f, String($0.1)) } }.sorted { $0.1.compare($1.1, options: .numeric) == .orderedDescending }
        // A roadmap without a number in its name is read only when no numbered one is there.
        let read = all.isEmpty ? files.map { ($0, "") } : all
        return read.prefix(20).compactMap { f, n in
            guard let t = h.text(f.path), !hidden.contains(f.name) else {
                var r = Roadmap(version: n.isEmpty ? "current" : n, title: f.name, path: f.path, changed: f.changed)
                r.unread = ["This file could not be read"]
                return r
            }
            let s = Sheet(t), v = n.isEmpty ? s.head["version"] ?? s.title.firstMatch(of: /\d+(?:\.\d+)+/).map { String($0.0) } ?? "current" : n; var r = Roadmap(version: v, title: s.title, path: f.path, changed: f.changed)
            r.fill(s)
            if h.badText(f.path) { r.unread = (r.unread ?? []) + ["This file is not valid UTF-8"] }
            return r
        } + hidden.filter { n in !files.contains { $0.name == n } }.map { n in
            var r = Roadmap(version: n.firstMatch(of: /(\d+(?:\.\d+)+)/).map { String($0.1) } ?? "current", title: n, path: "roadmap/" + n, changed: 0)
            r.unread = ["This file could not be read"]
            return r
        }
    }
    mutating func fill(_ s: Sheet) {
        let directStages: [Stage] = s.place("Stages").map { i in
            let p = s.parts[i]
            if !p.rows.isEmpty {
                return p.rows.map { row in Stage(label: "", title: row.at(0), status: row.at(1), summary: row.dropFirst(2).filter { !$0.isEmpty }.joined(separator: " · "), depends: "", changes: "", models: "", done: "", points: []) }
                    + p.keptLines.filter { !$0.hasPrefix("|") }.map { Stage(label: "", title: $0, status: "", summary: "", depends: "", changes: "", models: "", done: "", points: []) }
            }
            return p.keptLines.map { b in
                let t = b.replacing(/^\[[ xX]\]\s*/, with: "")
                return Stage(label: "", title: t, status: "", summary: "", depends: "", changes: "", models: "", done: "", points: [])
            }
        } ?? []
        let subStages: [Stage] = s.under("Stages").map { p in
            let n = p.title.split(separator: "·", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            func v(_ k: String) -> String { p.value(k) ?? "" }
            let named = Set(["status", "summary", "depends on", "changes data", "models needed", "done when"])
            let points = p.keptLines.filter { l in !(l.firstIndex(of: ":").map { named.contains(l[..<$0].trimmingCharacters(in: .whitespaces).lowercased()) } ?? false) }
            return Stage(label: n.count == 2 ? n[0] : "", title: n.last ?? p.title, status: v("Status"), summary: v("Summary"), depends: v("Depends on"), changes: v("Changes data"), models: v("Models needed"), done: v("Done when"), points: points)
        }
        stages = directStages + subStages
        var used = Set([s.place("Stages"), s.place("Projects"), s.place("Notes")].compactMap { $0 })
        if stages.isEmpty { for (names, status) in Self.groups { for i in s.places(names) where !used.contains(i) { used.insert(i); stages += Self.stages(s, i, status) } } }
        if let i = s.place("Projects") {
            let p = s.parts[i]
            let at = Self.columns.indices.map { p.column($0, Self.columns) }
            projects = p.rows.map { r in let v = at.map { $0.map(r.at) ?? "" }; return Project(name: v[0], state: v[1], changed: v[2], next: v[3]) }
            let extra = p.keptLines.filter { !$0.hasPrefix("|") } + s.within(i).flatMap { ($0.title.isEmpty ? [] : [$0.title]) + $0.keptLines.filter { !$0.hasPrefix("|") } }
            projects += extra.map { b in
                let t = b.replacing(/^\[[ xX]\]\s*/, with: "").replacingOccurrences(of: "**", with: "")
                let cut = [": ", " — ", " – ", " · "].compactMap { t.range(of: $0) }.min { $0.lowerBound < $1.lowerBound }
                return cut.map { Project(name: String(t[..<$0.lowerBound]), state: "", changed: "", next: String(t[$0.upperBound...])) } ?? Project(name: t, state: "", changed: "", next: "")
            }
        }
        if let i = s.place("Notes") { notes = s.parts[i].keptLines + s.within(i).flatMap { [$0.title] + $0.keptLines } }
        unread = s.unread(used)
        // Text between the title and the first heading is on no list, so it is named.
        if s.parts.contains(where: { $0.level <= 1 && !$0.content.isEmpty }) { unread = (unread ?? []) + ["Text under the title"] }
        if !s.head.isEmpty { unread = (unread ?? []) + ["Front matter"] }
        let usedAll = used.union(used.flatMap { s.within($0).indices })
        if usedAll.contains(where: { s.parts[$0].hasCodeBlock }) { unread = (unread ?? []) + ["Code block"] }
        for i in stages.indices { stages[i].order = i }
    }
    private static let columns = [["project", "name"], ["state", "status"], ["last change", "changed", "updated", "last updated"], ["next step", "next", "next steps"]]
    /// Other names a roadmap may use for its stages, and what each says about them. What is under way comes first.
    private static let groups = [(["in progress", "active workstreams"], "in progress"), (["next", "up next", "next up"], "next"), (["later", "parked", "backlog"], "later"), (["completed", "done", "shipped"], "done")]
    private static func stages(_ s: Sheet, _ i: Int, _ status: String) -> [Stage] {
        func made(_ t: String, _ summary: String = "", _ p: Sheet.Part? = nil) -> Stage {
            func v(_ k: String) -> String { p?.value(k) ?? "" }
            return Stage(label: "", title: t.replacingOccurrences(of: "**", with: ""), status: v("Status").isEmpty ? status : v("Status"), summary: v("Summary").isEmpty ? summary : v("Summary"), depends: v("Depends on"), changes: v("Changes data"), models: v("Models needed"), done: v("Done when"), points: p?.keptItems.filter { l in !(l.firstIndex(of: ":").map { ["status", "summary", "depends on", "changes data", "models needed", "done when"].contains(l[..<$0].trimmingCharacters(in: .whitespaces).lowercased()) } ?? false) } ?? [])
        }
        let inner = s.within(i); if !inner.isEmpty { return s.parts[i].keptLines.map { made($0) } + inner.map { made($0.title, $0.text, $0) } }
        let p = s.parts[i]; if !p.rows.isEmpty { return p.rows.map { made($0.at(0), $0.dropFirst().filter { !$0.isEmpty }.joined(separator: " · ")) } + p.keptLines.filter { !$0.hasPrefix("|") }.map { made($0) } }
        return p.keptLines.map { b in
            let t = b.replacing(/^\[[ xX]\]\s*/, with: ""), cut = [": ", " — ", " – ", " · "].compactMap { t.range(of: $0) }.min { $0.lowerBound < $1.lowerBound }
            return cut.map { made(String(t[..<$0.lowerBound]), String(t[$0.upperBound...])) } ?? made(t)
        }
    }
}
