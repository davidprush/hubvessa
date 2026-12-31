// The 3D view and the Graph: what they build from the hub, that using them changes nothing on HubMachine, and how they look in every theme.
import XCTest
import SwiftUI
import Metal
@testable import HubvessaCore
@testable import HubvessaUI

final class SceneTests: Scratch {
    private var savedNames: HubProfile?
    override func setUpWithError() throws {
        try super.setUpWithError()
        savedNames = HubNames.current
        HubNames.current = HubProfile(machine: HubNames.machine, bot: HubNames.bot, key: HubNames.key)
    }
    override func tearDownWithError() throws {
        if let savedNames { HubNames.current = savedNames }
        try super.tearDownWithError()
    }
    func input() throws -> SceneInput {
        let s = try store(); try Demo.fill(s, day: Demo.day); try Demo.fillHub(folder)
        let v = Service(s), r = v.answer(Request(.records)).records
        return SceneInput(records: r, telemetry: Demo.telemetry(v.hub), messages: try s.snapshot(for: .owner, thread: HubNames.key, limit: 300).messages, thisMac: Demo.mac)
    }
    func testSceneHasFleetProjectsProcessesAndBots() throws {
        let s = SceneBuilder.build(try input())
        XCTAssertEqual(s.node("hub")?.name, HubNames.machine)
        XCTAssertEqual(s.nodes.filter { $0.kind == .fleet }.map(\.name).sorted(), ["DEMO-STUDIO", "Demo Desk Left", "Demo Desk Right"])
        XCTAssertEqual(s.nodes.filter { $0.kind == .project }.map(\.name), ["Planner", "Seed Shelf", "Rain Log", "Bed Model", "Tool Shed"])
        XCTAssertFalse(s.nodes.filter { $0.kind == .process }.isEmpty)
        XCTAssertTrue(s.nodes.contains { $0.kind == .bot && $0.name == HubNames.bot })
        XCTAssertEqual(Set(s.nodes.map(\.id)).count, s.nodes.count, "every node has its own id")
        let ids = Set(s.nodes.map(\.id)); XCTAssertTrue(s.links.allSatisfy { ids.contains($0.from) && ids.contains($0.to) })
        XCTAssertEqual(s.node("project:Seed Shelf")?.step, .release); XCTAssertEqual(s.node("project:Rain Log")?.step, .soak); XCTAssertEqual(s.node("project:Planner")?.step, .build)
    }
    func testLayersAndFiltersOnlyChangeWhatIsShown() throws {
        let s = SceneBuilder.build(try input())
        XCTAssertTrue(s.shown(layers: [.projects], filter: .all).allSatisfy { $0.kind == .project })
        XCTAssertTrue(s.shown(layers: Set(Layer.allCases), filter: .fleet).allSatisfy { $0.kind == .fleet || $0.kind == .hub || $0.kind == .bot })
        XCTAssertFalse(s.shownLinks(layers: [.fleet, .projects, .processes, .flow], filter: .all).contains { !$0.flow })
        XCTAssertFalse(s.shownLinks(layers: [.fleet, .projects, .processes, .links], filter: .all).contains { $0.flow })
        XCTAssertEqual(s.shown(layers: [], filter: .all), [])
    }
    func testCameraTurnsPansAndZoomsWithinLimits() {
        var c = Camera.start; let a = c.place(Point3(2, 0, 0), in: (w: 800, h: 500))
        c.turn(100, 0); XCTAssertNotEqual(c.place(Point3(2, 0, 0), in: (w: 800, h: 500)).x, a.x)
        c.pan(10, -5); XCTAssertEqual(c.panX, 10); XCTAssertEqual(c.panY, -5)
        c.magnify(100); XCTAssertEqual(c.zoom, 3.5); c.magnify(0.0001); XCTAssertEqual(c.zoom, 0.35)
        c.turn(0, 10_000); XCTAssertEqual(c.pitch, 1.45)
    }
    func testGraphKindsLinksAndFind() throws {
        let g = GraphBuilder.build(try input())
        for k in GraphKind.allCases { XCTAssertGreaterThan(g.count(k), 0, k.rawValue) }
        let ids = Set(g.nodes.map(\.id)); XCTAssertEqual(ids.count, g.nodes.count)
        XCTAssertTrue(g.links.allSatisfy { ids.contains($0.from) && ids.contains($0.to) })
        XCTAssertTrue(g.links.contains { $0.kind == .hosts && $0.from == "hub" })
        XCTAssertTrue(g.links.contains { $0.kind == .routes })
        XCTAssertTrue(g.links.contains { $0.kind == .uses })
        XCTAssertTrue(g.links.contains { $0.kind == .governs })
        XCTAssertTrue(g.links.contains { $0.kind == .part })
        XCTAssertGreaterThan(g.links(of: "hub").count, 3)
        XCTAssertEqual(g.find("planner")?.name, "Planner"); XCTAssertNil(g.find("nothing named this"))
        XCTAssertTrue(g.shown(kinds: [.machine]).nodes.allSatisfy { $0.kind == .machine })
        for n in g.nodes { XCTAssertTrue((-1...1).contains(n.x) && (-1...1).contains(n.y), "\(n.name) is inside the graph") }
    }
    func testAnEmptyHubStillDrawsTheFleet() {
        let s = SceneBuilder.build(SceneInput(records: nil, telemetry: nil, messages: [], thisMac: "DEMO-STUDIO"))
        XCTAssertEqual(s.nodes.map(\.name), [HubNames.machine, "DEMO-STUDIO"])
    }
}

