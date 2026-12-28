// The 3D view: a Metal scene of the fleet, projects, processes and message flow, with a list to fall back on. Read only.
import SwiftUI
import AppKit
import HubvessaCore

func kindTone(_ k: NodeKind) -> Tone { switch k { case .fleet: .good; case .hub: .accent; case .project: .cyan; case .process: .warn; case .bot: .plum } }

/// A small square check box, drawn the same way in every theme.
struct Tick: View {
    @Environment(\.pal) private var p
    let on: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: p.native ? 4 : 2).fill(on ? p.ac : .clear).frame(width: 14, height: 14)
            .overlay(RoundedRectangle(cornerRadius: p.native ? 4 : 2).strokeBorder(on ? p.ac : p.bs, lineWidth: 1))
            .overlay { if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white) } }
    }
}

struct View3DSide: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        let s = m.scene
        SideList("Stage 3, approved order. Layout ideas from Archify's 3D view, rebuilt natively with Metal.") {
            Head("LAYERS")
            ForEach(Layer.allCases, id: \.self) { l in
                let on = m.viewPick.layers.contains(l)
                SideRow(lit: false) { if on { m.viewPick.layers.remove(l) } else { m.viewPick.layers.insert(l) } } _: {
                    Tick(on: on); Name(l.rawValue); Spacer(minLength: 4)
                    Note(l == .flow ? (m.online ? "live" : "offline") : "\(s.count(l))", .muted)
                }.accessibilityLabel("\(l.rawValue), \(on ? "shown" : "hidden")")
            }
            Head("PROJECTS")
            ForEach(s.nodes.filter { $0.kind == .project }) { n in
                SideRow(lit: n.id == m.sceneNode?.id) { m.viewPick.selected = n.id } _: { Dot(.cyan); Name(n.name); Spacer(minLength: 4); if let st = n.step { Note(st.title.lowercased(), .muted) } }
            }
            if !s.nodes.contains(where: { $0.kind == .project }) { Para(m.records == nil ? "Projects appear when the roadmap is read from \(HubNames.machine)." : "The roadmap on \(HubNames.machine) lists no projects.") }
        }
    }
}

struct View3DStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Pill(.plum, "STAGE 3 · APPROVED ORDER"); Pill(.plain, "READ-ONLY")
        Spacer()
        Segments(SceneFilter.allCases.map(\.rawValue), SceneFilter.allCases.firstIndex(of: m.viewPick.filter) ?? 3) { m.viewPick.filter = SceneFilter.allCases[$0] }
        Btn(m.viewPick.spin ? "Stop spin" : "Spin") { m.viewPick.spin.toggle() }.disabled(m.viewPick.list)
        Btn("Reset camera") { m.viewPick.camera = .start; m.viewPick.spin = false }
        Btn(m.viewPick.list ? "3D view" : "Test list") { m.viewPick.list.toggle() }
    }
}

struct View3DTab: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Halves("3d view", 0.29) {
            Panel(m.viewPick.list || !MetalScene.shared.available ? "LIST" : "3D VIEW", m.viewPick.list || !MetalScene.shared.available ? "\(m.scene.nodes.count) nodes · Metal is not used for this list" : "\(m.scene.shown(layers: m.viewPick.layers, filter: m.viewPick.filter).count) nodes · Metal", fill: true) {
                if m.viewPick.list || !MetalScene.shared.available { TestList(m: m) } else { SceneCanvas(m: m) }
                if !MetalScene.shared.available { Para("Metal is not available on this Mac, so the 3D view shows its list instead.", .muted) }
                ProcessStrip(m: m)
                HStack { Note("Stage 3, approved order. Layout ideas from Archify's 3D view, rebuilt natively with Metal.", .muted, size: 11); Spacer(); Note("Drag to rotate · ⌥ drag to pan · scroll to zoom · click a node to open its details", .muted, size: 11) }
            }
        } right: {
            View3DDetails(m: m)
        }
    }
}

struct TestList: View {
    @ObservedObject var m: AppModel
    var body: some View {
        let s = m.scene, nodes = s.shown(layers: m.viewPick.layers, filter: m.viewPick.filter)
        Rows([Col("Node", 1.4), Col("Kind"), Col("About", 1.6), Col("Links")], nodes, chosen: m.sceneNode?.id) { m.viewPick.selected = $0.id } cells: { n in
            [.name(n.name), .tone(n.kind.title, kindTone(n.kind)), .text(n.note), .text("\(s.links.filter { $0.from == n.id || $0.to == n.id }.count)")]
        }
    }
}

