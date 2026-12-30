// One picture at a time, large, over the window: zoom, the ones before and after, and Save.
import SwiftUI
import HubvessaCore

struct Lightbox: Equatable {
    var files: [Attachment], at: Int
    var hubFiles: [HubFile]? = nil
    var approved: Set<String> = []
    var file: Attachment { files[at] }
    mutating func move(_ n: Int) { at = min(max(0, at + n), files.count - 1) }
}
enum Zoom {
    static let least: CGFloat = 1, most: CGFloat = 8, step: CGFloat = 1.25
    static func clamp(_ z: CGFloat) -> CGFloat { min(max(z, least), most) }
    /// The size that fits the stage. A small picture is not blown up.
    static func fit(_ i: CGSize, in s: CGSize) -> CGSize { guard i.width > 0, i.height > 0 else { return .zero }; let k = min(s.width / i.width, s.height / i.height, 1); return CGSize(width: i.width * k, height: i.height * k) }
}
extension AppModel {
    func showPictures(_ f: [Attachment], at i: Int) { guard f.indices.contains(i) else { return }; NSApp?.keyWindow?.makeFirstResponder(nil); lightbox = Lightbox(files: f, at: i) }
}
struct LightboxView: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let box: Lightbox
    @State private var picture: Picture?   // full size, let go when the viewer closes or moves on
    @State private var failed: String?
    @State private var zoom: CGFloat = 1
    @State private var from: CGFloat?
    @FocusState private var keys: Bool
    @State private var needsLoad = false
    @State private var hubURL: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let f = box.file, ink = CodeInk(p)
        ZStack {
            Color.black.opacity(0.62).contentShape(Rectangle()).onTapGesture { close() }.accessibilityHidden(true)
            VStack(spacing: 0) {
                HStack(spacing: 9) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(f.name).font(.ui(14, .semibold)).foregroundStyle(p.tx).lineLimit(1).truncationMode(.middle)
                        Note([box.files.count > 1 ? "\(box.at + 1) of \(box.files.count)" : nil, When.size(f.size), picture.map { "\($0.image.width) × \($0.image.height)" }].compactMap(\.self).joined(separator: " · "), .muted, size: 11)
                    }
                    Spacer(minLength: 12)
                    Btn("−") { zoom = Zoom.clamp(zoom / Zoom.step) }.keyboardShortcut("-").disabled(zoom <= Zoom.least).accessibilityLabel("Zoom out")
                    Text("\(Int((zoom * 100).rounded()))%").font(p.label(12)).foregroundStyle(p.t2).frame(width: 46)
                    Btn("+") { zoom = Zoom.clamp(zoom * Zoom.step) }.keyboardShortcut("+").disabled(zoom >= Zoom.most).accessibilityLabel("Zoom in")
                        .background { Button("") { zoom = Zoom.clamp(zoom * Zoom.step) }.keyboardShortcut("=").opacity(0).accessibilityHidden(true) } // without Shift
                    Btn("Reset") { zoom = 1 }.keyboardShortcut("0").disabled(zoom == 1)
                    Btn(m.fetching.contains(f.id) ? "Saving…" : "Save", .primary) { if box.hubFiles != nil { Task { await m.save(f.id) } } else { m.download(f) } }.disabled(m.fetching.contains(f.id))
                    Btn("Close") { close() }.keyboardShortcut(.cancelAction)
                }.padding(.horizontal, 14).frame(height: 50)
                p.bd.frame(height: p.hair)
                HStack(spacing: 0) {
                    if box.files.count > 1 { arrow("chevron.left", "Previous picture", -1, box.at > 0) }
                    stage
                    if box.files.count > 1 { arrow("chevron.right", "Next picture", 1, box.at < box.files.count - 1) }
                }.background(ink.back)
                if let t = m.problem ?? m.said { p.bd.frame(height: p.hair); Text(t).font(.ui(12.5)).foregroundStyle(m.problem == nil ? p.gn : p.rd).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 8) }
            }
            .background(p.win).clipShape(RoundedRectangle(cornerRadius: p.corner)).overlay(RoundedRectangle(cornerRadius: p.corner).strokeBorder(p.bs, lineWidth: p.hair)).overlay { if !p.native { Corners().fill(p.ac).allowsHitTesting(false) } }
            .padding(36)
        }
        .focusable().focusEffectDisabled().focused($keys).onAppear { keys = true }
        .onKeyPress(.leftArrow) { move(-1) }.onKeyPress(.rightArrow) { move(1) }
        .task(id: "\(f.id)|\(box.approved.contains(f.id))") {
            picture = nil; hubURL = nil; failed = nil; zoom = 1; needsLoad = false
            do {
                let x: Picture
                if let list = box.hubFiles, list.indices.contains(box.at) {
                    var h = list[box.at]
                    if f.sha256 != "" { h.sha256 = f.sha256 }
                    if h.sha256 == nil || h.sha256 == "" {
                        guard let seen = await m.lookQuiet(h.path) else { throw HubError("\(h.name) is not in the hub store any more.") }
                        h = seen.file
                    }
                    if MediaKind(name: h.name).asksFirst(h.size), !box.approved.contains(h.path), await m.previewCache.cached(h) == nil {
                        if !Task.isCancelled { needsLoad = true }
                        return
                    }
                    let cached = await m.previewCache.cached(h)
                    let u: URL
                    if let cached { u = cached } else { u = try await m.previewCache.fetch(h, over: m.hub) }
                    x = try await m.shelf.decode(u)
                    if !Task.isCancelled { hubURL = u }
                } else { x = try await m.shelf.full(f) }
                if !Task.isCancelled { picture = x }
            } catch { if !Task.isCancelled { failed = error.localizedDescription } }
        }
        .onDisappear { picture = nil }
        .accessibilityElement(children: .contain).accessibilityLabel("Picture viewer").accessibilityAddTraits(.isModal)
    }
    private var stage: some View {
        GeometryReader { g in
            if let x = picture {
                let s = Zoom.fit(x.size, in: CGSize(width: g.size.width - 24, height: g.size.height - 24))
                ScrollView(zoom > 1 ? [.horizontal, .vertical] : []) {
                    Group {
                        if let u = hubURL, (box.file.name as NSString).pathExtension.lowercased() == "gif" {
                            AnimatedPicture(url: u, still: x, animate: GIF.shouldAnimate(reduceMotion: reduceMotion), name: box.file.name)
                        } else {
                            Image(decorative: x.image, scale: 1).resizable().interpolation(.high)
                        }
                    }.frame(width: s.width * zoom, height: s.height * zoom).accessibilityHidden(false).accessibilityLabel(box.file.name)
                        .frame(minWidth: g.size.width, minHeight: g.size.height)
                }.defaultScrollAnchor(.center)
            } else if needsLoad {
                VStack(spacing: 8) {
                    Text("This picture is \(When.size(box.file.size)).").foregroundStyle(p.t2)
                    Btn("Load preview", .primary) { m.lightbox?.approved.insert(box.file.id) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let failed { Vacant("This picture can't be shown", failed) }
            else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .contentShape(Rectangle())
        .gesture(MagnifyGesture().onChanged { v in let b = from ?? zoom; from = b; zoom = Zoom.clamp(b * v.magnification) }.onEnded { _ in from = nil })
        .clipped()
    }
    private func arrow(_ icon: String, _ label: String, _ n: Int, _ on: Bool) -> some View {
        Button { _ = move(n) } label: { Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(CodeInk(p).text.opacity(on ? 1 : 0.25)).frame(width: 46).frame(maxHeight: .infinity).contentShape(Rectangle()) }.buttonStyle(.plain).disabled(!on).accessibilityLabel(label)
    }
    private func move(_ n: Int) -> KeyPress.Result { guard m.dialog == nil else { return .ignored }; Task { m.lightbox?.move(n) }; return .handled }
    private func close() { m.lightbox = nil }
}
