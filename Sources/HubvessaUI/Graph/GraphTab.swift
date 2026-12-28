// The Graph: how machines, projects, bots, roadmap items, rules and skills relate. Read only; choosing a node only shows what it links to.
import SwiftUI
import AppKit
import HubvessaCore

func graphTone(_ k: GraphKind) -> Tone { switch k { case .machine: .good; case .project: .cyan; case .bot: .plum; case .roadmap: .accent; case .rule: .bad; case .skill: .warn } }

struct GraphSide: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        let g = m.graph
        SideList("Graph mode of the 3D view, read-only. Drawn natively.") {
            Head("NODE KINDS")
            ForEach(GraphKind.allCases, id: \.self) { k in
                let on = m.graphPick.kinds.contains(k)
                SideRow(lit: false) { if on { m.graphPick.kinds.remove(k) } else { m.graphPick.kinds.insert(k) } } _: {
                    Tick(on: on); Dot(graphTone(k)); Name(k.rawValue); Spacer(minLength: 4); Note("\(g.count(k))", .muted)
                }.accessibilityLabel("\(k.rawValue), \(on ? "shown" : "hidden")")
            }
            Head("LINK KINDS")
            ForEach(LinkKind.allCases, id: \.self) { k in
                HStack(spacing: 8) { Rectangle().fill(linkColor(k, p)).frame(width: 18, height: 2); Note(k.rawValue, size: 12) }.frame(height: 20)
            }
            Head("MODE")
            SideRow(lit: true) { m.tab = .graph } _: { Dot(.accent); Name("Graph") }
            SideRow(lit: false) { m.tab = .view3D } _: { Dot(.muted); Name("3D") }
        }
    }
}
func linkColor(_ k: LinkKind, _ p: Palette) -> Color {
    switch k { case .hosts: p.gn; case .builds: p.cy; case .checks: p.ac; case .routes: p.pu; case .governs: p.rd; case .uses: p.am; case .part: p.t2; case .soaks: p.cy }
}

