// Video, audio and PDF in the PREVIEW pane, and the thumbnail grid.
// AVFoundation's player layer is used here: AVKit loads WebKit, which Hubvessa never does.
import SwiftUI
import AppKit
import AVFoundation
import PDFKit
import HubvessaCore

struct VideoSurface: NSViewRepresentable {
    let player: AVPlayer?, poster: CGImage?, name: String
    final class Surface: NSView {
        let video = AVPlayerLayer()
        let still = CALayer()
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.addSublayer(video); layer?.addSublayer(still)
            video.videoGravity = .resizeAspect
            still.contentsGravity = .resizeAspect
            setAccessibilityElement(true); setAccessibilityRole(.group)
        }
        required init?(coder: NSCoder) { nil }
        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            video.frame = bounds; still.frame = bounds
            CATransaction.commit()
        }
        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            let s = window?.backingScaleFactor ?? 2
            video.contentsScale = s; still.contentsScale = s
        }
    }
    func makeNSView(context: Context) -> Surface { Surface(frame: .zero) }
    func updateNSView(_ v: Surface, context: Context) {
        if v.video.player !== player { v.video.player = player }
        v.still.contents = poster
        v.still.isHidden = player == nil || v.video.isReadyForDisplay
        v.setAccessibilityLabel(name)
    }
    static func dismantleNSView(_ v: Surface, coordinator: ()) { v.video.player = nil }
}

struct FilePlayer: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    @ObservedObject var media: MediaPlayback
    let f: HubFile
    @State private var poster: Picture?
    @FocusState private var keys: Bool
    private var video: Bool { MediaKind(name: f.name) == .video }
    private var own: Bool { media.owns(f) }

    var body: some View {
        VStack(spacing: 10) {
            if video {
                VideoSurface(player: own ? media.player : nil, poster: poster?.image, name: "\(f.name), video")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay {
                        if let poster, own, !media.playing, media.time == 0 {
                            Image(decorative: poster.image, scale: 1).resizable().aspectRatio(contentMode: .fit).allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .clipped()
                    .onTapGesture { keys = true; media.toggle(f) }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "waveform").font(.system(size: 54, weight: .light)).foregroundStyle(p.ac).accessibilityHidden(true)
                    Text(f.name).font(.ui(15, .semibold)).foregroundStyle(p.tx).lineLimit(2).truncationMode(.middle)
                    Note("Audio · \((f.name as NSString).pathExtension.uppercased()) · \(MediaPlayback.clock(own ? media.duration : 0))", .muted, size: 11)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack(spacing: 8) {
                Btn(own && media.playing ? "Pause" : "Play", .primary) { media.toggle(f) }.disabled(!own)
                Slider(value: Binding(get: { own ? min(media.time, max(media.duration, 0.01)) : 0 }, set: { media.seek($0) }), in: 0...max(own ? media.duration : 0, 0.01))
                    .disabled(!own).accessibilityLabel("Playback position")
            }
            HStack(spacing: 8) {
                Note("\(MediaPlayback.clock(own ? media.time : 0)) / \(MediaPlayback.clock(own ? media.duration : 0))", .muted, size: 11).fixedSize()
                Spacer(minLength: 4)
                Image(systemName: "speaker.wave.2").foregroundStyle(p.t2).accessibilityHidden(true)
                Slider(value: Binding(get: { media.volume }, set: { media.setVolume($0) }), in: 0...1).frame(width: 90).accessibilityLabel("Volume")
            }
        }
        .focusable().focusEffectDisabled().focused($keys)
        .onKeyPress(.space) { guard m.dialog == nil, m.lightbox == nil else { return .ignored }; media.toggle(f); return .handled }
        .task {
            guard video, own, let item = media.player?.currentItem else { return }
            let g = AVAssetImageGenerator(asset: item.asset)
            g.appliesPreferredTrackTransform = true
            g.maximumSize = CGSize(width: 1600, height: 1600)
            if let x = try? await g.image(at: .zero), !Task.isCancelled { poster = Picture(x.image) }
        }
        .onDisappear { poster = nil }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(f.name), \(video ? "video" : "audio")")
    }
}

struct FilePDF: View {
    let document: PDFDocument, name: String
    @State private var page = 0
    @State private var scale: CGFloat = 0

    var body: some View {
        VStack(spacing: 6) {
            ViewThatFits(in: .horizontal) {
                controls
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) { pages }
                    HStack(spacing: 6) { zooms }
                }
            }
            PDFPages(document: document, page: $page, scale: scale, name: name)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    private var controls: some View {
        HStack(spacing: 6) { pages; Spacer(minLength: 2); zooms }
    }
    @ViewBuilder private var pages: some View {
        Btn("Previous") { page = max(0, page - 1) }.disabled(page <= 0)
        Note("Page \(page + 1) of \(document.pageCount)", .muted, size: 11).fixedSize()
        Btn("Next") { page = min(document.pageCount - 1, page + 1) }.disabled(page >= document.pageCount - 1)
    }
    @ViewBuilder private var zooms: some View {
        Btn("−") { scale = max(0.25, (scale == 0 ? 1 : scale) / 1.25) }.accessibilityLabel("Zoom out")
        Btn("+") { scale = min(8, (scale == 0 ? 1 : scale) * 1.25) }.accessibilityLabel("Zoom in")
        Btn("Fit") { scale = 0 }
    }
}

struct PDFPages: NSViewRepresentable {
    @Environment(\.pal) private var p
    let document: PDFDocument
    @Binding var page: Int
    let scale: CGFloat
    let name: String
    @MainActor final class Coordinator: NSObject, PDFViewDelegate {
        var parent: PDFPages
        nonisolated(unsafe) var observer: NSObjectProtocol?
        init(_ p: PDFPages) { parent = p }
        nonisolated func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
            // A PDF preview only shows its pages.
        }
        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> PDFView {
        let v = PDFView()
        v.displayMode = .singlePageContinuous
        v.displaysPageBreaks = true
        v.autoScales = true
        v.document = document
        v.delegate = context.coordinator
        v.setAccessibilityLabel("\(name), PDF, \(document.pageCount) pages")
        let c = context.coordinator
        c.observer = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: v, queue: .main) { [weak v, weak c] _ in
            MainActor.assumeIsolated {
                guard let v, let c, let page = v.currentPage, let d = v.document else { return }
                let i = d.index(for: page)
                if i != NSNotFound, c.parent.page != i { c.parent.page = i }
            }
        }
        return v
    }
    func updateNSView(_ v: PDFView, context: Context) {
        context.coordinator.parent = self
        if v.document !== document { v.document = document }
        v.backgroundColor = NSColor(CodeInk(p).back)
        if scale == 0 { if !v.autoScales { v.autoScales = true } }
        else { v.autoScales = false; if abs(v.scaleFactor - scale) > 0.001 { v.scaleFactor = scale } }
        if let target = document.page(at: page), v.currentPage !== target { v.go(to: target) }
    }
}

