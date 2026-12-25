// Draws the 3D scene with Metal: slabs for the nodes, lines for links and message flow, and a dotted floor. It draws into a picture, so the view shows the same frame everywhere.
import Foundation
import Metal
import CoreGraphics
import HubvessaCore

/// A colour as Metal uses it.
struct Ink: Equatable { var r: Float, g: Float, b: Float, a: Float = 1
    init(_ hex: UInt32, _ a: Float = 1) { r = Float(hex >> 16 & 255) / 255; g = Float(hex >> 8 & 255) / 255; b = Float(hex & 255) / 255; self.a = a }
    func alpha(_ k: Float) -> Ink { var i = self; i.a *= k; return i }
    func shade(_ k: Float) -> Ink { Ink(r: min(1, r * k), g: min(1, g * k), b: min(1, b * k), a: a) }
    init(r: Float, g: Float, b: Float, a: Float) { self.r = r; self.g = g; self.b = b; self.a = a }
}

/// The colours of the scene in one theme.
struct SceneInk {
    var fleet: Ink, hub: Ink, project: Ink, process: Ink, bot: Ink, line: Ink, flow: Ink, floor: Ink, pick: Ink
    func of(_ k: NodeKind) -> Ink { switch k { case .fleet: fleet; case .hub: hub; case .project: project; case .process: process; case .bot: bot } }
    static func of(_ id: String, dark: Bool) -> SceneInk {
        switch id {
        case "huddy": SceneInk(fleet: Ink(0x2fbf8f), hub: Ink(0x2f8fd6), project: Ink(0x2aa7c9), process: Ink(0xd9a62a), bot: Ink(0x9b6fe0), line: Ink(0x3f7fb5, 0.75), flow: Ink(0xc084fc, 0.9), floor: Ink(0x2d5a8e, 0.55), pick: Ink(0x38bdf8))
        case "huddy-slate": SceneInk(fleet: Ink(0x3fb950), hub: Ink(0x3b82d6), project: Ink(0x3aa0c4), process: Ink(0xd29922), bot: Ink(0xbc8cff), line: Ink(0x5a6b80, 0.8), flow: Ink(0xbc8cff, 0.9), floor: Ink(0x484f58, 0.7), pick: Ink(0x4493f8))
        default: dark
            ? SceneInk(fleet: Ink(0x34b27b), hub: Ink(0x2f7fe0), project: Ink(0x3f9fd6), process: Ink(0xd9a834), bot: Ink(0xa46fe6), line: Ink(0x6f8db3, 0.7), flow: Ink(0xbf8cf5, 0.9), floor: Ink(0x7f93b0, 0.45), pick: Ink(0x0a84ff))
            : SceneInk(fleet: Ink(0x6cc79a), hub: Ink(0x6aa8f0), project: Ink(0x86c4e8), process: Ink(0xe6c266), bot: Ink(0xc3a3ee), line: Ink(0x8aa2c0, 0.8), flow: Ink(0xa678e0, 0.9), floor: Ink(0x9fb0c6, 0.6), pick: Ink(0x007aff))
        }
    }
}