/// The process of the chosen node: Plan, Build, Check, Soak, Release.
struct ProcessStrip: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        let step = m.sceneNode.flatMap { m.step(for: $0) }
        HStack(spacing: 0) {
            Note("PROCESS", .muted, size: 11).frame(width: 62, alignment: .leading)
            ForEach(Step.allCases, id: \.self) { s in
                let done = step.map { s.rawValue < $0.rawValue } ?? false, now = s == step
                VStack(spacing: 4) {
                    ZStack {
                        GeometryReader { g in
                            let mid = g.size.width / 2
                            if s != .plan { Rectangle().fill(done || now ? p.am : p.bs).frame(width: mid, height: 1.5).position(x: mid / 2, y: 7) }
                            if s != .release { Rectangle().fill(done ? p.am : p.bs).frame(width: mid, height: 1.5).position(x: mid + mid / 2, y: 7) }
                        }
                        Circle().fill(now ? p.am : p.card).frame(width: 13, height: 13).overlay(Circle().strokeBorder(done || now ? p.am : p.bs, lineWidth: 1.5))
                    }.frame(height: 14)
                    Note(s.title, now ? .warn : .muted, size: 11)
                }.frame(maxWidth: .infinity)
            }
        }.padding(.vertical, 6).accessibilityElement(children: .combine).accessibilityLabel("Process").accessibilityValue(step?.title ?? "none")
    }
}

struct View3DDetails: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        let n = m.sceneNode, s = m.scene, project = n.flatMap { m.project(for: $0) }
        Panel("SELECTED · \(n?.name.uppercased() ?? "NOTHING")", n?.kind.title ?? "") {
            if let n {
                Pair("Role", n.role.isEmpty ? n.kind.title : n.role)
                if n.kind == .hub, let t = m.telemetry { Pair("Swap", String(format: "%.2f / %.0f GB", Double(t.now.swap) / 1_073_741_824, max(2, Double(t.now.swapTotal) / 1_073_741_824))) }
                Pair("Models", "none, by rule")
                if n.kind == .hub {
                    Pair("Linked Macs", "\(s.nodes.filter { $0.kind == .fleet }.count) Macs")
                    Pair("Projects hosted", "\(s.nodes.filter { $0.kind == .project }.count)")
                } else {
                    Pair("Links", "\(s.links.filter { !$0.flow && ($0.from == n.id || $0.to == n.id) }.count)")
                    if !n.note.isEmpty { Pair("State", n.note) }
                }
            } else { Para("Click a node to see its details.") }
        }
        Panel("PROCESS", project.map { "\($0.name) · \($0.state)" } ?? "selected project") {
            let step = n.flatMap { m.step(for: $0) }
            Wrap(gap: 5) { ForEach(Step.allCases, id: \.self) { st in Pill(st == step ? .good : .muted, st.title.lowercased()) } }
            Para("Each project node shows where it is: plan, build, independent check, soak, release.", .muted)
        }
        Panel("OPEN FROM HERE", "only moves to that tab", fill: true) {
            Wrap(gap: 7) {
                ForEach([Tab.roadmap, .history, .files, .telemetry, .messages], id: \.self) { t in Btn(t == .messages ? "Message" : t.title) { if let n { m.openLinked(t, project: project?.name, name: n.name) } }.disabled(n == nil) }
            }
            Spacer(minLength: 0)
        }
    }
}

