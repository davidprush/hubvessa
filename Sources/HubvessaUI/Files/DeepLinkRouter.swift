// Takes a hubvessa:// link to the place it names. Only navigation happens here.
import SwiftUI
import AppKit
import HubvessaCore

@MainActor public enum DeepLinkInbox {
    static var reopen: (() -> Void)?
    static weak var window: NSWindow?

    static func bringForward() {
        guard let app = NSApp else { return }
        app.activate(ignoringOtherApps: true)
        if let w = window, w.isVisible || w.isMiniaturized {
            if w.isMiniaturized { w.deminiaturize(nil) }
            w.makeKeyAndOrderFront(nil)
        } else if let reopen {
            reopen()
        } else if let w = window {
            w.makeKeyAndOrderFront(nil)
        }
    }
}

struct MainWindowProbe: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ v: NSView, context: Context) {}
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { DeepLinkInbox.window = window }
        }
    }
}

public struct DeepLinkHost: View {
    @ObservedObject var m: AppModel
    @Environment(\.openWindow) private var openWindow
    public init(_ m: AppModel) { self.m = m }
    public var body: some View {
        RootView(m).frame(minWidth: 1200, minHeight: 700).ignoresSafeArea()
            .background(MainWindowProbe())
            .onOpenURL { u in m.openDeepLink(u, source: "window") }
            .onAppear { capture() }
    }
    private func capture() {
        let open = openWindow
        DeepLinkInbox.reopen = { open(id: "main") }
    }
}
extension DeepLink {
    static func skill(_ s: Skill) -> String {
        DeepLink.knowledge("skills", ((s.path as NSString).deletingLastPathComponent as NSString).lastPathComponent)
    }
}

extension AppModel {
    public func openDeepLink(_ u: URL, source: String = "app") {
        let text = u.relativeString, now = Date()
        if let last = lastSystemLink, last.url == text, last.source != source, now.timeIntervalSince(last.at) < 0.5 {
            lastSystemLink = nil
            return
        }
        lastSystemLink = (text, now, source)
        receiveDeepLink(text)
        DeepLinkInbox.bringForward()
    }

    func receiveDeepLink(_ text: String) {
        linkGeneration += 1
        pendingLink = nil
        guard let d = DeepLink.parse(text) else {
            linkNotice = "That Hubvessa link was refused or names no place here."
            say("That Hubvessa link was refused or names no place here.")
            return
        }
        let g = linkGeneration
        linkNotice = nil
        Task { await follow(d, generation: g) }
    }

    func retryDeepLink() {
        guard online, let d = pendingLink else { return }
        pendingLink = nil
        let g = linkGeneration
        Task { await follow(d, generation: g) }
    }

