// The Graph: how machines, projects, bots, roadmap items, rules and skills relate, built from what HubMachine already shows. Read only.
import Foundation

public enum GraphKind: String, Codable, Sendable, CaseIterable {
    case machine = "Machines", project = "Projects", bot = "Bots", roadmap = "Roadmap items", rule = "Rules", skill = "Skills"
    public var one: String { switch self { case .machine: "machine"; case .project: "project"; case .bot: "bot"; case .roadmap: "roadmap item"; case .rule: "rule"; case .skill: "skill" } }
}
public enum LinkKind: String, Codable, Sendable, CaseIterable {
    case hosts, builds, checks, routes = "routes to", governs, uses, part = "part of", soaks = "soaks on"
}
public struct GraphNode: Equatable, Identifiable, Sendable {
    public var id, name, note: String
    public var kind: GraphKind
    public var x, y: Double
    /// What the node points at: a project name, a file path, a roadmap stage.
    public var ref: String
    public init(id: String, name: String, note: String = "", kind: GraphKind, x: Double = 0, y: Double = 0, ref: String = "") { self.id = id; self.name = name; self.note = note; self.kind = kind; self.x = x; self.y = y; self.ref = ref }
}
public struct GraphLink: Equatable, Sendable {
    public var from, to: String, kind: LinkKind
    public init(_ from: String, _ to: String, _ kind: LinkKind) { self.from = from; self.to = to; self.kind = kind }
}
public struct Graph: Equatable, Sendable {
    public var nodes: [GraphNode] = [], links: [GraphLink] = []
    public init() {}
    public func node(_ id: String?) -> GraphNode? { nodes.first { $0.id == id } }
    public func count(_ k: GraphKind) -> Int { nodes.filter { $0.kind == k }.count }
    public func links(of id: String) -> [(link: GraphLink, other: GraphNode)] {
        links.compactMap { l in l.from == id ? node(l.to).map { (l, $0) } : l.to == id ? node(l.from).map { (l, $0) } : nil }
    }
    /// The nodes and links left when some kinds of node are switched off.
    public func shown(kinds: Set<GraphKind>) -> (nodes: [GraphNode], links: [GraphLink]) {
        let n = nodes.filter { kinds.contains($0.kind) }, ids = Set(n.map { $0.id })
        return (n, links.filter { ids.contains($0.from) && ids.contains($0.to) })
    }
    /// The node a search names: one whose name starts with the words, else one that holds them.
    public func find(_ q: String) -> GraphNode? {
        let t = q.trimmingCharacters(in: .whitespaces).lowercased(); guard !t.isEmpty else { return nil }
        return nodes.first { $0.name.lowercased().hasPrefix(t) } ?? nodes.first { $0.name.lowercased().contains(t) }
    }
}

public enum GraphBuilder {
    static func key(_ s: String) -> String { SceneBuilder.key(s) }
    static func mentions(_ text: String, _ name: String) -> Bool { let k = key(name); return k.count >= 3 && key(text).contains(k) }