struct GraphStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Pill(.plum, "STAGE 3 · APPROVED ORDER"); Pill(.plain, "READ-ONLY")
        Segments(["3D", "Graph"], 1) { if $0 == 0 { m.tab = .view3D } }
        // The selected pill lives in the strip, so it never covers a node label in the canvas.
        if let s = m.graphNode { Pill(.accent, "SELECTED · \(s.name.uppercased())").lineLimit(1) }
        Spacer()
        Field("Find a node…", $m.graphPick.query) { m.findGraphNode() }.frame(width: 190)
        Btn("Fit") { m.graphPick.zoom = 1; m.graphPick.panX = 0; m.graphPick.panY = 0 }
        Btn("Reset") { m.graphPick = GraphPick() }
    }
}
extension AppModel {
    func findGraphNode() {
        if let n = graph.find(graphPick.query) { graphPick.selected = n.id; graphPick.missing = false; graphPick.kinds.insert(n.kind) } else { graphPick.missing = !graphPick.query.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}

struct GraphTab: View {
    @ObservedObject var m: AppModel
    var body: some View {
        let g = m.graph, shown = g.shown(kinds: m.graphPick.kinds)
        Halves("graph", 0.28) {
            Panel("GRAPH", "\(shown.nodes.count) nodes · \(shown.links.count) links · click a node to see its links", fill: true) {
                if shown.nodes.isEmpty { Waiting(m: m, title: "Nothing to draw yet", text: "The graph is drawn from the roadmap, rules, skills, history and messages on \(HubNames.machine).") }
                else { GraphCanvas(m: m) }
                if m.graphPick.missing { Note("No node has that name.", .warn) }
            }
        } right: { GraphDetails(m: m) }
    }
}

struct GraphCanvas: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        GeometryReader { geo in
            let size = geo.size, g = m.graph.shown(kinds: m.graphPick.kinds), sel = m.graphNode?.id
            let near = Set(g.links.filter { $0.from == sel || $0.to == sel }.flatMap { [$0.from, $0.to] })
            let z = m.graphPick.zoom, panX = m.graphPick.panX, panY = m.graphPick.panY // read here, where the view is on the main actor, and not inside the drawing
            ZStack(alignment: .topTrailing) {
                Canvas { c, s in
                    func at(_ n: GraphNode) -> CGPoint { CGPoint(x: s.width / 2 + (n.x * s.width * 0.5) * z + panX, y: s.height / 2 + (n.y * s.height * 0.5) * z + panY) }
                    for l in g.links {
                        guard let a = g.nodes.first(where: { $0.id == l.from }), let b = g.nodes.first(where: { $0.id == l.to }) else { continue }
                        let lit = sel != nil && (l.from == sel || l.to == sel)
                        var path = Path(); path.move(to: at(a)); path.addLine(to: at(b))
                        c.stroke(path, with: .color(lit ? linkColor(l.kind, p) : p.mu.opacity(p.dark ? 0.32 : 0.38)), lineWidth: lit ? 1.8 : 1)
                    }
                    for n in g.nodes {
                        let q = at(n), on = n.id == sel, fade = sel == nil || near.contains(n.id) || on ? 1.0 : 0.55
                        let tone = n.id == "hub" ? p.gn : p.tone(graphTone(n.kind))
                        let r: CGFloat = n.id == "hub" ? 25 : 10
                        let shape = nodePath(n.kind, q, n.id == "hub" ? 25 : (n.kind == .rule || n.kind == .roadmap || n.kind == .skill ? 11 : 10))
                        _ = r
                        c.fill(shape, with: .color(tone.opacity((n.id == "hub" ? 0.55 : 0.38) * fade)))
                        c.stroke(shape, with: .color(on ? p.ac : tone.opacity(fade)), lineWidth: on ? 2.5 : 1.4)
                    }
                }
                ForEach(g.nodes) { n in
                    let q = point(n, size)
                    VStack(spacing: 0) {
                        Text(n.name).font(.ui(n.id == "hub" ? 12 : 11, .semibold)).foregroundStyle(n.id == sel ? p.ac : p.tx).lineLimit(2).multilineTextAlignment(.center).frame(maxWidth: n.kind == .skill ? 118 : 104)
                        if n.id == "hub" { Text(n.note.components(separatedBy: " · ").first ?? "").font(p.label(9.5)).foregroundStyle(p.t2) }
                    }.position(x: min(max(q.x, 56), size.width - 56), y: n.id == "hub" ? q.y : q.y + (n.kind == .skill ? -24 : 24)).allowsHitTesting(false)
                }
                GraphInput(m: m)
            }.frame(width: size.width, height: size.height).clipped().contentShape(Rectangle())
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    func point(_ n: GraphNode, _ s: CGSize) -> CGPoint {
        let z = m.graphPick.zoom
        return CGPoint(x: s.width / 2 + (n.x * s.width * 0.5) * z + m.graphPick.panX, y: s.height / 2 + (n.y * s.height * 0.5) * z + m.graphPick.panY)
    }
    func nodePath(_ k: GraphKind, _ q: CGPoint, _ r: CGFloat) -> Path {
        switch k {
        case .rule, .roadmap: var t = Path(); t.move(to: CGPoint(x: q.x, y: q.y - r)); t.addLine(to: CGPoint(x: q.x + r, y: q.y)); t.addLine(to: CGPoint(x: q.x, y: q.y + r)); t.addLine(to: CGPoint(x: q.x - r, y: q.y)); t.closeSubpath(); return t
        case .skill: return Path(roundedRect: CGRect(x: q.x - r * 0.85, y: q.y - r * 0.85, width: r * 1.7, height: r * 1.7), cornerRadius: 2)
        default: return Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r))
        }
    }
}

/// Click a node to choose it, drag to move the graph, scroll to zoom.
struct GraphInput: NSViewRepresentable {
    let m: AppModel
    func makeNSView(context: Context) -> Pad { let v = Pad(); v.model = m; return v }
    func updateNSView(_ v: Pad, context: Context) { v.model = m }
    final class Pad: NSView {
        var model: AppModel?
        var start = CGPoint.zero, moved = false
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) { start = convert(e.locationInWindow, from: nil); moved = false }
        override func mouseDragged(with e: NSEvent) {
            guard let m = model else { return }
            let at = convert(e.locationInWindow, from: nil)
            if hypot(at.x - start.x, at.y - start.y) > 2 { moved = true }
            if moved { m.graphPick.panX += at.x - start.x; m.graphPick.panY += at.y - start.y }
            start = at
        }
        override func mouseUp(with e: NSEvent) {
            guard let m = model, !moved else { return }
            let at = convert(e.locationInWindow, from: nil), s = bounds.size, z = m.graphPick.zoom
            var best: (String, CGFloat)?
            for n in m.graph.shown(kinds: m.graphPick.kinds).nodes {
                let q = CGPoint(x: s.width / 2 + n.x * s.width * 0.5 * z + m.graphPick.panX, y: s.height / 2 + n.y * s.height * 0.5 * z + m.graphPick.panY)
                let d = hypot(q.x - at.x, q.y - at.y)
                if d < (n.id == "hub" ? 30 : 16), best == nil || d < best!.1 { best = (n.id, d) }
            }
            if let b = best { m.graphPick.selected = b.0 }
        }
        override func scrollWheel(with e: NSEvent) { guard let m = model else { return }; m.graphPick.zoom = min(3, max(0.4, m.graphPick.zoom * (1 + Double(e.scrollingDeltaY) * 0.004))) }
    }
}

