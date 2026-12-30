// Media in Records → Files. Every copy is checked by SHA-256 before it is shown.
import SwiftUI
import AppKit
import AVFoundation
import PDFKit
import ImageIO
import HubvessaCore

@MainActor final class MediaPlayback: ObservableObject {
    @Published private(set) var player: AVPlayer?
    @Published private(set) var owner: String?
    @Published var time: Double = 0
    @Published var duration: Double = 0
    @Published var playing = false
    @Published var volume: Double = 1
    private var observer: Any?
    private var ended: NSObjectProtocol?

    func prepare(_ f: HubFile, _ u: URL, seconds: Double) {
        stop()
        let p = AVPlayer(url: u)
        p.volume = Float(volume)
        p.actionAtItemEnd = .pause
        player = p; owner = PreviewCache.key(f)
        duration = seconds.isFinite ? max(0, seconds) : 0
        observer = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self, weak p] t in
            MainActor.assumeIsolated {
                guard let self, let p, self.player === p else { return }
                let v = t.seconds
                if v.isFinite { self.time = max(0, v) }
                self.playing = p.rate != 0
            }
        }
        ended = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: p.currentItem, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.playing = false }
        }
    }
    func owns(_ f: HubFile) -> Bool { player != nil && owner == PreviewCache.key(f) }
    func toggle(_ f: HubFile) {
        guard owns(f), let p = player else { return }
        if p.rate != 0 { p.pause(); playing = false }
        else {
            if duration > 0, time >= duration - 0.1 { seek(0) }
            p.play(); playing = true
        }
    }
    func seek(_ t: Double) {
        let v = min(max(0, t), max(0, duration))
        time = v
        player?.seek(to: CMTime(seconds: v, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func setVolume(_ v: Double) { volume = v; player?.volume = Float(v) }
    func stop(_ f: HubFile? = nil) {
        if let f, !owns(f) { return }
        if let p = player {
            p.pause()
            if let observer { p.removeTimeObserver(observer) }
            p.replaceCurrentItem(with: nil)
        }
        if let ended { NotificationCenter.default.removeObserver(ended) }
        observer = nil; ended = nil; player = nil; owner = nil
        time = 0; duration = 0; playing = false
    }
    static func clock(_ t: Double) -> String {
        let n = t.isFinite ? Int(max(0, t)) : 0
        return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%d:%02d", n / 60, n % 60)
    }
}

extension ImageShelf {
    func decode(_ u: URL, thumbnail: Bool = false) async throws -> Picture {
        try await Task.detached(priority: .userInitiated) { try PictureReader.read(u, longest: thumbnail ? ImageShelf.pixels : 3200) }.value
    }
}

enum GIF {
    static func animated(_ f: HubFile) -> Bool { (f.name as NSString).pathExtension.lowercased() == "gif" }
    static func shouldAnimate(reduceMotion: Bool) -> Bool { !reduceMotion }
    static func first(_ u: URL) -> NSImage? {
        guard let x = try? PictureReader.read(u, longest: 3200) else { return nil }
        return NSImage(cgImage: x.image, size: NSSize(width: x.image.width, height: x.image.height))
    }
}

struct AnimatedPicture: NSViewRepresentable {
    let url: URL, still: Picture, animate: Bool, name: String
    final class Coordinator { var url: URL?, animate: Bool? }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSImageView {
        let v = NSImageView()
        v.imageScaling = .scaleProportionallyUpOrDown
        v.imageAlignment = .alignCenter
        v.setAccessibilityElement(true)
        v.setAccessibilityRole(.image)
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        v.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return v
    }
    func updateNSView(_ v: NSImageView, context: Context) {
        v.setAccessibilityLabel(name)
        if context.coordinator.url != url || context.coordinator.animate != animate {
            context.coordinator.url = url; context.coordinator.animate = animate
            let first = NSImage(cgImage: still.image, size: NSSize(width: still.image.width, height: still.image.height))
            v.image = animate ? (NSImage(contentsOf: url) ?? first) : first
        }
        v.animates = animate
    }
    static func dismantleNSView(_ v: NSImageView, coordinator: Coordinator) { v.animates = false; v.image = nil }
}

struct FilePreview: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let f: HubFile
    private var kind: MediaKind { MediaKind(name: f.name) }
    @State private var url: URL?
    @State private var picture: Picture?
    @State private var pdf: PDFDocument?
    @State private var error: String?
    @State private var manual = false
    @State private var copied = 0
    @State private var attempt = 0
    @FocusState private var keys: Bool

    var body: some View {
        VStack(spacing: 8) {
            if let url {
                switch kind {
                case .image:
                    if let picture { FileImage(m: m, f: f, url: url, picture: picture) }
                case .video, .audio:
                    FilePlayer(m: m, media: m.media, f: f)
                case .pdf:
                    if let pdf { FilePDF(document: pdf, name: f.name) }
                default: EmptyView()
                }
            } else if let error {
                VStack(spacing: 8) {
                    Vacant("This \(kind.title.lowercased()) can't be shown", error)
                    HStack {
                        Btn("Try again") { attempt += 1 }
                        Btn("Download") { Task { await m.save(f.path) } }.disabled(!m.online)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if kind.asksFirst(f.size) && !manual {
                VStack(spacing: 0) {
                    Vacant("\(kind.title) · \(When.size(f.size))", "This file is larger than \(When.size(kind.limit)), so it is not loaded automatically.")
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Btn("Load preview", .primary) { manual = true }
                        Btn("Download") { Task { await m.save(f.path) } }.disabled(!m.online)
                    }.padding(.top, 6)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Note("Loading \(f.name)", size: 12)
                    Note("\(When.size(copied)) of \(When.size(f.size))", .muted, size: 11)
                    ProgressView(value: Double(min(copied, f.size)), total: Double(max(1, f.size))).frame(maxWidth: 260)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: "\(manual)|\(attempt)") { await load() }
        .onChange(of: m.online) { _, on in if on, error != nil { attempt += 1 } }
        .onDisappear { m.media.stop(f); url = nil; picture = nil; pdf = nil }
    }

    private func load() async {
        error = nil
        do {
            let cache = m.previewCache
            var got: URL?
            if kind.asksFirst(f.size) && !manual {
                got = await cache.cached(f)
                if got == nil { return }
            } else if !m.online {
                got = await cache.cached(f)
                if got == nil { throw HubError("\(HubNames.machine) is not connected, and this file is not saved on this Mac.") }
            } else {
                let m = self.m, f = self.f
                got = try await cache.fetch(f, over: m.hub) { n in
                    Task { @MainActor in copied = n }
                }
            }
            guard let u = got, !Task.isCancelled else { return }
            switch kind {
            case .image:
                let x = try await m.shelf.decode(u)
                guard !Task.isCancelled else { return }
                picture = x
            case .video, .audio:
                let asset = AVURLAsset(url: u)
                let playable = try await asset.load(.isPlayable)
                guard playable else { throw HubError("macOS can't play this file here. Download it to open it in another app.") }
                let d = try await asset.load(.duration)
                guard !Task.isCancelled else { return }
                m.media.prepare(f, u, seconds: d.seconds)
            case .pdf:
                guard let d = PDFDocument(url: u), d.pageCount > 0 else { throw HubError("This PDF can't be read. Download it to open it.") }
                if d.isLocked { throw HubError("This PDF is locked with a password. Download it to open it.") }
                pdf = d
            default: return
            }
            guard !Task.isCancelled else { return }
            url = u
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}

struct FileImage: View {
    @Environment(\.pal) private var p
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var m: AppModel
    let f: HubFile, url: URL, picture: Picture
    @State private var zoom: CGFloat = 1
    @State private var from: CGFloat?
    @State private var actual = false
    @State private var stageSize: CGSize = .zero
    @FocusState private var keys: Bool

    var body: some View {
        VStack(spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { zoomButtons; Spacer(minLength: 2); Btn("Open viewer") { m.showHubPictures(f) } }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Btn("−") { change(-1) }.disabled(!actual && zoom <= Zoom.least).accessibilityLabel("Zoom out")
                        Btn("+") { change(1) }.disabled(!actual && zoom >= Zoom.most).accessibilityLabel("Zoom in")
                        Btn("Actual size") { actual = true }
                    }
                    HStack(spacing: 6) { Btn("Fit") { actual = false; zoom = 1 }; Btn("Open viewer") { m.showHubPictures(f) } }
                }
            }
            GeometryReader { g in
                let space = CGSize(width: max(1, g.size.width - 12), height: max(1, g.size.height - 12))
                let s = Zoom.fit(picture.size, in: space)
                let k = actual ? 1 : zoom
                let size = actual ? picture.size : CGSize(width: s.width * k, height: s.height * k)
                ScrollView([.horizontal, .vertical]) {
                    Group {
                        if GIF.animated(f) {
                            AnimatedPicture(url: url, still: picture, animate: GIF.shouldAnimate(reduceMotion: reduceMotion), name: f.name)
                        } else {
                            Image(decorative: picture.image, scale: 1).resizable().interpolation(.high)
                        }
                    }
                    .frame(width: max(1, size.width), height: max(1, size.height))
                    .onTapGesture(count: 2) { m.showHubPictures(f) }
                    .accessibilityLabel("\(f.name), image, \(picture.image.width) by \(picture.image.height)")
                    .frame(minWidth: g.size.width, minHeight: g.size.height)
                }
                .defaultScrollAnchor(.center)
                .background(ImageDragPan(enabled: actual || zoom > 1))
                .contentShape(Rectangle())
                .simultaneousGesture(MagnifyGesture().onChanged { v in
                    let b = from ?? currentZoom(g.size); from = b
                    actual = false; zoom = Zoom.clamp(b * v.magnification)
                }.onEnded { _ in from = nil })
                .onAppear { stageSize = g.size }
                .onChange(of: g.size) { _, n in stageSize = n }
            }.clipped()
            ViewThatFits(in: .horizontal) {
                HStack { dimensions; Spacer(); panButtons }
                VStack(alignment: .leading, spacing: 4) { dimensions; panButtons }
            }
        }
        .focusable().focusEffectDisabled().focused($keys)
        .simultaneousGesture(TapGesture().onEnded { keys = true })
        .onKeyPress(.space) { guard m.lightbox == nil else { return .ignored }; m.showHubPictures(f); return .handled }
        .onKeyPress(.leftArrow) { move(-1) }
        .onKeyPress(.rightArrow) { move(1) }
    }

    @ViewBuilder private var zoomButtons: some View {
        Btn("−") { change(-1) }.disabled(!actual && zoom <= Zoom.least).accessibilityLabel("Zoom out")
        Btn("+") { change(1) }.disabled(!actual && zoom >= Zoom.most).accessibilityLabel("Zoom in")
        Btn("Actual size") { actual = true }
        Btn("Fit") { actual = false; zoom = 1 }
    }
    private var dimensions: some View {
        Note("\(picture.image.width) × \(picture.image.height)" + (GIF.animated(f) && reduceMotion ? " · animation paused" : ""), .muted, size: 11)
    }
    private var panButtons: some View {
        HStack(spacing: 6) {
            let list = m.hubImages, i = list.firstIndex { $0.path == f.path } ?? 0
            if list.count > 1 {
                Btn("Previous") { _ = move(-1) }.disabled(i <= 0)
                Btn("Next") { _ = move(1) }.disabled(i >= list.count - 1)
            }
        }
    }
    private func currentZoom(_ size: CGSize) -> CGFloat {
        guard actual else { return zoom }
        let s = Zoom.fit(picture.size, in: CGSize(width: max(1, size.width - 12), height: max(1, size.height - 12)))
        return s.width > 0 ? Zoom.clamp(picture.size.width / s.width) : 1
    }
    private func change(_ n: Int) {
        let z = currentZoom(stageSize)
        actual = false
        zoom = Zoom.clamp(n > 0 ? z * Zoom.step : z / Zoom.step)
    }
    private func move(_ n: Int) -> KeyPress.Result {
        guard m.lightbox == nil, m.dialog == nil else { return .ignored }
        let list = m.hubImages
        guard let i = list.firstIndex(where: { $0.path == f.path }), list.indices.contains(i + n) else { return .ignored }
        let next = list[i + n].path
        Task { await m.pickFile(next) }
        return .handled
    }
}


/// Lets the pointer drag a zoomed picture. Scrolling still moves it as well.
struct ImageDragPan: NSViewRepresentable {
    let enabled: Bool
    final class Probe: NSView {
        var enabled = false
        nonisolated(unsafe) var monitor: Any?
        weak var scroll: NSScrollView?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDragged) { [weak self] e in
                guard let self, self.enabled, e.window === self.window else { return e }
                let point = self.convert(e.locationInWindow, from: nil)
                guard self.bounds.contains(point), let s = self.findScroll() else { return e }
                let clip = s.contentView
                var o = clip.bounds.origin
                o.x -= e.deltaX
                o.y += (clip.documentView?.isFlipped ?? true) ? -e.deltaY : e.deltaY
                let doc = s.documentView?.frame ?? .zero
                o.x = min(max(0, o.x), max(0, doc.width - clip.bounds.width))
                o.y = min(max(0, o.y), max(0, doc.height - clip.bounds.height))
                clip.scroll(to: o); s.reflectScrolledClipView(clip)
                return e
            }
        }
        func findScroll() -> NSScrollView? {
            if let scroll, scroll.window != nil { return scroll }
            let me = convert(bounds, to: nil)
            func walk(_ v: NSView) -> NSScrollView? {
                if let s = v as? NSScrollView {
                    let f = s.convert(s.bounds, to: nil)
                    if abs(f.midX - me.midX) < 3, abs(f.midY - me.midY) < 3, abs(f.width - me.width) < 3 { return s }
                }
                for c in v.subviews { if let s = walk(c) { return s } }
                return nil
            }
            scroll = window?.contentView.flatMap(walk)
            return scroll
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ v: Probe, context: Context) { v.enabled = enabled }
    static func dismantleNSView(_ v: Probe, coordinator: ()) {
        if let m = v.monitor { NSEvent.removeMonitor(m) }
        v.monitor = nil
    }
}
