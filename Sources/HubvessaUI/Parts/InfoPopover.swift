// Native macOS ⓘ info popover button placed at the trailing end of each tab's action bar and the Terminal Drawer header.
import SwiftUI

struct InfoButton<Content: View>: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let id: String
    let label: String
    var edge: Edge = .bottom
    @ViewBuilder var content: () -> Content

    init(_ id: String, label: String, m: AppModel, edge: Edge = .bottom, @ViewBuilder content: @escaping () -> Content) {
        self.id = id; self.label = label; self.m = m; self.edge = edge; self.content = content
    }

    private var shown: Binding<Bool> {
        Binding(
            get: { m.openInfo == id },
            set: { v in
                let next = v ? id : (m.openInfo == id ? nil : m.openInfo)
                guard next != m.openInfo else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { m.openInfo = next } }
            }
        )
    }

    var body: some View {
        Button { m.openInfo = m.openInfo == id ? nil : id } label: {
            Image(systemName: m.openInfo == id ? "info.circle.fill" : "info.circle")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(m.openInfo == id ? p.ac : p.t2)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: p.native ? 6 : 3).fill(m.openInfo == id ? p.ac.opacity(0.14) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("About \(label)")
        .accessibilityLabel("About \(label)")
        .popover(isPresented: shown, arrowEdge: edge) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    content()
                }
                .padding(14)
                .frame(width: 360, alignment: .leading)
            }
            .frame(maxHeight: 460)
            .environment(\.pal, p)
            .foregroundStyle(p.tx)
            .tint(p.ac)
            .environment(\.colorScheme, p.dark ? .dark : .light)
        }
    }
}

/// A compact titled section inside an ⓘ info popover.
struct InfoSection<Content: View>: View {
    @Environment(\.pal) private var p
    let title: String
    let note: String
    @ViewBuilder var content: Content
    init(_ title: String, _ note: String = "", @ViewBuilder _ content: () -> Content) {
        self.title = title; self.note = note; self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(title).font(p.label(11.5, .bold)).kerning(p.kern(0.5)).foregroundStyle(p.native ? p.t2 : p.ac)
                if !note.isEmpty { Note(note, .muted, size: 11) }
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 4) { content }
        }
        .padding(.bottom, 2)
    }
}