    func follow(_ d: DeepLink, generation g: Int) async {
        guard g == linkGeneration else { return }
        lightbox = nil
        media.stop()
        // Show the destination tab at once, even while the hub is still connecting.
        switch d {
        case .files: openRecords(.files)
        case .tab(let t, let s): openTab(t, s); return
        case .knowledge(let k, _): openKnowledge(KnowledgeSegment.allCases.first { $0.title.lowercased() == k } ?? .rules)
        case .roadmap: openPlan(.roadmap)
        case .message: tab = .messages
        }
        guard online else {
            pendingLink = d
            linkNotice = link == .looking ? nil : "\(HubNames.machine) can't be reached. This link opens when the connection returns."
            return
        }
        let r = round
        switch d {
        case .files(let path, let folderWanted):
            fileTask?.cancel(); hits = nil; fileQuery = ""
            let ok = await openLinkedPath(path, folderWanted: folderWanted, generation: g)
            if !ok, g == linkGeneration, !online { pendingLink = d }
        case .knowledge(let kind, let name):
            guard let name else { return }
            let known = await knownKnowledge(kind, name)
            if records == nil || !known {
                var q = Request(.records); q.mark = nil
                if let a = try? await hub.call(q), r == round { linkedRecords = a.records }
            }
            guard g == linkGeneration, r == round else { return }
            let rec = linkedRecords ?? records
            linkedRecords = nil
            switch kind {
            case "skills":
                if let s = rec?.skills.first(where: { $0.name == name || (($0.path as NSString).deletingLastPathComponent as NSString).lastPathComponent == name }) {
                    skillsPick = SkillsPick(skill: s.id)
                    if records == nil { records = rec; mark = nil }
                    else if records?.skills.contains(where: { $0.id == s.id }) == false { records = rec; mark = nil }
                } else { linkNotice = "\(name) is not in the hub store any more." }
            case "scripts":
                if let s = rec?.scripts.first(where: { $0.name == name }) {
                    scriptsPick = ScriptsPick(chosen: s.id)
                    if records?.scripts.contains(where: { $0.id == s.id }) != true { records = rec; mark = nil }
                } else { linkNotice = "\(name) is not in the hub store any more." }
            case "rules":
                let rules = rec?.rules
                let groups = [rules?.standing ?? [], rules?.gates ?? [], rules?.deny ?? [], rules?.approve ?? []]
                var found = false
                for (i, list) in groups.enumerated() {
                    if let rule = list.first(where: { $0.name == name }) { rulesPick = RulesPick(group: i + 1, rule: rule.id); found = true; break }
                }
                if !found { linkNotice = "\(name) is not in the hub store any more." }
            default: break
            }
        case .roadmap(let version, let stageName):
            if records == nil || version.map({ v in records?.roadmaps.contains { $0.version == v } == false }) == true {
                if let a = try? await hub.call(Request(.records)), r == round, let rec = a.records { records = rec; mark = a.mark; recordsAt = clock().timeIntervalSince1970 }
            }
            guard g == linkGeneration, r == round else { return }
            let all = records?.roadmaps ?? []
            guard let rm = version.map({ v in all.first { $0.version == v } }) ?? (version == nil ? all.first : nil) else {
                roadmapPick = RoadmapPick(showing: roadmapPick.showing)
                linkNotice = version.map { "Roadmap \($0) is not in the hub store any more." } ?? "There is no roadmap in the hub store."
                return
            }
            var pick = RoadmapPick(version: rm.id, showing: roadmapPick.showing)
            if let stageName {
                let slug = { (s: String) in s.lowercased().replacingOccurrences(of: " ", with: "-") }
                if let st = rm.stages.first(where: { $0.id == stageName || $0.title == stageName || $0.label.caseInsensitiveCompare(stageName) == .orderedSame || slug($0.title) == slug(stageName) || slug($0.label) == slug(stageName) }) {
                    pick.stage = st.id
                } else { linkNotice = "\(stageName) is not in roadmap \(rm.version)." }
            }
            roadmapPick = pick
        case .message(let id):
            if let m = snap.messages.first(where: { $0.id == id }) { reveal(m) }
            else {
                // Search the hub for messages only through what is already loaded; otherwise say it is not here.
                linkNotice = "Message \(id) is not in the open conversation."
            }
        case .tab: break
        }
    }

    private func knownKnowledge(_ kind: String, _ name: String) async -> Bool {
        switch kind {
        case "skills": records?.skills.contains { $0.name == name || (($0.path as NSString).deletingLastPathComponent as NSString).lastPathComponent == name } ?? false
        case "scripts": records?.scripts.contains { $0.name == name } ?? false
        default: records != nil
        }
    }

    func openTab(_ name: String, _ segment: String?) {
        guard let t = Tab(rawValue: name) else { return }
        if let segment, let i = DeepLink.segments(of: name).firstIndex(of: segment) {
            switch t {
            case .plan: if let s = PlanSegment(rawValue: i) { planSegment = s }
            case .records: if let s = RecordsSegment(rawValue: i) { recordsSegment = s }
            case .fleet: if let s = FleetSegment(rawValue: i) { fleetSegment = s }
            case .knowledge: if let s = KnowledgeSegment(rawValue: i) { knowledgeSegment = s }
            default: break
            }
        }
        tab = t
    }