struct FileThumbnails: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 200), spacing: 10)], alignment: .leading, spacing: 10) {
                ForEach(m.shownFiles) { f in FileThumbnail(m: m, f: f) }
            }.padding(2)
        }
    }
}

struct FileThumbnail: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let f: HubFile
    @State private var picture: Picture?
    @State private var failed = false
    private var kind: MediaKind { MediaKind(name: f.name) }

    var body: some View {
        let on = m.file == f.path, r: CGFloat = p.native ? 9 : 4
        Button { Task { await m.pickFile(f.path) } } label: {
            VStack(alignment: .leading, spacing: 5) {
                ZStack {
                    Rectangle().fill(CodeInk(p).back)
                    if let picture {
                        Image(decorative: picture.image, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if kind != .image || kind.asksFirst(f.size) || failed {
                        VStack(spacing: 4) {
                            Image(systemName: kind == .image ? "photo" : kind == .video ? "film" : kind == .audio ? "waveform" : "doc").font(.system(size: 20))
                            if kind.asksFirst(f.size) { Text("Load to preview").font(.ui(11)) }
                        }.foregroundStyle(CodeInk(p).soft)
                    } else { ProgressView().controlSize(.small) }
                }
                .frame(height: 108).frame(maxWidth: .infinity).clipped()
                Text(f.name).font(.ui(12)).foregroundStyle((on ? p.selected : p).tone(.text)).lineLimit(1).truncationMode(.middle).padding(.horizontal, 6)
                Text("\(f.kind) · \(When.size(f.size))").font(p.label(10.5)).foregroundStyle((on ? p.selected : p).tone(.muted)).lineLimit(1).padding(.horizontal, 6).padding(.bottom, 6)
            }
            .background(RoundedRectangle(cornerRadius: r).fill(on ? p.sel : .clear))
            .clipShape(RoundedRectangle(cornerRadius: r))
            .overlay(RoundedRectangle(cornerRadius: r).strokeBorder(on ? p.ac : p.bs, lineWidth: on ? 2 : p.hair))
            .contentShape(RoundedRectangle(cornerRadius: r))
        }
        .buttonStyle(.plain)
        .help(f.name)
        .accessibilityLabel("\(f.name), \(kind.title)").accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .copyLink(m, DeepLink.files(f.path))
        .task(id: "\(f.path)|\(f.sha256 ?? "")|\(m.online)") {
            guard kind == .image else { return }
            do {
                let cache = m.previewCache
                var f = self.f
                if !m.online && f.sha256 == nil { failed = true; return }
                if f.sha256 == nil {
                    guard let seen = await m.lookQuiet(f.path), !Task.isCancelled else { failed = true; return }
                    f = seen.file
                }
                var u = await cache.cached(f)
                if u == nil, !kind.asksFirst(f.size), m.online {
                    u = try await cache.fetch(f, over: m.hub)
                }
                guard let u, !Task.isCancelled else { return }
                let key = PreviewCache.key(f) as NSString
                if let held = m.thumbnails.object(forKey: key) { picture = held; return }
                let x = try await m.shelf.decode(u, thumbnail: true)
                m.thumbnails.setObject(x, forKey: key, cost: x.cost)
                if !Task.isCancelled { picture = x }
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}

extension AppModel {
    var hasImageFolder: Bool { shownFiles.contains { MediaKind(name: $0.name) == .image } }
    var hubImages: [HubFile] {
        var list = shownFiles.filter { MediaKind(name: $0.name) == .image }
        if let f = looked?.file, MediaKind(name: f.name) == .image, !list.contains(where: { $0.path == f.path }) { list.append(f) }
        return list
    }
    func showHubPictures(_ f: HubFile) {
        let list = hubImages
        guard let i = list.firstIndex(where: { $0.path == f.path }) else { return }
        let attachments = list.map { x in
            let y = looked?.file.path == x.path ? (looked?.file ?? x) : x
            return Attachment(id: y.path, name: y.name, size: y.size, sha256: y.sha256 ?? "")
        }
        NSApp?.keyWindow?.makeFirstResponder(nil)
        var b = Lightbox(files: attachments, at: i)
        b.hubFiles = list
        b.approved = [f.path]
        lightbox = b
    }
}
