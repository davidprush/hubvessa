// Settings, Export & Library: what to export, where, and whether every file matched.
import SwiftUI
import HubvessaCore

struct LibraryStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Pill(.accent, "EXPORT & LIBRARY"); Pill(.good, "READ-ONLY ON \(HubNames.machine.uppercased())"); Pill(.plain, "SHA-256 CHECKED")
        Spacer()
        Btn("Reveal in Finder") { m.revealLibrary() }.disabled(!m.libraryIsThere)
    }
}
struct LibraryPage: View {
    @ObservedObject var m: AppModel
    var body: some View {
        GeometryReader { g in
            HStack(spacing: 12) {
                Fits("library, left") { VStack(spacing: 12) { LibraryOrderCard(m: m); LibraryChecks(m: m) } }.frame(width: (g.size.width - 12) * 0.58)
                Fits("library, right") { VStack(spacing: 12) { LibraryTree(m: m); Panel("WHAT IT DOES") { VStack(alignment: .leading, spacing: 5) { line(.good, "It only reads. Nothing on \(HubNames.machine) changes."); line(.good, "Every file is hashed again after it is written."); line(.good, "Keys, password files and hidden files are left out."); line(.good, "An earlier export you changed is put aside, not replaced.") } } } }
            }
        }
    }
    func line(_ t: Tone, _ s: String) -> some View { HStack(alignment: .firstTextBaseline, spacing: 6) { Dot(t); Para(s) } }
}
/// A box with its name, on or off.
struct TickBox: View {
    @Environment(\.pal) private var p
    let title: String, on: Bool, action: () -> Void
    init(_ t: String, on: Bool, action: @escaping () -> Void) { title = t; self.on = on; self.action = action }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: p.native ? 4 : 2).fill(on ? p.pri : p.field).frame(width: 15, height: 15).overlay(RoundedRectangle(cornerRadius: p.native ? 4 : 2).strokeBorder(on ? p.pri : p.bs, lineWidth: 1)).overlay { if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(p.pt) } }
                Text(title).font(.ui(13)).foregroundStyle(p.tx).lineLimit(1).fixedSize()
            }.frame(height: 25).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityValue(on ? "on" : "off").accessibilityAddTraits(on ? .isSelected : [])
    }
}
struct LibraryOrderCard: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        Panel("EXPORT LIBRARY", "one snapshot you can read offline", chosen: true) {
            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 2) { ForEach([0, 2, 4], id: \.self) { i in GridRow { tick(LibraryPart.allCases[i]); tick(LibraryPart.allCases[i + 1]) } } }.disabled(m.exporting)
            Head("DESTINATION ON THIS MAC")
            HStack(spacing: 8) {
                Text(m.libraryPlace).font(.ui(13)).foregroundStyle(p.tx).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).frame(height: 28).background(RoundedRectangle(cornerRadius: p.native ? 7 : 5).fill(p.field)).overlay(RoundedRectangle(cornerRadius: p.native ? 7 : 5).strokeBorder(p.native ? p.bd : p.bs, lineWidth: p.hair)).help(m.prefs.libraryFolder.path)
                Btn("Choose…") { m.chooseLibrary() }.disabled(m.exporting)
            }
            TickBox("Also make a ZIP beside it", on: m.prefs.libraryZip) { m.toggleZip() }.disabled(m.exporting)
            HStack(spacing: 8) {
                if case .running = m.libraryWork { Btn("Stop") { m.stopExport() } } else { Btn("Export Library", .primary) { m.startExport() }.disabled(m.exporting || !m.online || m.libraryParts.isEmpty) }
                Btn(m.libraryWork == .checking ? "Verifying…" : "Verify existing export") { Task { await m.verifyLibrary() } }.disabled(m.exporting || !m.libraryIsThere)
                Spacer(minLength: 4)
                Note(status, .muted, size: 11.5).truncationMode(.middle)
            }.padding(.top, 3)
            if case .running(let w) = m.libraryWork { Bar(part: w.part).padding(.top, 3) }
        }
    }
    func tick(_ x: LibraryPart) -> some View { TickBox(x.title, on: m.libraryParts.contains(x)) { m.togglePart(x) } }
    var status: String {
        if case .running(let w) = m.libraryWork { return w.total > 0 ? "\(w.done) of \(w.total) · \(w.doing)" : w.doing }
        if !m.online { return "\(HubNames.machine) is not connected" }
        return m.libraryLast.map { "Last export \((When.day($0.at).components(separatedBy: " · ").last ?? "").capitalized), \(When.time($0.at))" } ?? "No export yet"
    }
}
struct Bar: View {
    @Environment(\.pal) private var p
    let part: Double?
    var body: some View { GeometryReader { g in Capsule().fill(p.track).overlay(alignment: .leading) { Capsule().fill(p.gn).frame(width: max(4, g.size.width * (part ?? 0))) } }.frame(height: 4).accessibilityElement().accessibilityLabel("Export progress").accessibilityValue("\(Int((part ?? 0) * 100)) percent") }
}
struct LibraryChecks: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        Panel("VERIFICATION", m.libraryCheck == nil ? "" : "against \(LibrarySums.name)", fill: true) {
            if let t = m.libraryProblem { HStack(alignment: .firstTextBaseline, spacing: 7) { Dot(.bad); Text(t).font(.ui(12.5)).foregroundStyle(p.rd).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) } }
            if let c = m.libraryCheck {
                let tone = c.ok ? p.gn : p.rd
                HStack(alignment: .firstTextBaseline, spacing: 7) { Image(systemName: c.ok ? "checkmark.shield.fill" : "exclamationmark.shield.fill").font(.system(size: 13)); Text(c.line + (c.ok ? " · \(When.size(c.bytes))" : "")).font(.ui(13, .semibold)).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0) }
                    .foregroundStyle(tone).padding(.horizontal, 10).padding(.vertical, 7).background(RoundedRectangle(cornerRadius: p.native ? 7 : 4).fill(tone.opacity(0.11))).overlay(RoundedRectangle(cornerRadius: p.native ? 7 : 4).strokeBorder(tone.opacity(0.5), lineWidth: p.native ? 0.75 : 1)).padding(.bottom, 2)
                ScrollView { LazyVStack(spacing: 0) {
                    ForEach(c.details.prefix(200), id: \.self) { row($0, "", "differs", .bad) }
                    if let r = m.libraryLast, c == r.check {
                        if let z = r.zip { row((z as NSString).lastPathComponent, When.size(r.zipSize ?? 0), "match", .good).help("SHA-256 \(r.zipSHA256 ?? "")") }
                        if let k = r.kept { row((k as NSString).lastPathComponent, "", "put aside", .warn).help(k) }
                        ForEach(r.leftOut, id: \.self) { row($0, "", "left out", .warn).help($0) }
                    }
                    ForEach(c.groups) { g in row(g.name, (g.files > 1 ? "\(g.files) files · " : "") + When.size(g.bytes), g.ok ? "match" : "differs", g.ok ? .good : .bad) }
                } }
            } else if m.libraryProblem == nil { Para(m.libraryWork == .checking ? "Hashing every file again…" : "After an export, each file is read back and compared with its SHA-256. Verify existing export does the same later, without \(HubNames.machine).") }
        }
    }
    func row(_ a: String, _ b: String, _ c: String, _ t: Tone) -> some View {
        HStack(spacing: 10) { Text(a).font(p.label(12)).foregroundStyle(p.tx).lineLimit(1).truncationMode(.middle); Spacer(minLength: 4); Note(b, .muted, size: 11.5).fixedSize(); Note(c, t, size: 11.5).fixedSize() }.frame(height: 24).overlay(alignment: .bottom) { p.faint.frame(height: p.hair) }.accessibilityElement(children: .combine)
    }
}
struct LibraryTree: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    /// The folders and files an export with these parts has.
    static func rows(_ parts: Set<LibraryPart>, threads: [String]) -> [(name: String, depth: Int, folder: Bool)] {
        var r: [(name: String, depth: Int, folder: Bool)] = [("index.html", 1, false), ("INDEX.md", 1, false), ("manifest.json", 1, false), (LibrarySums.name, 1, false)]
        if parts.contains(.messages) || parts.contains(.metadata) {
            r.append(("messages/", 1, true)); if parts.contains(.messages) { r += threads.map { ("\($0).md", 2, false) } }; if parts.contains(.metadata) { r += [("messages.json", 2, false), ("messages.sqlite", 2, false)] }
        }
        if parts.contains(.attachments) { r.append(("attachments/", 1, true)) }
        for x in LibraryPart.allCases where parts.contains(x) { r += x.folders.map { ("\($0)/", 1, true) } }
        return r
    }
    var body: some View {
        let r = Self.rows(m.libraryParts, threads: m.snap.threads.isEmpty ? [HubNames.key, "decisions", "daily-plan"] : m.snap.threads.map(\.id))
        Panel("OFFLINE LIBRARY", "readable without \(HubNames.machine)", fill: true) {
            ScrollView { VStack(alignment: .leading, spacing: 0) {
                text("\(LibraryOrder.name)/", true)
                ForEach(Array(r.enumerated()), id: \.offset) { i, x in
                    let end = !r[(i + 1)...].prefix { $0.depth >= x.depth }.contains { $0.depth == x.depth }, more = x.depth == 2 && r[(i + 1)...].contains { $0.depth == 1 }
                    HStack(spacing: 0) { Text((x.depth == 2 ? (more ? "│   " : "    ") : "") + (end ? "└── " : "├── ")).foregroundStyle(p.mu); text(x.name, x.folder); if x.name == "index.html" { Spacer(minLength: 6); Note("start here", .good, size: 11) } }
                }
            }.font(.system(size: 12, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
    func text(_ s: String, _ folder: Bool) -> some View { Text(s).font(.system(size: 12, design: .monospaced)).foregroundStyle(folder ? p.ac : p.tx).lineLimit(1).frame(height: 19) }
}