extension WindowTests {
    func stage3() async throws -> AppModel {
        let m = try await loaded(); m.openFleet(.view3D); await m.lookAtHub(now: true); m.openFleet(.graph); await m.lookAtHub(now: true); return m
    }
    func testStage3InEveryThemeAtEverySize() async throws {
        let m = try await stage3()
        for (look, theme) in [(Preferences.Look.dark, "dark"), (.light, "light"), (.huddy, "huddy"), (.slate, "slate")] { for (n, s) in Self.sizes { for seg in [FleetSegment.view3D, .graph] {
            m.setLook(look); m.openFleet(seg); let name = "\(theme)-\(seg == .view3D ? "3d-view" : "graph")\(n == "standard" ? "" : "-" + n)"; check(try await picture(m, name, s), name, m.palette)
        } } }
    }
    func testStage3FollowsMacOS() async throws {
        _ = NSApplication.shared; let m = try await stage3(); XCTAssertEqual(m.prefs.look, .system)
        let was = NSApp.appearance, watch = Appearance(m); defer { NSApp.appearance = was; withExtendedLifetime(watch) {} }
        for (name, look, theme) in [("dark", NSAppearance.Name.darkAqua, Palette.dark), ("light", .aqua, .light)] {
            NSApp.appearance = NSAppearance(named: look); for _ in 0..<40 where m.palette != theme { try await Task.sleep(for: .milliseconds(25)) }
            for seg in [FleetSegment.view3D, .graph] { m.openFleet(seg); let n = "system-macos-\(name)-\(seg == .view3D ? "3d-view" : "graph")"; check(try await picture(m, n, Self.sizes[0].1), n, theme) }
        }
    }
    func testStage3OtherViewsDraw() async throws {
        let m = try await stage3(), size = Self.sizes[2].1
        for look in [Preferences.Look.dark, .slate] {
            m.setLook(look); m.openFleet(.view3D)
            m.viewPick.list = true; _ = try await picture(m, "view-3d-test-list-\(look.rawValue)", size); m.viewPick.list = false
            m.viewPick.layers = [.fleet]; m.viewPick.filter = .fleet; _ = try await picture(m, "view-3d-fleet-only-\(look.rawValue)", size)
            m.viewPick = ViewPick(); m.viewPick.selected = "project:Rain Log"; _ = try await picture(m, "view-3d-project-\(look.rawValue)", size)
            m.viewPick = ViewPick(); m.viewPick.camera.turn(220, 40); m.viewPick.camera.magnify(1.3); _ = try await picture(m, "view-3d-turned-\(look.rawValue)", size)
            m.viewPick = ViewPick()
            m.openFleet(.graph); m.graphPick.kinds = [.machine, .project]; _ = try await picture(m, "view-graph-machines-projects-\(look.rawValue)", size)
            m.graphPick = GraphPick(); m.graphPick.selected = "project:Planner"; _ = try await picture(m, "view-graph-project-\(look.rawValue)", size); m.graphPick = GraphPick()
        }
        m.openPlan(.planning); _ = try await picture(m, "state-later-planning-stage3", size)
    }
    /// Rotating, choosing, filtering and opening linked tabs changes nothing on HubMachine and sends no message.
    func testUsingStage3ChangesNothingOnHubMachine() async throws {
        let m = try await stage3(), root = folder.appending(path: "hub"), before = try fingerprint(root), sources = try Data(contentsOf: folder.appending(path: "sources.json")), rev = try hub.rev
        m.openFleet(.view3D)
        m.viewPick.camera.turn(80, 20); m.viewPick.camera.pan(12, 8); m.viewPick.camera.magnify(1.2); m.viewPick.spin = true
        for l in Layer.allCases { m.viewPick.layers.remove(l); m.viewPick.layers.insert(l) }
        for f in SceneFilter.allCases { m.viewPick.filter = f }
        m.viewPick.list = true; m.viewPick.list = false; m.viewPick = ViewPick()
        for n in m.scene.nodes { m.viewPick.selected = n.id; _ = m.step(for: n) }
        m.viewPick.selected = "project:Planner"
        m.openLinked(.roadmap, project: "Planner", name: "Planner"); XCTAssertEqual(m.tab, .plan); XCTAssertEqual(m.planSegment, .roadmap); XCTAssertEqual(m.roadmapPick.project, "Planner")
        m.openLinked(.history, project: "Planner", name: "Planner"); XCTAssertEqual(m.tab, .records); XCTAssertEqual(m.recordsSegment, .history); XCTAssertEqual(m.historyPick.project, "Planner")
        m.openLinked(.telemetry, project: nil, name: HubNames.machine); XCTAssertEqual(m.tab, .fleet); XCTAssertEqual(m.fleetSegment, .telemetry)
        m.openLinked(.messages, project: nil, name: HubNames.machine); XCTAssertEqual(m.tab, .messages); XCTAssertEqual(m.typed, "")
        m.openFleet(.graph)
        for n in m.graph.nodes { m.graphPick.selected = n.id; _ = m.linkedFiles(n); _ = m.linkedMessages(n.name); _ = m.linkedHistory(n.name, project: nil) }
        for k in GraphKind.allCases { m.graphPick.kinds.remove(k); m.graphPick.kinds.insert(k) }
        m.graphPick.query = "rain"; m.findGraphNode(); XCTAssertEqual(m.graphNode?.name, "Rain Log")
        m.graphPick.query = "zzz"; m.findGraphNode(); XCTAssertTrue(m.graphPick.missing)
        m.graphPick = GraphPick()
        await m.lookAtHub(now: true)
        XCTAssertEqual(try fingerprint(root), before); XCTAssertEqual(try Data(contentsOf: folder.appending(path: "sources.json")), sources); XCTAssertEqual(try hub.rev, rev)
    }
    func testMetalDrawsTheScene() async throws {
        let m = try await stage3()
        guard MetalScene.shared.available else { throw XCTSkip("Metal is not available here") }
        let img = try XCTUnwrap(MetalScene.shared.draw(m.scene, layers: m.viewPick.layers, filter: .all, camera: .start, selected: "hub", ink: .of("dark", dark: true), size: CGSize(width: 600, height: 360)))
        let r = NSBitmapImageRep(cgImage: img); var colors = Set<Int>()
        for y in stride(from: 0, to: r.pixelsHigh, by: 4) { for x in stride(from: 0, to: r.pixelsWide, by: 4) { if let c = r.colorAt(x: x, y: y), c.alphaComponent > 0.1 { colors.insert(Int(c.redComponent * 15) << 8 | Int(c.greenComponent * 15) << 4 | Int(c.blueComponent * 15)) } } }
        XCTAssertGreaterThan(colors.count, 4, "the Metal frame has the slabs in it")
        XCTAssertEqual(MetalScene.hit(m.scene, layers: Set(Layer.allCases), filter: .all, camera: .start, size: CGSize(width: 600, height: 360), at: CGPoint(x: 5, y: 5)), nil)
    }
}
