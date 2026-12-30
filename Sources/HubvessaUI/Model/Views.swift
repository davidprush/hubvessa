// What the 3D view and the Graph have chosen. Changing any of it only changes what this window shows.
import SwiftUI
import HubvessaCore

struct ViewPick {
    var layers: Set<Layer> = Set(Layer.allCases.filter { $0 != .flow })
    var filter = SceneFilter.all
    var camera = Camera.start
    var selected: String? = "hub"
    var list = false, spin = false
}
struct GraphPick {
    var kinds = Set(GraphKind.allCases)
    var selected: String? = "hub"
    var query = ""
    var zoom = 1.0, panX = 0.0, panY = 0.0
    var missing = false
}
enum LinkedTarget: String, CaseIterable, Sendable {
    case roadmap, history, files, telemetry, messages
    var title: String { switch self { case .roadmap: "Roadmap"; case .history: "History"; case .files: "Files"; case .telemetry: "Telemetry"; case .messages: "Message" } }
}

extension AppModel {
    var sceneInput: SceneInput { SceneInput(records: records, telemetry: telemetry, messages: snap.messages + snap.pinned, thisMac: mac) }
    var scene: SpaceScene { SceneBuilder.build(sceneInput) }
    var graph: Graph { GraphBuilder.build(sceneInput) }
    var sceneNode: SceneNode? { let s = scene; return s.node(viewPick.selected) ?? s.node("hub") ?? s.nodes.first }
    var graphNode: GraphNode? { let g = graph; return g.node(graphPick.selected) ?? g.node("hub") ?? g.nodes.first }

    /// The project a node belongs to, for its process.
    func project(for n: SceneNode) -> Project? {
        let all = records?.roadmaps.first?.projects ?? []
        if let p = n.project { return all.first { $0.name == p } }
        if n.kind == .hub { return all.first { Step.of($0.state) == .build } ?? all.first }
        return nil
    }
    func step(for n: SceneNode) -> Step? { n.step ?? project(for: n).map { SceneBuilder.step($0, jobs: telemetry?.jobs ?? [], soaks: telemetry?.soaks ?? []) } }

    /// Opens the destination a node links to. It only moves to that tab/segment and chooses what to show there; nothing is changed.
    func openLinked(_ target: LinkedTarget, project: String?, name: String) {
        switch target {
        case .roadmap:
            if let p = project { roadmapPick.project = p }
            openPlan(.roadmap)
        case .history:
            historyPick = HistoryPick()
            if let p = project { historyPick.project = p }
            else if name != HubNames.machine { historyPick.query = name; historyFound = records?.history.filter { [$0.project, $0.event, $0.by, $0.text].joined(separator: " ").localizedCaseInsensitiveContains(name) } }
            openRecords(.history)
        case .files:
            let want = project.map { SceneBuilder.key($0) }
            if let f = listings[""]?.folders.first(where: { $0.path == "projects" }), want != nil { folder = f.path }
            openRecords(.files)
        case .telemetry:
            openFleet(.telemetry)
        case .messages:
            tab = .messages
        }
    }
    /// Messages that name this node.
    func linkedMessages(_ name: String) -> [Message] {
        let k = SceneBuilder.key(name)
        var seen = Set<String>()
        return (snap.messages + snap.pinned).filter { seen.insert($0.id).inserted }.filter { k.count < 3 || SceneBuilder.key($0.body + " " + $0.cites.joined(separator: " ")).contains(k) || name == HubNames.machine }.sorted { $0.sent > $1.sent }
    }
    func linkedHistory(_ name: String, project: String?) -> [Entry] {
        (records?.history ?? []).filter { e in (project != nil && SceneBuilder.key(e.project) == SceneBuilder.key(project!)) || [e.project, e.event, e.by, e.text, e.links.joined(separator: " ")].joined(separator: " ").localizedCaseInsensitiveContains(name) || name == HubNames.machine }
    }
    /// Files on HubMachine that belong to the node: its own file, or files named after it. Only paths and names are kept.
    func linkedFiles(_ n: GraphNode) -> [(path: String, name: String)] {
        var out: [(path: String, name: String)] = []
        func add(_ p: String) { if !out.contains(where: { $0.path == p }) { out.append((p, (p as NSString).lastPathComponent)) } }
        if n.kind == .skill || n.kind == .rule, !n.ref.isEmpty { add(n.ref) }
        let all = (listings[""]?.files ?? []) + listings.values.flatMap(\.files)
        let k = SceneBuilder.key(n.kind == .project ? n.ref : n.name)
        for f in all.sorted(by: { $0.path < $1.path }) {
            if n.id == "hub" || (k.count >= 3 && SceneBuilder.key(f.path).contains(k)) || (n.kind == .roadmap && f.path.hasPrefix("roadmap/")) { add(f.path) }
        }
        if n.id == "hub" || n.kind == .roadmap { for r in records?.roadmaps ?? [] { add(r.path) } }
        return out
    }
}