final class MetalScene: @unchecked Sendable {
    static let shared = MetalScene()
    let device: MTLDevice?, queue: MTLCommandQueue?, solid: MTLRenderPipelineState?, dashed: MTLRenderPipelineState?
    var available: Bool { solid != nil }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct VIn { packed_float2 pos; packed_float4 color; float along; };
    struct VOut { float4 pos [[position]]; float4 color; float along; };
    vertex VOut scene_vertex(uint i [[vertex_id]], const device VIn* v [[buffer(0)]], constant float2& size [[buffer(1)]]) {
        VOut o; float2 p = v[i].pos; o.pos = float4(p.x / size.x * 2 - 1, 1 - p.y / size.y * 2, 0, 1); o.color = v[i].color; o.along = v[i].along; return o;
    }
    fragment float4 solid_fragment(VOut i [[stage_in]]) { return float4(i.color.rgb * i.color.a, i.color.a); }
    fragment float4 dashed_fragment(VOut i [[stage_in]]) { if (fract(i.along / 9.0) > 0.55) discard_fragment(); return float4(i.color.rgb * i.color.a, i.color.a); }
    """

    init() {
        device = MTLCreateSystemDefaultDevice(); queue = device?.makeCommandQueue()
        guard let d = device, let lib = try? d.makeLibrary(source: Self.source, options: nil) else { solid = nil; dashed = nil; return }
        func pipe(_ f: String) -> MTLRenderPipelineState? {
            let p = MTLRenderPipelineDescriptor(); p.vertexFunction = lib.makeFunction(name: "scene_vertex"); p.fragmentFunction = lib.makeFunction(name: f)
            p.colorAttachments[0].pixelFormat = .bgra8Unorm
            p.colorAttachments[0].isBlendingEnabled = true
            p.colorAttachments[0].rgbBlendOperation = .add; p.colorAttachments[0].alphaBlendOperation = .add
            p.colorAttachments[0].sourceRGBBlendFactor = .one; p.colorAttachments[0].sourceAlphaBlendFactor = .one
            p.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha; p.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try? d.makeRenderPipelineState(descriptor: p)
        }
        solid = pipe("solid_fragment"); dashed = pipe("dashed_fragment")
    }

    struct Vertex { var x: Float, y: Float, r: Float, g: Float, b: Float, a: Float, along: Float }

    /// One frame of the scene, drawn by Metal into a picture. Returns nil when Metal is not available.
    func draw(_ scene: SpaceScene, layers: Set<Layer>, filter: SceneFilter, camera: Camera, selected: String?, ink: SceneInk, size: CGSize, scale: CGFloat = 2) -> CGImage? {
        guard let d = device, let q = queue, let solid, let dashed, size.width > 1, size.height > 1 else { return nil }
        let w = Int(size.width * scale), h = Int(size.height * scale)
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        td.usage = [.renderTarget]; td.storageMode = .shared
        guard let tex = d.makeTexture(descriptor: td) else { return nil }
        var tris: [Vertex] = [], lines: [Vertex] = [], dashes: [Vertex] = []
        let view = (w: Double(size.width), h: Double(size.height)), s = Double(scale)
        func pt(_ p: Point3) -> (Double, Double, Double) { let q = camera.place(p, in: view); return (q.x * s, q.y * s, q.depth) }
        func v(_ p: (Double, Double), _ c: Ink, _ along: Double = 0) -> Vertex { Vertex(x: Float(p.0), y: Float(p.1), r: c.r, g: c.g, b: c.b, a: c.a, along: Float(along)) }

        // The floor: a grid of dots under the scene.
        for i in -7...7 { for j in -5...5 {
            let (x, y, _) = pt(Point3(Double(i) * 0.9, -0.75, Double(j) * 0.9)), r = 1.1 * s
            let c = ink.floor
            tris += [v((x - r, y - r), c), v((x + r, y - r), c), v((x + r, y + r), c), v((x - r, y - r), c), v((x + r, y + r), c), v((x - r, y + r), c)]
        } }

        let nodes = scene.shown(layers: layers, filter: filter), byId = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        // Links first, so the slabs sit on top of them.
        for l in scene.shownLinks(layers: layers, filter: filter) {
            guard let a = byId[l.from], let b = byId[l.to] else { continue }
            let pa = pt(a.at + Point3(0, a.tall / 2, 0)), pb = pt(b.at + Point3(0, b.tall / 2, 0))
            let len = hypot(pb.0 - pa.0, pb.1 - pa.1), n = max(1, Int(len / (1.2 * s)))
            let lit = selected != nil && (l.from == selected || l.to == selected)
            let c = l.flow ? ink.flow : (lit && !l.flow && (a.kind == .fleet || b.kind == .fleet) ? ink.fleet.alpha(0.95) : ink.line.alpha(lit ? 1 : 0.8))
            let width = (lit ? 1.3 : 0.8) * s
            for k in 0..<n {
                let t0 = Double(k) / Double(n), t1 = Double(k + 1) / Double(n)
                let p0 = (pa.0 + (pb.0 - pa.0) * t0, pa.1 + (pb.1 - pa.1) * t0), p1 = (pa.0 + (pb.0 - pa.0) * t1, pa.1 + (pb.1 - pa.1) * t1)
                let dx = p1.0 - p0.0, dy = p1.1 - p0.1, m = max(0.001, hypot(dx, dy)), ox = -dy / m * width, oy = dx / m * width
                let quad = [v((p0.0 + ox, p0.1 + oy), c, len * t0 / s), v((p0.0 - ox, p0.1 - oy), c, len * t0 / s), v((p1.0 - ox, p1.1 - oy), c, len * t1 / s), v((p0.0 + ox, p0.1 + oy), c, len * t0 / s), v((p1.0 - ox, p1.1 - oy), c, len * t1 / s), v((p1.0 + ox, p1.1 + oy), c, len * t1 / s)]
                if l.flow { dashes += quad } else { tris += quad }
            }
        }
        // Slabs, far ones first.
        for n in nodes.sorted(by: { camera.place($0.at, in: view).depth > camera.place($1.at, in: view).depth }) {
            let r = n.radius, top = n.at.y + n.tall, bottom = n.at.y
            let corners = [Point3(-r, 0, -r * 0.8), Point3(r, 0, -r * 0.8), Point3(r, 0, r * 0.8), Point3(-r, 0, r * 0.8)]
            let tops = corners.map { pt(n.at + Point3($0.x, n.tall, $0.z)) }, bots = corners.map { pt(n.at + Point3($0.x, 0, $0.z)) }
            _ = top; _ = bottom
            let base = ink.of(n.kind), chosen = n.id == selected
            // Side faces: the two that face the camera.
            for k in 0..<4 {
                let j = (k + 1) % 4
                let a = tops[k], b = tops[j], c = bots[j], e = bots[k]
                let area = (b.0 - a.0) * (e.1 - a.1) - (e.0 - a.0) * (b.1 - a.1)
                guard area > 0 else { continue }
                let shade: Float = k % 2 == 0 ? 0.72 : 0.58
                let col = base.shade(shade)
                tris += [v((a.0, a.1), col), v((b.0, b.1), col), v((c.0, c.1), col), v((a.0, a.1), col), v((c.0, c.1), col), v((e.0, e.1), col)]
            }
            let face = base.shade(chosen ? 1.12 : 1.0)
            tris += [v((tops[0].0, tops[0].1), face), v((tops[1].0, tops[1].1), face), v((tops[2].0, tops[2].1), face), v((tops[0].0, tops[0].1), face), v((tops[2].0, tops[2].1), face), v((tops[3].0, tops[3].1), face)]
            let edge = chosen ? ink.pick : base.shade(1.35).alpha(0.9), ew = (chosen ? 1.6 : 0.8) * s
            func line(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ c: Ink) {
                let dx = b.0 - a.0, dy = b.1 - a.1, m = max(0.001, hypot(dx, dy)), ox = -dy / m * ew, oy = dx / m * ew
                lines += [v((a.0 + ox, a.1 + oy), c), v((a.0 - ox, a.1 - oy), c), v((b.0 - ox, b.1 - oy), c), v((a.0 + ox, a.1 + oy), c), v((b.0 - ox, b.1 - oy), c), v((b.0 + ox, b.1 + oy), c)]
            }
            for k in 0..<4 { let j = (k + 1) % 4; line(tops[k], tops[j], edge); line(bots[k], bots[j], edge.alpha(0.6)); line(tops[k], bots[k], edge.alpha(0.8)) }
        }

        let rp = MTLRenderPassDescriptor(); rp.colorAttachments[0].texture = tex; rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .store
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let cb = q.makeCommandBuffer(), let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return nil }
        var dims = SIMD2<Float>(Float(w), Float(h))
        func paint(_ vs: [Vertex], _ p: MTLRenderPipelineState) {
            guard !vs.isEmpty, let b = d.makeBuffer(bytes: vs, length: vs.count * MemoryLayout<Vertex>.stride) else { return }
            enc.setRenderPipelineState(p); enc.setVertexBuffer(b, offset: 0, index: 0); enc.setVertexBytes(&dims, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vs.count)
        }
        paint(tris, solid); paint(lines, solid); paint(dashes, dashed)
        enc.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        tex.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Which node is under a point in the view, if any. The nearest slab wins.
    static func hit(_ scene: SpaceScene, layers: Set<Layer>, filter: SceneFilter, camera: Camera, size: CGSize, at p: CGPoint) -> String? {
        let view = (w: Double(size.width), h: Double(size.height))
        var best: (String, Double)?
        for n in scene.shown(layers: layers, filter: filter) {
            let c = camera.place(n.at + Point3(0, n.tall / 2, 0), in: view), rx = n.radius * c.scale * 1.25, ry = n.radius * c.scale * 0.95 + n.tall * c.scale
            let dx = (Double(p.x) - c.x) / rx, dy = (Double(p.y) - c.y) / ry
            if dx * dx + dy * dy <= 1, best == nil || c.depth < best!.1 { best = (n.id, c.depth) }
        }
        return best?.0
    }
}
