// The pictures in a message, three across, below its text.
import SwiftUI
import HubvessaCore

/// How many pictures are drawn, how large, and what the last one says about the rest.
struct GalleryPlan: Equatable {
    static let most = 3, gap: CGFloat = 6, full = CGSize(width: 196, height: 122)
    let shown: Int, more: Int, size: CGSize
    init(count: Int, width: CGFloat) {
        shown = min(count, Self.most); more = max(0, count - Self.most)
        // One picture is a little larger. All of them shrink together when the bubble is narrow.
        let want: CGFloat = count == 1 ? 240 : Self.full.width, n = CGFloat(max(1, shown)), w = max(60, min(want, ((width - Self.gap * (n - 1)) / n).rounded(.down)))
        size = CGSize(width: w, height: (w * Self.full.height / Self.full.width).rounded())
    }
    /// The number on the last picture, or nothing when every picture is shown.
    func badge(_ i: Int) -> String? { more > 0 && i == shown - 1 ? "+\(more)" : nil }
}
struct GalleryStrip: View {
    let m: AppModel
    let files: [Attachment], width: CGFloat
    var body: some View {
        let g = GalleryPlan(count: files.count, width: width)
        HStack(spacing: GalleryPlan.gap) { ForEach(0..<g.shown, id: \.self) { i in Thumbnail(m: m, file: files[i], size: g.size, badge: g.badge(i)) { m.showPictures(files, at: i) } } }.padding(.vertical, 1)
    }
}
struct Thumbnail: View {
    @Environment(\.pal) private var p
    let m: AppModel
    let file: Attachment, size: CGSize, badge: String?, open: () -> Void
    @State private var picture: Picture?
    @State private var failed = false
    var body: some View {
        let r: CGFloat = p.native ? 9 : 4
        Button(action: open) {
            ZStack {
                Rectangle().fill(CodeInk(p).back)
                if let i = picture ?? m.shelf.held(file) { Image(decorative: i.image, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fill).frame(width: size.width, height: size.height).clipped() }
                else if failed { VStack(spacing: 4) { Image(systemName: "photo").font(.system(size: 18)); Text("Not shown").font(.ui(11)) }.foregroundStyle(CodeInk(p).soft) }
                else { ProgressView().controlSize(.small) }
                if let badge { Color.black.opacity(0.58); Text(badge).font(.system(size: 24, weight: .semibold)).foregroundStyle(.white) }
            }.frame(width: size.width, height: size.height).clipShape(RoundedRectangle(cornerRadius: r)).overlay(RoundedRectangle(cornerRadius: r).strokeBorder(CodeInk(p).line, lineWidth: p.native ? 0.75 : 1)).contentShape(RoundedRectangle(cornerRadius: r))
        }
        .buttonStyle(.plain).help(file.name).accessibilityLabel(badge.map { "Open \(file.name), \($0.dropFirst()) more" } ?? "Open \(file.name)")
        .contextMenu { Button("Open") { open() }; Button("Save…") { m.download(file) } }
        .task(id: "\(file.id)|\(m.online)") { // tried again when HubMachine comes back
            guard picture == nil else { return }
            do { picture = try await m.shelf.small(file); failed = false } catch { if !Task.isCancelled { failed = true } }
        }
        .onDisappear { picture = nil } // out of sight, only the bounded cache keeps it
    }
}
