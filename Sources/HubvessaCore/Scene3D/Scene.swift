// The 3D view's scene: fleet Macs, projects, processes and message flow, laid out in space from what HubMachine already shows. Read only.
import Foundation

public struct Point3: Equatable, Sendable {
    public var x, y, z: Double
    public init(_ x: Double, _ y: Double, _ z: Double) { self.x = x; self.y = y; self.z = z }
    public static func + (a: Point3, b: Point3) -> Point3 { Point3(a.x + b.x, a.y + b.y, a.z + b.z) }
    public static func - (a: Point3, b: Point3) -> Point3 { Point3(a.x - b.x, a.y - b.y, a.z - b.z) }
    public static func * (a: Point3, k: Double) -> Point3 { Point3(a.x * k, a.y * k, a.z * k) }
}

/// What a node in the 3D view stands for. Each kind has its own colour.
public enum NodeKind: String, Codable, Sendable, CaseIterable { case fleet, hub, project, process, bot
    public var layer: Layer { switch self { case .fleet, .hub: .fleet; case .project: .projects; case .process: .processes; case .bot: .fleet } }
    public var title: String { switch self { case .fleet: "fleet Mac"; case .hub: "hub"; case .project: "project"; case .process: "process"; case .bot: "bot" } }
}
/// The layers that can be switched on and off.
public enum Layer: String, Codable, Sendable, CaseIterable { case fleet = "Fleet Macs", projects = "Projects", processes = "Processes", flow = "Messages flow", links = "Links" }
/// Which kinds of node are shown.
public enum SceneFilter: String, Codable, Sendable, CaseIterable { case fleet = "Fleet", projects = "Projects", processes = "Processes", all = "All" }
/// The steps each project moves through.
public enum Step: Int, Codable, Sendable, CaseIterable { case plan, build, check, soak, release
    public var title: String { ["Plan", "Build", "Check", "Soak", "Release"][rawValue] }
    /// The step a roadmap state names, or nil when it names none.
    public static func of(_ state: String) -> Step? {
        let s = state.lowercased()
        if s.contains("release") || s.contains("publish") { return .release }
        if s.contains("soak") || s.contains("watch") { return .soak }
        if s.contains("ready") || s.contains("check") || s.contains("review") { return .check }
        if s.contains("progress") || s.contains("build") || s.contains("working") { return .build }
        if s.contains("plan") || s.contains("draft") || s.contains("later") || s.contains("wait") { return .plan }
        return nil
    }
}

public struct SceneNode: Equatable, Identifiable, Sendable {
    public var id, name, note: String
    public var kind: NodeKind
    public var at: Point3
    /// Half the width of the slab, and its height.
    public var radius: Double, tall: Double
    public var role: String
    public var step: Step?
    public var project: String?
    public init(id: String, name: String, note: String = "", kind: NodeKind, at: Point3, radius: Double = 0.7, tall: Double = 0.35, role: String = "", step: Step? = nil, project: String? = nil) {
        self.id = id; self.name = name; self.note = note; self.kind = kind; self.at = at; self.radius = radius; self.tall = tall; self.role = role; self.step = step; self.project = project
    }
}
public struct SceneLink: Equatable, Sendable {
    public var from, to: String, flow: Bool
    public init(_ from: String, _ to: String, flow: Bool = false) { self.from = from; self.to = to; self.flow = flow }
}
public struct SpaceScene: Equatable, Sendable {
    public var nodes: [SceneNode] = [], links: [SceneLink] = []
    public init() {}
    public func node(_ id: String?) -> SceneNode? { nodes.first { $0.id == id } }
    public func count(_ l: Layer) -> Int { l == .links ? links.filter { !$0.flow }.count : l == .flow ? links.filter(\.flow).count : nodes.filter { $0.kind.layer == l && $0.kind != .bot }.count }
    /// The nodes shown with these layers and this filter. Bots stay while the fleet or the message flow is shown.
    public func shown(layers: Set<Layer>, filter: SceneFilter) -> [SceneNode] {
        nodes.filter { n in
            if n.kind == .bot { return layers.contains(.fleet) || layers.contains(.flow) }
            guard layers.contains(n.kind.layer) else { return false }
            switch filter {
            case .all: return true
            case .fleet: return n.kind.layer == .fleet
            case .projects: return n.kind == .project || n.kind == .hub
            case .processes: return n.kind == .process || n.kind == .hub
            }
        }
    }
    public func shownLinks(layers: Set<Layer>, filter: SceneFilter) -> [SceneLink] {
        let ids = Set(shown(layers: layers, filter: filter).map { $0.id })
        return links.filter { ids.contains($0.from) && ids.contains($0.to) && ($0.flow ? layers.contains(.flow) : layers.contains(.links)) }
    }
}