struct GraphDetails: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        let n = m.graphNode, g = m.graph
        let links = n.map { g.links(of: $0.id) } ?? []
        let project = n?.kind == .project ? n?.ref : nil
        Panel("SELECTED · \(n?.name.uppercased() ?? "NOTHING")", n.map { $0.id == "hub" ? "machine · hub" : $0.kind.one } ?? "") {
            if let n {
                Pair("Role", n.id == "hub" ? "hub · message server · build host" : n.note.isEmpty ? n.kind.one : n.note)
                Pair("Links", "\(links.count)")
                if n.id == "hub", let t = m.telemetry { Pair("Swap", String(format: "%.2f / %.0f GB", Double(t.now.swap) / 1_073_741_824, max(2, Double(t.now.swapTotal) / 1_073_741_824))) }
                Pair("Models", "none, by rule")
                if !links.isEmpty {
                    ScrollView { VStack(alignment: .leading, spacing: 3) { ForEach(links.indices.prefix(3), id: \.self) { i in
                        Button { m.graphPick.selected = links[i].other.id; m.graphPick.kinds.insert(links[i].other.kind) } label: {
                            HStack(spacing: 6) { Circle().fill(p.tone(graphTone(links[i].other.kind))).frame(width: 6, height: 6); Name(links[i].other.name); Spacer(minLength: 4); Note(links[i].link.kind.rawValue, .muted, size: 11) }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    } } }.frame(height: CGFloat(min(links.count, 3)) * 18)
                }
            } else { Para("Click a node to see its links.") }
        }
        let msgs = n.map { m.linkedMessages($0.name) } ?? []
        Panel("LINKED MESSAGES", "\(msgs.count)") {
            if msgs.isEmpty { Para("No message names this node.", .muted) }
            ForEach(msgs.prefix(2)) { x in Button { m.reveal(x); m.tab = .messages } label: { HStack(spacing: 6) { Dot(.accent); Note("\(x.name) · \(When.short(x.sent))", .muted, size: 11).fixedSize(); Name(x.preview) }.contentShape(Rectangle()) }.buttonStyle(.plain) }
        }
        let files = n.map { m.linkedFiles($0) } ?? []
        Panel("LINKED FILES", files.count > 2 ? "2 shown of \(files.count)" : "\(files.count)") {
            if files.isEmpty { Para("No file on \(HubNames.machine) is named after this node.", .muted) }
            ForEach(files.prefix(2), id: \.path) { f in Button { m.folder = (f.path as NSString).deletingLastPathComponent; m.tab = .files; Task { await m.openFolder(m.folder); await m.pickFile(f.path) } } label: {
                HStack(spacing: 6) { Note((f.name as NSString).pathExtension.uppercased(), .accent, size: 10).frame(width: 26, alignment: .leading); Name(f.name) }.contentShape(Rectangle())
            }.buttonStyle(.plain) }
        }
        let hist = n.map { m.linkedHistory($0.name, project: project) } ?? []
        Panel("LINKED HISTORY", "\(hist.count)", fill: true) {
            if hist.isEmpty { Para("No history entry names this node.", .muted) }
            ForEach(hist.prefix(2)) { e in Button { m.historyPick = HistoryPick(); m.historyPick.entry = e.id; m.tab = .history } label: {
                HStack(spacing: 6) { Pill(e.kind == "rule" ? .bad : e.kind == "decision" ? .warn : .accent, e.kind); Note("\(When.short(e.when).components(separatedBy: " ").prefix(2).joined(separator: " ")) · \(e.event)", .text, size: 11.5) }.contentShape(Rectangle())
            }.buttonStyle(.plain) }
            Spacer(minLength: 0)
        }
    }
}
