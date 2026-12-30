// ⌘K: goes to a tab, a sub-view, a conversation or a pinned message, or does one thing, by typing part of its name.
import SwiftUI
import HubvessaCore

struct SwitchItem: Identifiable {
    let id: String, title: String, detail: String, icon: String, keys: String, act: @MainActor (AppModel) -> Void
    init(_ id: String, _ title: String, _ detail: String, _ icon: String, keys: String = "", act: @escaping @MainActor (AppModel) -> Void) { self.id = id; self.title = title; self.detail = detail; self.icon = icon; self.keys = keys; self.act = act }
}
struct SwitcherState: Equatable { var query = "", at = 0 }

@MainActor enum Switcher {
    static func items(_ m: AppModel) -> [SwitchItem] {
        let threads = m.snap.threads.map { c in SwitchItem("thread.\(c.id)", c.title, c.unread > 0 ? "conversation · \(c.unread) new" : "conversation", "bubble.left.and.bubble.right") { $0.tab = .messages; $0.open(c.id) } }
        let actions = [
            SwitchItem("terminal", "Terminal Drawer", "drawer", "terminal", keys: "⌘J") { $0.toggleDrawer() },
            SwitchItem("search", "Search Messages", "action", "magnifyingglass", keys: "⌘F") { $0.askToSearch() },
            SwitchItem("export", "Export Library", "action", "square.and.arrow.down", keys: "⇧⌘E") { $0.askToExport() },
            SwitchItem("verify", "Verify Existing Export", "action", "checkmark.shield") { m in m.tab = .settings; m.section = AppModel.librarySection; Task { await m.verifyLibrary() } },
            SwitchItem("compose", "Write a Message", "action", "square.and.pencil") { $0.tab = .messages; $0.clearSearch(); $0.replyAsked += 1 },
            SwitchItem("attach", "Attach Files…", "action", "paperclip", keys: "⇧⌘A") { $0.tab = .messages; $0.chooseFiles() },
            SwitchItem("read", "Mark Read", "action", "envelope.open", keys: "⇧⌘U") { $0.markRead() },
            SwitchItem("pin", "Next Pinned Message", "action", "pin", keys: "⇧⌘P") { $0.nextPinned() },
        ]
        let tabs = Tab.allCases.map { t in
            let key: String = switch t {
            case .messages: "⌘1"
            case .plan: "⌘3"
            case .projects: "⌘4"
            case .records: "⌘5"
            case .fleet: "⌘6"
            case .knowledge: "⌘7"
            case .settings: "⌘,"
            }
            return SwitchItem("tab.\(t.rawValue)", t.title, "tab", t == .settings ? "gearshape" : "rectangle.topthird.inset.filled", keys: key) { $0.tab = t }
        }
        let subviews = [
            SwitchItem("sub.today", "Today", "Plan", "checklist") { $0.openPlan(.today) },
            SwitchItem("sub.roadmap", "Roadmap", "Plan", "map") { $0.openPlan(.roadmap) },
            SwitchItem("sub.planning", "Planning", "Plan", "doc.badge.gearshape") { $0.openPlan(.planning) },
            SwitchItem("sub.history", "History", "Records", "clock.arrow.circlepath") { $0.openRecords(.history) },
            SwitchItem("sub.files", "Files", "Records", "folder") { $0.openRecords(.files) },
            SwitchItem("sub.telemetry", "Telemetry", "Fleet", "waveform.path.ecg") { $0.openFleet(.telemetry) },
            SwitchItem("sub.view3D", "3D view", "Fleet", "cube") { $0.openFleet(.view3D) },
            SwitchItem("sub.graph", "Graph", "Fleet", "point.3.connected.trianglepath.dotted") { $0.openFleet(.graph) },
            SwitchItem("sub.rules", "Rules", "Knowledge", "shield") { $0.openKnowledge(.rules) },
            SwitchItem("sub.skills", "Skills", "Knowledge", "sparkles") { $0.openKnowledge(.skills) },
            SwitchItem("sub.scripts", "Scripts", "Knowledge", "terminal") { $0.openKnowledge(.scripts) },
        ]
        let sections = AppModel.sections.map { s in SwitchItem("section.\(s)", s, "settings", "gearshape") { $0.tab = .settings; $0.section = s } }
        let pins = m.snap.pinned.map { x in SwitchItem("pin.\(x.id)", x.preview, "pinned", "pin") { $0.reveal(x) } }
        return threads + actions + tabs + subviews + sections + pins
    }
    /// Names that start with the words come first, then words inside a name, then anything that holds them all.
    static func match(_ all: [SwitchItem], _ query: String) -> [SwitchItem] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased(), w = Words(q); guard !w.isEmpty else { return all.filter { !$0.id.hasPrefix("section.") && !$0.id.hasPrefix("sub.") } }
        func rank(_ i: SwitchItem) -> Int? { let t = i.title.lowercased(); return t.hasPrefix(q) ? 0 : t.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains { $0.hasPrefix(q) } ? 1 : w.areIn(i.title) ? 2 : w.areIn(i.title + " " + i.detail) ? 3 : nil }
        var out = all.enumerated().compactMap { n, i in rank(i).map { ($0, n, i) } }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
        let words = query.trimmingCharacters(in: .whitespaces)
        out.append(SwitchItem("find", "Search messages for “\(words)”", "full-text", "text.magnifyingglass") { $0.clearSearch(); $0.tab = .messages; $0.query = words; $0.search() })
        return out
    }
}
extension AppModel {
    var switchItems: [SwitchItem] { Switcher.match(Switcher.items(self), switcher?.query ?? "") }
    func toggleSwitcher() { guard dialog == nil, lightbox == nil else { return }; switcher = switcher == nil ? SwitcherState() : nil }
    func choose(_ i: SwitchItem) { switcher = nil; i.act(self) }
    /// ↑ ↓ ⏎ and Esc, whatever is typed. True when the key was used.
    func switcherKey(_ code: UInt16) -> Bool {
        guard switcher != nil else { return false }
        let all = switchItems, n = all.count
        switch code {
        case 53: switcher = nil
        case 126: if n > 0 { switcher!.at = (switcher!.at - 1 + n) % n }
        case 125: if n > 0 { switcher!.at = (switcher!.at + 1) % n }
        case 36, 76: if all.indices.contains(switcher!.at) { choose(all[switcher!.at]) }
        default: return false
        }
        return true
    }
}
struct SwitcherView: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    @FocusState private var typing: Bool
    var body: some View {
        let all = m.switchItems, at = m.switcher?.at ?? 0
        ZStack(alignment: .top) {
            Color.black.opacity(p.dark ? 0.45 : 0.25).contentShape(Rectangle()).onTapGesture { m.switcher = nil }.accessibilityHidden(true)
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .semibold)).foregroundStyle(p.t2)
                    TextField("", text: Binding(get: { m.switcher?.query ?? "" }, set: { m.switcher = SwitcherState(query: $0) }), prompt: Text("Go to a tab, a conversation or an action…").foregroundStyle(p.mu)).textFieldStyle(.plain).font(.ui(16)).foregroundStyle(p.tx).focused($typing).accessibilityLabel("Go to")
                    Text("esc").font(p.label(10.5, .semibold)).foregroundStyle(p.mu).padding(.horizontal, 6).padding(.vertical, 2).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(p.bd, lineWidth: p.hair))
                }.padding(.horizontal, 15).frame(height: 48)
                p.bd.frame(height: p.hair)
                ScrollViewReader { r in
                    ScrollView { VStack(spacing: 1) { ForEach(Array(all.enumerated()), id: \.element.id) { i, x in row(x, i == at).id(x.id) } }.padding(6) }.frame(height: min(CGFloat(all.count), 10) * 35 + 11)
                        .onChange(of: at) { _, n in if all.indices.contains(n) { r.scrollTo(all[n].id) } }
                }
            }
            .frame(width: 580).background(p.win).clipShape(RoundedRectangle(cornerRadius: p.corner)).overlay(RoundedRectangle(cornerRadius: p.corner).strokeBorder(p.bs, lineWidth: p.hair)).overlay { if !p.native { Corners().fill(p.ac).allowsHitTesting(false) } }
            .shadow(color: .black.opacity(0.35), radius: 24, y: 10).padding(.top, 96)
        }
        .background(KeyWatch { e, w in e.isBare && !w.isComposingText && m.switcherKey(e.keyCode) })
        .onAppear { typing = true }.accessibilityElement(children: .contain).accessibilityLabel("Quick switcher").accessibilityAddTraits(.isModal)
    }
    private func row(_ x: SwitchItem, _ on: Bool) -> some View {
        let q = on ? p.selected : p
        return Button { m.choose(x) } label: {
            HStack(spacing: 10) {
                Image(systemName: x.icon).font(.system(size: 12.5)).foregroundStyle(q.tone(.plain)).frame(width: 20)
                Text(x.title).font(.ui(13.5, .medium)).foregroundStyle(q.tone(.text)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 8)
                Text(x.detail).font(p.label(11)).foregroundStyle(q.tone(.muted)).lineLimit(1).fixedSize()
                if !x.keys.isEmpty { Text(x.keys).font(p.label(11, .semibold)).foregroundStyle(q.tone(.plain)).fixedSize() }
            }.padding(.horizontal, 10).frame(height: 34).background(RoundedRectangle(cornerRadius: p.native ? 7 : 3).fill(on ? p.sel : .clear)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("\(x.title), \(x.detail)").accessibilityAddTraits(on ? .isSelected : [])
    }
}
