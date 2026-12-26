// The search field in the side list and the kinds under it.
import SwiftUI
import HubvessaCore

struct SearchBox: View {
    @ObservedObject var m: AppModel
    @FocusState private var typing: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Field("Search messages…", Binding(get: { m.query }, set: { m.query = $0; m.search() }), mono: false, focus: $typing).disabled(!m.online && m.query.isEmpty).help("Search messages (⌘F)")
                .onKeyPress(.escape) { m.clearSearch(); typing = false; return .handled }
            Wrap(gap: 5) { ForEach(SearchKind.allCases, id: \.self) { k in Chip(k.title, on: m.kinds.contains(k)) { m.toggle(k) } }; if m.found != nil { Chip("Clear", on: false, clear: true) { m.clearSearch() } } }.disabled(!m.online && m.kinds.isEmpty)
        }.task(id: m.searchWanted) { if m.searchWanted { typing = true; m.searchWanted = false } }
    }
}
/// A choice that can be on together with others.
struct Chip: View {
    @Environment(\.pal) private var p
    @Environment(\.isEnabled) private var able
    let title: String, on: Bool, clear: Bool, action: () -> Void
    init(_ t: String, on: Bool, clear: Bool = false, action: @escaping () -> Void) { title = t; self.on = on; self.clear = clear; self.action = action }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) { if clear { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }; Text(title).font(p.label(11, .semibold)) }.foregroundStyle(on ? p.ac : p.t2).fixedSize().padding(.horizontal, 8).padding(.vertical, 2.5)
                .background(Capsule().fill(on ? p.ac.opacity(0.17) : p.knob)).overlay(Capsule().strokeBorder(on ? p.ac.opacity(0.8) : p.bd, lineWidth: p.native ? 0.75 : 1)).contentShape(Capsule()).opacity(able ? 1 : 0.5)
        }.buttonStyle(.plain).help(clear ? "Leave the search" : "Only messages with this. Several together narrow further.").accessibilityLabel(clear ? "Clear search" : "Only \(title.lowercased())").accessibilityAddTraits(on ? .isSelected : [])
    }
}