/// The Metal picture, with the labels of the nodes over it, and the mouse and trackpad.
struct SceneCanvas: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    @State private var image: CGImage?
    @State private var drawn = ""

    var body: some View {
        GeometryReader { g in
            let size = g.size, scene = m.scene
            ZStack(alignment: .topLeading) {
                if let image { Image(decorative: image, scale: 2).resizable().frame(width: size.width, height: size.height) }
                legend
                labels(scene, size)
                ScenePointer(m: m, size: size)
            }
            .frame(width: size.width, height: size.height).clipped().contentShape(Rectangle())
            .task(id: key(size)) { await redraw(size) }
            .onReceive(Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()) { _ in if m.viewPick.spin { m.viewPick.camera.yaw += 0.012 } }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    var legend: some View {
        HStack(spacing: 6) { Pill(.good, "fleet"); Pill(.cyan, "projects"); Pill(.warn, "processes"); Pill(.plum, "bots") }.padding(10).frame(maxWidth: .infinity, alignment: .trailing)
    }
    func key(_ size: CGSize) -> String {
        let c = m.viewPick.camera
        return "\(size)|\(c)|\(m.viewPick.layers)|\(m.viewPick.filter)|\(m.viewPick.selected ?? "")|\(p.id)|\(m.scene)"
    }
    func redraw(_ size: CGSize) async {
        let k = key(size); guard k != drawn else { return }
        let img = MetalScene.shared.draw(m.scene, layers: m.viewPick.layers, filter: m.viewPick.filter, camera: m.viewPick.camera, selected: m.sceneNode?.id, ink: .of(p.id, dark: p.dark), size: size)
        image = img; drawn = k
        if img == nil { m.viewPick.list = true }
    }
    func labels(_ scene: SpaceScene, _ size: CGSize) -> some View {
        let view = (w: Double(size.width), h: Double(size.height))
        return ForEach(scene.shown(layers: m.viewPick.layers, filter: m.viewPick.filter)) { n in
            let c = m.viewPick.camera.place(n.at + Point3(0, n.tall, 0), in: view)
            // Processes sit in a column, so their labels go beside the slab; the others go above it.
            let side = n.kind == .process
            VStack(alignment: side ? .leading : .center, spacing: 0) {
                Text(n.name).font(.ui(12, .semibold)).foregroundStyle(n.id == m.sceneNode?.id ? p.ac : p.tx)
                if !n.note.isEmpty { Text(n.note).font(p.label(10)).foregroundStyle(p.mu) }
            }.padding(.horizontal, 4).padding(.vertical, 1).background(RoundedRectangle(cornerRadius: 4).fill(p.win.opacity(p.native ? 0.72 : 0.8))).fixedSize().position(x: side ? c.x + n.radius * c.scale + 46 : c.x, y: side ? c.y : c.y - (n.note.isEmpty ? 22 : 30)).allowsHitTesting(false)
        }
    }
}

/// Mouse and trackpad over the scene: drag to rotate, option-drag to pan, scroll or pinch to zoom, click to choose a node.
struct ScenePointer: NSViewRepresentable {
    let m: AppModel, size: CGSize
    func makeNSView(context: Context) -> InputView { let v = InputView(); v.model = m; return v }
    func updateNSView(_ v: InputView, context: Context) { v.model = m }

    final class InputView: NSView {
        var model: AppModel?
        var start = CGPoint.zero, moved = false, panning = false
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) { start = convert(e.locationInWindow, from: nil); moved = false; panning = e.modifierFlags.contains(.option) }
        override func mouseDragged(with e: NSEvent) {
            guard let m = model else { return }
            let at = convert(e.locationInWindow, from: nil), dx = at.x - start.x, dy = at.y - start.y
            if hypot(dx, dy) > 2 { moved = true }
            if panning || e.modifierFlags.contains(.option) { m.viewPick.camera.pan(dx, dy) } else { m.viewPick.camera.turn(dx, dy) }
            start = at
        }
        override func mouseUp(with e: NSEvent) {
            guard let m = model, !moved else { return }
            let at = convert(e.locationInWindow, from: nil)
            if let id = MetalScene.hit(m.scene, layers: m.viewPick.layers, filter: m.viewPick.filter, camera: m.viewPick.camera, size: bounds.size, at: at) { m.viewPick.selected = id }
        }
        override func scrollWheel(with e: NSEvent) { model?.viewPick.camera.magnify(1 + Double(e.scrollingDeltaY) * (e.hasPreciseScrollingDeltas ? 0.004 : 0.04)) }
        override func magnify(with e: NSEvent) { model?.viewPick.camera.magnify(1 + Double(e.magnification)) }
        override func rightMouseDown(with e: NSEvent) { start = convert(e.locationInWindow, from: nil) }
        override func rightMouseDragged(with e: NSEvent) { let at = convert(e.locationInWindow, from: nil); model?.viewPick.camera.pan(at.x - start.x, at.y - start.y); start = at }
    }
}