    public static func build(_ i: SceneInput) -> Graph {
        var g = Graph()
        let road = i.records?.roadmaps.first, projects = road?.projects ?? [], history = i.records?.history ?? [], jobs = i.telemetry?.jobs ?? [], soaks = i.telemetry?.soaks ?? []
        let fleet = SceneBuilder.fleet(i)
        for (k, f) in fleet.enumerated() { g.nodes.append(GraphNode(id: k == 0 ? "hub" : "mac:" + f.name, name: f.name, note: f.role, kind: .machine, ref: f.name)) }
        for p in projects.prefix(10) { g.nodes.append(GraphNode(id: "project:" + p.name, name: p.name, note: p.state, kind: .project, ref: p.name)) }
        // Bots, as in the 3D view.
        var bots: [String] = []
        for m in i.messages where m.from == .strategist && !bots.contains(m.name) { bots.append(m.name) }
        for e in history where !e.by.isEmpty && e.by != i.host && !bots.contains(e.by) && !(i.messages.contains { $0.from == .owner && $0.name == e.by }) { bots.append(e.by) }
        for s in i.records?.skills ?? [] { for u in s.usedBy where !bots.contains(u) && !(i.messages.contains { $0.from == .owner && $0.name == u }) && u != i.host { bots.append(u) } }
        for b in bots.prefix(8) { g.nodes.append(GraphNode(id: "bot:" + b, name: b, note: "bot", kind: .bot, ref: b)) }
        for s in (road?.stages ?? []).prefix(8) { g.nodes.append(GraphNode(id: "stage:" + s.id, name: [s.label.replacingOccurrences(of: "Stage ", with: "Stage "), s.title].filter { !$0.isEmpty }.joined(separator: " · "), note: s.status, kind: .roadmap, ref: s.id)) }
        if let r = i.records?.rules {
            if !r.hard.isEmpty { g.nodes.append(GraphNode(id: "rule:hard", name: "Hard rule", note: "hard rule", kind: .rule, ref: r.path)) }
            for x in r.standing.prefix(6) { g.nodes.append(GraphNode(id: "rule:" + x.name, name: x.name, note: "standing rule", kind: .rule, ref: r.path)) }
            if !r.gates.isEmpty { g.nodes.append(GraphNode(id: "rule:gates", name: "Approval gates", note: "\(r.gates.count) gates", kind: .rule, ref: r.path)) }
        }
        for s in (i.records?.skills ?? []).prefix(8) { g.nodes.append(GraphNode(id: "skill:" + s.path, name: s.name, note: s.usedBy.joined(separator: ", "), kind: .skill, ref: s.path)) }

        let ids = Set(g.nodes.map { $0.id }), machines = g.nodes.filter { $0.kind == .machine && $0.id != "hub" }
        func link(_ a: String, _ b: String, _ k: LinkKind) { if ids.contains(a), ids.contains(b), a != b, !g.links.contains(where: { $0.from == a && $0.to == b && $0.kind == k }) { g.links.append(GraphLink(a, b, k)) } }
        // hosts: HubMachine hosts the projects it builds and the message store.
        for p in projects { link("hub", "project:" + p.name, .hosts) }
        // routes to: desk Macs reach the hub, and bots route messages through it.
        for m in machines { link(m.id, "hub", .routes) }
        for b in bots { link("bot:" + b, "hub", .routes) }
        // builds and checks: a bot that recorded a build or a check of a project.
        for e in history {
            guard let p = projects.first(where: { key($0.name) == key(e.project) }), bots.contains(e.by) else { continue }
            if e.kind == "build" || e.kind == "release" || e.kind == "plan" { link("bot:" + e.by, "project:" + p.name, .builds) }
            if e.kind == "check" { link("bot:" + e.by, "project:" + p.name, .checks) }
        }
        for b in bots where b.lowercased().contains("check") { for p in projects where history.contains(where: { key($0.project) == key(p.name) && $0.kind == "check" }) { link("bot:" + b, "project:" + p.name, .checks) } }
        // soaks on: a project with a soak record soaks on HubMachine.
        for s in soaks { if let p = projects.first(where: { key($0.name) == key(s.project) }) { link("project:" + p.name, "hub", .soaks) } }
        for j in jobs where j.kind == "soak" { if let p = projects.first(where: { key($0.name) == key(j.name) }) { link("project:" + p.name, "hub", .soaks) } }
        // part of: projects are part of the stage that is under way, and every stage is part of the roadmap's first stage line... each stage links to the stage before it.
        let stages = road?.stages ?? []
        if let current = stages.first(where: { let s = $0.status.lowercased(); return s.contains("progress") || s.contains("approved") }) ?? stages.first {
            for p in projects { link("project:" + p.name, "stage:" + current.id, .part) }
        }
        for k in stages.indices.dropFirst() { link("stage:" + stages[k].id, "stage:" + stages[k - 1].id, .part) }
        // governs: rules govern the projects and bots they name, and the hard rule governs everything on HubMachine.
        if let r = i.records?.rules {
            if !r.hard.isEmpty { link("rule:hard", "hub", .governs) }
            for x in r.standing {
                var any = false
                for p in projects where mentions(x.name + " " + x.meaning, p.name) { link("rule:" + x.name, "project:" + p.name, .governs); any = true }
                for e in history where e.kind == "rule" || e.kind == "standard" { if mentions(e.event + " " + e.links.joined(separator: " "), x.name) || mentions(x.name, e.project) { if let p = projects.first(where: { key($0.name) == key(e.project) }) { link("rule:" + x.name, "project:" + p.name, .governs); any = true } } }
                if !any { link("rule:" + x.name, "hub", .governs) }
            }
            if !r.gates.isEmpty { link("rule:gates", "hub", .governs) }
        }
        // uses: bots use the skills that name them.
        for s in i.records?.skills ?? [] { for u in s.usedBy where bots.contains(u) { link("bot:" + u, "skill:" + s.path, .uses) } }
        layout(&g)
        return g
    }
    static func short(_ s: String) -> String { let t = s.replacingOccurrences(of: "Rule: ", with: "").trimmingCharacters(in: CharacterSet(charactersIn: ". ")); return t.count > 26 ? String(t.prefix(25)) + "…" : t }

    /// HubMachine in the middle, projects around it, bots outside them, skills along the top, rules at the sides, roadmap stages along the bottom, desk Macs below the hub.
    static func layout(_ g: inout Graph) {
        func put(_ kind: GraphKind, _ place: (Int, Int) -> (Double, Double)) {
            let idx = g.nodes.indices.filter { g.nodes[$0].kind == kind }
            for (k, i) in idx.enumerated() { (g.nodes[i].x, g.nodes[i].y) = place(k, idx.count) }
        }
        if let h = g.nodes.firstIndex(where: { $0.id == "hub" }) { g.nodes[h].x = 0; g.nodes[h].y = 0.02 }
        put(.project) { k, n in let a = -.pi / 2 + 2 * .pi * (Double(k) + 0.5) / Double(n) + .pi / Double(n); return (cos(a) * 0.36, sin(a) * 0.34) }
        // Keep projects off the very top and bottom lines by turning them a little.
        put(.bot) { k, n in let side = k % 2 == 0 ? -1.0 : 1.0, row = Double(k / 2), rows = Double((n + 1) / 2); return (side * 0.56, rows > 1 ? -0.3 + 0.6 * row / (rows - 1) : 0) }
        put(.skill) { k, n in (-0.8 + 1.6 * (n > 1 ? Double(k) / Double(n - 1) : 0.5), -0.84) }
        put(.rule) { k, n in let side = k % 2 == 0 ? -1.0 : 1.0, row = Double(k / 2), rows = Double((n + 1) / 2); return (side * 0.86, -0.6 + 0.86 * (rows > 1 ? row / (rows - 1) : 0.5)) }
        put(.roadmap) { k, n in (-0.66 + 1.32 * (n > 1 ? Double(k) / Double(n - 1) : 0.5), 0.82) }
        let desks = g.nodes.indices.filter { g.nodes[$0].kind == .machine && g.nodes[$0].id != "hub" }
        for (k, i) in desks.enumerated() { let n = desks.count; g.nodes[i].x = n > 1 ? -0.3 + 0.6 * Double(k) / Double(n - 1) : 0; g.nodes[i].y = 0.46 }
    }
}
