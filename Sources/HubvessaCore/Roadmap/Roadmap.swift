// Roadmap versions: hub/roadmap/*roadmap*-1.2.3.md on HubMachine. Read only.
import Foundation

public struct Stage: Codable, Equatable, Identifiable, Sendable {
    public var label, title, status, summary, depends, changes, models, done: String, points: [String]
    public var id: String { label + title }
}
public struct Project: Codable, Equatable, Identifiable, Sendable { public var name, state, changed, next: String; public var id: String { name } }
public struct Roadmap: Codable, Equatable, Identifiable, Sendable {
    public var version, title, path: String, changed: Double, stages: [Stage] = [], projects: [Project] = [], notes: [String] = []
    public var id: String { path }

    static func read(_ h: HubFolder) -> [Roadmap] {
        let files = ((try? h.list("roadmap"))?.files ?? []).filter { $0.name.lowercased().contains("roadmap") && $0.name.hasSuffix(".md") }
        let all = files.compactMap { f in f.name.firstMatch(of: /(\d+(?:\.\d+)+)/).map { (f, String($0.1)) } }.sorted { $0.1.compare($1.1, options: .numeric) == .orderedDescending }
        return all.prefix(20).compactMap { f, v in
            guard let t = h.text(f.path) else { return nil }
            let s = Sheet(t); var r = Roadmap(version: v, title: s.title, path: f.path, changed: f.changed)
            r.stages = s.under("Stages").map { p in
                let n = p.title.split(separator: "·", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                func v(_ k: String) -> String { p.value(k) ?? "" }
                return Stage(label: n.count == 2 ? n[0] : "", title: n.last ?? p.title, status: v("Status"), summary: v("Summary"), depends: v("Depends on"), changes: v("Changes data"), models: v("Models needed"), done: v("Done when"), points: p.bullets)
            }
            r.projects = (s.part("Projects")?.rows ?? []).map { Project(name: $0.at(0), state: $0.at(1), changed: $0.at(2), next: $0.at(3)) }
            r.notes = s.part("Notes")?.bullets ?? []
            return r
        }
    }
}
