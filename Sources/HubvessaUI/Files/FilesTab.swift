// The Files tab: HubMachine's hub folders, plain full-text search, a preview, and downloads checked by SHA-256.
import SwiftUI
import AppKit
import HubvessaCore

extension AppModel {
    func openFolder(_ path: String) async {
        for p in [""] + (path.isEmpty ? [] : [path]) { if let l = await listing(p) { listings[p] = l } }
    }
    func pickFolder(_ path: String) {
        // Choosing the open folder again closes it and shows the one above.
        let up = (path as NSString).deletingLastPathComponent; hits = nil; fileQuery = ""; file = nil; looked = nil; linkNotice = nil; media.stop()
        folder = folder == path && !path.isEmpty ? up : path; Task { await openFolder(folder); if let f = listings[folder]?.files.first { await pickFile(f.path) } }
    }
    func pickFile(_ path: String) async { if file != path { media.stop(); linkNotice = nil }; file = path; var q = Request(.look); q.path = path; let a = await ask(q)?.look; if file == path { looked = a } }
    var shownFiles: [HubFile] { hits?.hits.map(\.file) ?? listings[folder]?.files ?? [] }
    func searchFiles() {
        fileTask?.cancel()
        let t = fileQuery.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { hits = nil; return }
        fileTask = Task { try? await Task.sleep(for: .milliseconds(400)); guard !Task.isCancelled else { return }; var q = Request(.find); q.text = t; q.path = folder; let a = await ask(q); if !Task.isCancelled, let h = a?.hits { hits = h; if let f = h.hits.first { await pickFile(f.id) } } }
    }
    /// The folders down to the open one, with what is inside each open folder.
    var tree: [(HubPlace, Int)] {
        func under(_ p: String, _ deep: Int) -> [(HubPlace, Int)] { (listings[p]?.folders ?? []).flatMap { f in [(f, deep)] + (folder == f.path || folder.hasPrefix(f.path + "/") ? under(f.path, deep + 1) : []) } }
        return under("", 0)
    }
}
struct FilesSide: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        SideList() {
            Head("\(HubNames.machine.uppercased()) · HUB STORE")
            SideRow(lit: m.folder.isEmpty) { m.pickFolder("") } _: { Name("Hub store"); Spacer(minLength: 4) }.copyLink(m, DeepLink.files("", folder: true))
            ForEach(m.tree, id: \.0.id) { f, deep in
                SideRow(lit: m.folder == f.path) { m.pickFolder(f.path) } _: { Image(systemName: m.folder == f.path || m.folder.hasPrefix(f.path + "/") ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(p.native && m.folder == f.path ? .white : p.cy).frame(width: 9).padding(.leading, CGFloat(min(deep, 6)) * 11); Name(f.name); Spacer(minLength: 4); Note("\(f.count)") }.copyLink(m, DeepLink.files(f.path, folder: true))
            }
            Btn("Refresh") { Task { await m.syncFiles() } }.padding(.top, 4)
        }
    }
}
struct FilesStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Field("Search files · full-text, no model", Binding(get: { m.fileQuery }, set: { m.fileQuery = $0; m.searchFiles() }), mono: false).frame(width: 215)
        Pill(.cyan, "\(m.shownFiles.count) \(m.hits == nil ? "FILES" : "FOUND")"); Pill(.plain, "READ-ONLY")
        Spacer()
        Segments(["List", "Preview"], m.previewing ? 1 : 0) { m.previewing = $0 == 1 }
        Btn("Copy Link") { m.copyLink(m.selectedLink) }.help("Copy a Hubvessa link to the chosen file or folder")
        Btn(m.file.map(m.fetching.contains) == true ? "Copying…" : "Download", .primary) { if let f = m.file { Task { await m.save(f) } } }.disabled(m.file == nil || !m.online || m.file.map(m.fetching.contains) == true)
        Btn("Download folder…") { m.chooseFolder() }.help("Choose where downloads go on this Mac")
        Btn("Ask about this") { if let f = m.looked?.file { m.askAbout("the file \(f.path)") } }.disabled(m.looked == nil)
    }
}
struct FilesTab: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        if m.listings[""] == nil { Panel("FILES", "read-only", fill: true) { Waiting(m: m, title: "Reading the folders", text: "This appears in a moment.") } }
        else {
            Halves("files") {
                if m.previewing { Panel("PREVIEW", m.looked?.file.name ?? "", fill: true) { preview }.copyLink(m, m.selectedLink) }
                else {
                    Panel(m.hits == nil ? (m.folder.isEmpty ? "HUB STORE" : (m.folder as NSString).lastPathComponent.uppercased()) : "SEARCH", note, fill: true) {
                        if !m.shownFiles.isEmpty && m.hasImageFolder {
                            HStack(spacing: 8) {
                                Segments(["Rows", "Thumbnails"], m.thumbnailGrid ? 1 : 0) { m.thumbnailGrid = $0 == 1 }
                                Spacer(minLength: 0)
                            }.padding(.bottom, 4)
                        }
                        if m.shownFiles.isEmpty { Vacant(m.hits != nil ? "No matches" : "No files directly in this folder", m.hits != nil ? m.hits?.complete == false ? "Not every file could be looked at in time. Open a folder to search only there." : "Every word has to be in the file's name or its text." : m.tree.isEmpty ? "The hub store on \(HubNames.machine) is empty." : "Choose a folder on the left.") }
                        else if m.thumbnailGrid && m.hasImageFolder { FileThumbnails(m: m) }
                        else if let h = m.hits { Rows([Col("Name", 2), Col("Folder", 1.4), Col("Match", 2.6)], h.hits, chosen: m.file) { x in Task { await m.pickFile(x.id) } } cells: { [.name($0.file.name), .text(($0.file.path as NSString).deletingLastPathComponent), .text($0.line)]}.links(m) { DeepLink.files($0.file.path) } }
                        else { Rows([Col("Name", 2.6), Col("Kind", 0.9), Col("Size", 0.7), Col("Changed · \(When.zone)", 1.3), Col("SHA-256", 0.9)], m.shownFiles, chosen: m.file) { x in Task { await m.pickFile(x.path) } } cells: { f in [.name(f.name), .text(f.kind), .text(When.size(f.size)), .text(When.short(f.changed)), .text((f.sha256 ?? (m.looked?.file.path == f.path ? m.looked?.file.sha256 : nil)).map { $0.prefix(8) + "…" } ?? "on choosing")] }.links(m) { DeepLink.files($0.path) } }
                    }
                }
            } right: {
                if !m.previewing { Panel("PREVIEW", m.looked?.file.name ?? "", fill: true) { preview }.copyLink(m, m.selectedLink) }
                Panel("SELECTED FILE") {
                    let f = m.looked?.file
                    Pair("Size", f.map { When.size($0.size) } ?? "—"); Pair("Changed", f.map { "\(When.short($0.changed)) \(When.zone)" } ?? "—"); Pair("SHA-256", f?.sha256.map { "\($0.prefix(8))…\($0.suffix(4))" } ?? "—"); Pair("Downloads", "checked by SHA-256")
                }
                Panel("RECENT DOWNLOADS", "to this Mac", fill: m.previewing) {
                    if m.saved.isEmpty { Para("Files you download are listed here.") }
                    ForEach(m.saved.prefix(m.previewing ? 10 : 3)) { s in HStack(spacing: 6) { Note(When.time(s.at), size: 11).fixedSize(); Text(s.name).font(.ui(12)).foregroundStyle(p.t2).lineLimit(1).truncationMode(.middle); Spacer(minLength: 2); Note("hash ok", .good, size: 11).fixedSize() }.frame(height: 18) }
                }
            }
        }
    }
    var note: String { if let h = m.hits { return h.complete ? "\(h.hits.count) found" : "\(h.hits.count) found so far; open a folder to search only there" }; let l = m.listings[m.folder]; return "\(l?.files.count ?? 0) files" + (l?.cut == true ? ", first 2000 items shown" : "") }
    @ViewBuilder var preview: some View {
        if let k = m.looked {
            let kind = MediaKind(name: k.file.name)
            if kind.loads {
                FilePreview(m: m, f: k.file).id(PreviewCache.key(k.file))
            } else if kind == .svg {
                Note("SVG source", .muted, size: 11)
                if let t = k.text { source(t, k.cut) }
                else { Vacant("SVG source", "This SVG can't be read as text. Download it to open it.") }
            } else if kind == .unsupportedMedia {
                Vacant(k.file.kind, "macOS can't play this format here. Download it to open it in another app.")
            } else if let t = k.text { source(t, k.cut) }
            else { Vacant(k.file.kind, "There is no preview for this kind of file. Download it to open it.") }
        } else { Vacant("Nothing chosen", "Choose a file to see it here.") }
    }
    func source(_ t: String, _ cut: Bool) -> some View {
        ScrollView { Text(t + (cut ? "\n\n… The rest is in the download." : "")).font(.system(size: 11, design: .monospaced)).lineSpacing(2).foregroundStyle(p.t2).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .topLeading) }
    }
}