    /// Walks from the root, using only entries the hub lists.
    private func openLinkedPath(_ path: String, folderWanted: Bool, generation g: Int) async -> Bool {
        let r = round
        func list(_ p: String) async -> Listing? {
            var q = Request(.list); q.path = p
            do {
                let a = try await hub.call(q)
                guard r == round else { return nil }
                return a.listing
            } catch {
                if r == round, error is Unreachable { link = .offline(error.localizedDescription) }
                return nil
            }
        }
        let root = await list("")
        guard g == linkGeneration, r == round else { return true }
        guard let root else {
            if !online { linkNotice = "\(HubNames.machine) can't be reached. This link opens when the connection returns." }
            return false
        }
        listings[""] = root
        var current = ""
        var parent = root
        var chosen: HubFile?
        let parts = path.isEmpty ? [] : path.split(separator: "/").map(String.init)
        for (i, p) in parts.enumerated() {
            let next = current.isEmpty ? p : current + "/" + p
            if let dir = parent.folders.first(where: { $0.path == next }) {
                guard let l = await list(dir.path) else {
                    guard g == linkGeneration, r == round else { return true }
                    if !online { linkNotice = "\(HubNames.machine) can't be reached. This link opens when the connection returns."; return false }
                    linkNotice = "\(p) is not in the hub store any more."
                    break
                }
                guard g == linkGeneration, r == round else { return true }
                listings[dir.path] = l; current = dir.path; parent = l
            } else if i == parts.count - 1, !folderWanted, let f = parent.files.first(where: { $0.path == next }) {
                chosen = f
            } else {
                // A folder may hold more than the list shows; ask for the file itself, which applies the same checks.
                if parent.cut, i == parts.count - 1, let seen = await lookQuiet(next) {
                    guard g == linkGeneration, r == round else { return true }
                    folder = current; file = seen.file.path; looked = seen
                    return true
                }
                linkNotice = "\(p) is not in the hub store any more."
                break
            }
        }
        folder = current; file = nil; looked = nil
        if let chosen {
            let seen = await lookQuiet(chosen.path)
            guard g == linkGeneration, r == round else { return true }
            if let seen { file = chosen.path; looked = seen }
            else {
                if !online { linkNotice = "\(HubNames.machine) can't be reached. This link opens when the connection returns."; return false }
                linkNotice = "\(chosen.name) is not in the hub store any more."
            }
        }
        return true
    }

    var selectedLink: String {
        if let file { return DeepLink.files(file) }
        return DeepLink.files(folder, folder: true)
    }

    @discardableResult func copyLink(_ text: String, to board: NSPasteboard = .general) -> Bool {
        guard DeepLink.parse(text) != nil else { say("That place can't be shared as a Hubvessa link."); return false }
        guard Clip.copy(text, to: board) else { return false }
        say("Link copied")
        return true
    }
}

struct CopyLinkMenu: ViewModifier {
    let link: String?
    let m: AppModel?
    @ViewBuilder func body(content: Content) -> some View {
        if let link, let m {
            content.contextMenu { Button("Copy Link") { m.copyLink(link) } }
        } else { content }
    }
}

extension View {
    func copyLink(_ m: AppModel, _ link: String?) -> some View { modifier(CopyLinkMenu(link: link, m: m)) }
}

struct DeepLinks: ViewModifier {
    @ObservedObject var m: AppModel
    func body(content: Content) -> some View {
        content.environment(\.openURL, OpenURLAction { u in
            if u.scheme?.lowercased() == "hubvessa" {
                m.receiveDeepLink(u.relativeString)
                return .handled
            }
            return ["http", "https", "mailto"].contains(u.scheme?.lowercased() ?? "") ? .systemAction : .discarded
        })
    }
}

struct DeepLinkNotice: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            Note(text, .warn, size: 12, wraps: true)
            Btn("Dismiss") { m.linkNotice = nil }
        }.padding(.horizontal, 13).padding(.vertical, 6)
    }
}