/// Where the 3D view gets what it draws. All of it is already read for the other tabs.
public struct SceneInput: Sendable {
    public var records: Records?, telemetry: Telemetry?, messages: [Message] = [], thisMac: String, host = HubNames.machine
    public init(records: Records?, telemetry: Telemetry?, messages: [Message], thisMac: String) { self.records = records; self.telemetry = telemetry; self.messages = messages; self.thisMac = thisMac }
}

public enum SceneBuilder {
    public static func key(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
    /// A roadmap project's step, from its state and from the latest build and soak records for it.
    public static func step(_ p: Project, jobs: [Job], soaks: [Soak]) -> Step {
        if let s = Step.of(p.state) { return s }
        let k = key(p.name)
        if soaks.contains(where: { key($0.project) == k && $0.state == "recording" }) { return .soak }
        if let j = jobs.first(where: { key($0.name) == k }) { return j.kind == "tests" ? .check : .build }
        return .plan
    }
    /// The fleet: the hub Mac, the configured machines/desks in sources.json or profile, and this Mac when not listed.
    public static func fleet(_ i: SceneInput) -> [(name: String, role: String)] {
        let profile = HubNames.current, machines = i.telemetry?.machines ?? [], primary = i.telemetry?.primaryBuilder ?? "", fallback = i.telemetry?.fallbackBuilder ?? ""
        let hubRole = profile.roleText(for: i.host, isHub: true, machines: (profile.ownMachines != nil || profile.removedMachines != nil) ? profile.displayedMachines(machines) : machines, primaryBuilder: primary, fallbackBuilder: fallback)
        var out: [(String, String)] = [(i.host, hubRole)]
        var names = i.telemetry?.desks ?? []
        for m in profile.displayedMachines(machines) where !names.contains(where: { $0.caseInsensitiveCompare(m.name) == .orderedSame }) { names.append(m.name) }
        for d in names where !out.contains(where: { $0.0.caseInsensitiveCompare(d) == .orderedSame }) {
            out.append((d, profile.roleText(for: d, isHub: false, machines: (profile.ownMachines != nil || profile.removedMachines != nil) ? profile.displayedMachines(machines) : machines, primaryBuilder: primary, fallbackBuilder: fallback)))
        }
        if !i.thisMac.isEmpty, !out.contains(where: { $0.0.caseInsensitiveCompare(i.thisMac) == .orderedSame }) { out.append((i.thisMac, "this Mac")) }
        return Array(out.prefix(12))
    }
    static func ring(_ n: Int, radius: Double, from: Double, to: Double, y: Double) -> [Point3] {
        guard n > 0 else { return [] }
        return (0..<n).map { k in let a = n == 1 ? (from + to) / 2 : from + (to - from) * Double(k) / Double(n - 1); return Point3(cos(a) * radius, y, sin(a) * radius) }
    }

    public static func build(_ i: SceneInput) -> SpaceScene {
        var s = SpaceScene()
        let fleet = fleet(i), road = i.records?.roadmaps.first, projects = road?.projects ?? [], jobs = i.telemetry?.jobs ?? [], soaks = i.telemetry?.soaks ?? []
        let hubRole = fleet.first?.role ?? "hub · message store"
        s.nodes.append(SceneNode(id: "hub", name: i.host, note: hubRole, kind: .hub, at: Point3(0, 0, 0), radius: 1.25, tall: 0.55, role: hubRole))
        // Desk Macs in front, projects behind, processes to the right, bots behind.
        let desks = fleet.dropFirst()
        for (k, d) in desks.enumerated() {
            let at = ring(desks.count, radius: 4.8, from: .pi * 0.3, to: .pi * 0.72, y: -0.15)[k]
            s.nodes.append(SceneNode(id: "mac:" + d.name, name: d.name, note: d.role, kind: .fleet, at: at, radius: 0.85, tall: 0.4, role: d.role))
            s.links.append(SceneLink("mac:" + d.name, "hub"))
        }
        for (k, p) in projects.prefix(8).enumerated() {
            let at = ring(min(projects.count, 8), radius: 4.3, from: -.pi * 0.36, to: .pi * 0.36, y: 0.1)[k]
            let st = step(p, jobs: jobs, soaks: soaks)
            s.nodes.append(SceneNode(id: "project:" + p.name, name: p.name, note: p.state, kind: .project, at: at, radius: 0.8, tall: 0.38, role: "project · \(p.state)", step: st, project: p.name))
            s.links.append(SceneLink("project:" + p.name, "hub"))
        }
        // Processes: the build, test and soak records, one node per project and kind, newest first.
        var seen = Set<String>(), procs: [(String, String, Step)] = []
        for j in jobs { let id = key(j.name) + "|" + j.kind; if seen.insert(id).inserted { procs.append(("\(j.name) \(j.kind)", j.state, j.kind == "tests" ? .check : j.kind == "soak" ? .soak : .build)) } }
        for k in soaks { let id = key(k.project) + "|soak"; if seen.insert(id).inserted { procs.append(("\(k.project) soak", k.state, .soak)) } }
        for (k, p) in procs.prefix(6).enumerated() {
            let spread = procs.count > 1 ? (Double(k) / Double(min(procs.count, 6) - 1) - 0.5) : 0
            let place = Point3(-5.6, 0.2, spread * 7.2)
            let owner = projects.first { key(p.0).hasPrefix(key($0.name)) }?.name
            s.nodes.append(SceneNode(id: "process:\(k):\(p.0)", name: p.0, note: p.1, kind: .process, at: place, radius: 0.5, tall: 0.28, role: "process · \(p.1)", step: p.2, project: owner))
            s.links.append(SceneLink("process:\(k):\(p.0)", owner.map { "project:" + $0 } ?? "hub"))
        }
        // Bots: whoever writes in Messages besides the owner, and whoever records history, except the owner and HubMachine.
        var bots: [String] = []
        for m in i.messages where m.from == .bot && !bots.contains(m.name) { bots.append(m.name) }
        for e in i.records?.history ?? [] where !e.by.isEmpty && e.by != i.host && !bots.contains(e.by) && !(i.messages.contains { $0.from == .owner && $0.name == e.by }) { bots.append(e.by) }
        for (k, b) in bots.prefix(4).enumerated() {
            let at = ring(min(bots.count, 4), radius: 5.4, from: -.pi * 0.64, to: -.pi * 0.36, y: 0.9)[k]
            s.nodes.append(SceneNode(id: "bot:" + b, name: b, note: k == 0 ? "plans · coordinates" : "records · checks", kind: .bot, at: at, radius: 0.9, tall: 0.6, role: "bot"))
            s.links.append(SceneLink("bot:" + b, "hub", flow: true))
        }
        for d in desks { s.links.append(SceneLink("mac:" + d.name, "hub", flow: true)) }
        return s
    }
}

/// Where the camera looks from. Yaw turns around the scene, pitch looks down on it.
public struct Camera: Equatable, Sendable {
    public var yaw = 0.0, pitch = 0.62, zoom = 1.0, panX = 0.0, panY = 0.0
    public init() {}
    public static let start = Camera()
    public mutating func turn(_ dx: Double, _ dy: Double) { yaw += dx * 0.008; pitch = min(1.45, max(0.12, pitch + dy * 0.006)) }
    public mutating func pan(_ dx: Double, _ dy: Double) { panX += dx; panY += dy }
    public mutating func magnify(_ k: Double) { zoom = min(3.5, max(0.35, zoom * k)) }
}

public struct Placed: Equatable, Sendable { public var x, y, depth, scale: Double }

extension Camera {
    /// Turns a point in the scene and lays it flat on the view. Larger depth is farther away.
    public func place(_ p: Point3, in size: (w: Double, h: Double)) -> Placed {
        let cy = cos(yaw), sy = sin(yaw), x1 = p.x * cy + p.z * sy, z1 = -p.x * sy + p.z * cy
        let cp = cos(pitch), sp = sin(pitch), y2 = p.y * cp - z1 * sp, z2 = p.y * sp + z1 * cp
        let unit = min(size.w / 15.5, size.h / 9.2) * zoom
        return Placed(x: size.w / 2 + panX + x1 * unit, y: size.h / 2 + panY - y2 * unit, depth: z2, scale: unit)
    }
}
