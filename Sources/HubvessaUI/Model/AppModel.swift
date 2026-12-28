// What the window shows. Each feature adds its own actions in its own folder.
import SwiftUI
import HubvessaCore

enum Tab: String, CaseIterable, Sendable { case messages, terminal, roadmap, planning, today, history, files, telemetry, view3D = "3D view", graph, rules, skills, projects, settings
    var works: Bool { self == .messages || self == .terminal || self == .settings || reads }
    /// The read-only tabs. They look at HubMachine and change nothing there.
    var reads: Bool { [.roadmap, .planning, .today, .history, .files, .telemetry, .rules, .skills, .view3D, .graph, .projects].contains(self) }
    var title: String { self == .view3D ? rawValue : rawValue.capitalized }
}
enum Showing: Int, Sendable { case all, files, decisions }
enum LinkState: Equatable, Sendable { case looking, online, offline(String) }
struct Dialog { var title: String, text: String, ok: String, bad = false, single = false, action: (() -> Void)? }

@MainActor public final class AppModel: ObservableObject {
    @Published var tab = Tab.messages { didSet { if tab != oldValue, tab.reads { hubProblem = nil; Task { await lookAtHub() } }; if tab != oldValue, tab == .messages { autoMarkRead() } } }
    @Published var prefs: Preferences
    @Published var dark = true               // the Mac's own appearance, for the System theme
    @Published var link = LinkState.looking
    @Published var snap = Snapshot()
    @Published var thread = HubNames.key
    @Published var showing = Showing.all
    @Published var query = ""
    @Published var found: [Message]?
    @Published var focus: String?            // the message to bring into view
    @Published var drafts: Drafts
    @Published var sending: Message?
    @Published var outbox: Outbox            // messages that wait for HubMachine, oldest first
    @Published var flying: String?           // the queued message being sent now
    @Published var flushing = false
    @Published var kinds: Set<SearchKind> = [] // what a search is narrowed to
    @Published var searchNote: String?
    @Published var searchWanted = false      // ⌘F was pressed and the field does not have the keyboard yet
    @Published var switcher: SwitcherState?
    @Published var libraryWork = LibraryWork.idle
    @Published var libraryLast: LibraryResult?
    @Published var libraryCheck: LibraryCheck?
    @Published var libraryProblem: String?
    var libraryTask: Task<Void, Never>?, libraryRun = 0, lastPin: String?
    @Published var problem: String?          // shown above the composer until the next try
    @Published var said: String?             // a short confirmation in the status bar
    @Published var fetching: Set<String> = []
    @Published var dialog: Dialog?
    @Published var lightbox: Lightbox?       // the picture shown large, if any
    @Published var wake: Wake?               // whether new messages wake the Coordinator, as HubMachine last said
    @Published var doing: [String: Activity] = [:] // what the Coordinator is doing, by conversation
    @Published var acting: String?           // the message whose actions stay shown after a click
    @Published var replyAsked = 0            // goes up when Reply is chosen, so the composer takes the keyboard
    @Published var section = "Appearance"
    @Published var nearby: [String] = []
    @Published var limit = 300
    // What the read-only tabs show, and what is chosen in each.
    @Published var records: Records?
    @Published var hubProblem: String?
    @Published var roadmapPick = RoadmapPick()
    @Published var todayPick = TodayPick()
    @Published var historyPick = HistoryPick()
    @Published var historyFound: [Entry]?
    @Published var listings: [String: Listing] = [:]
    @Published var folder = ""
    @Published var file: String?
    @Published var looked: FileLook?
    @Published var fileQuery = ""
    @Published var hits: FileHits?
    @Published var previewing = false
    @Published var saved: [Saved]
    @Published var telemetry: Telemetry?
    @Published var thisMac: Reading?
    @Published var telemetryPick = TelemetryPick()
    @Published var rulesPick = RulesPick()
    @Published var skillsPick = SkillsPick()
    @Published var viewPick = ViewPick()
    @Published var graphPick = GraphPick()
    // Stage 4 planning: proposals, and what is chosen in Planning.
    @Published var proposals: [PlanProposal] = []
    @Published var targets: [HubFile] = []
    @Published var texts: [String: String] = [:]
    @Published var planningPick = PlanningPick()
    @Published var planningProblem: String?
    /// True while planningProblem is a failed approve, reject or proposal, which a refresh must leave on screen.
    var planningProblemHeld = false
    @Published var stage4 = false
    /// What the hub's helper said it is. Nil for one before 2.0.0, or before the first answer.
    @Published var helperVersion: String?
    // 2.0.0: the hub itself, its bots and its projects.
    @Published var roster: Roster?
    @Published var hubPart = HubPart.hub
    @Published var botInfo: BotAnswer?
    @Published var board: Board?
    @Published var projectPick = ProjectPick()
    @Published var hubTask = HubTask()
    @Published var hubForm = HubForm()
    @Published var welcome: Welcome?
    @Published var picks: [String: [Picked]] = [:]
    @Published var answering: Set<String> = []
    @Published var hintAt = 0
    @Published var hintsClosed: String?
    var mark: String?, recordsAt = 0.0, reading = false, historyTask: Task<Void, Never>?, fileTask: Task<Void, Never>?
    /// Pictures use a made-up day and reading.
    var clock: () -> Date = { Date() }, demoReading: Reading?
    private(set) lazy var shelf = ImageShelf(files.pictures) { [unowned self] in hub }
    let files: LocalFiles, mac: String, announce: @MainActor (Message, String) -> Void
    let connect: @Sendable (Address) -> any Hub
    var hub: any Hub
    /// The Terminal tab's shells. Nothing starts before that tab is opened.
    private(set) lazy var desk = TerminalDesk(files: files) { [unowned self] in try terminalLaunch($0) }
    /// 1.0.1: whether the person can see the window, and the mark-read requests on their way or refused, by conversation and message.
    var watching = false, marking: Set<String> = [], markedFailed: Set<String> = []
    var seen: [String: Int]?, busy = false, again = false, loop: Task<Void, Never>?, searchTask: Task<Void, Never>?, saveTask: Task<Void, Never>?, jumpTask: Task<Void, Never>?
    var finder: Finder?
    /// Changes when the address does, so an answer from the old one is ignored.
    var round = 0
    /// Which conversation and how many messages `snap` holds.
    var loaded = ""

    public init(files: LocalFiles, mac: String = ThisMac.name, connect: @escaping @Sendable (Address) -> any Hub = { HubLink($0) }, announce: @escaping @MainActor (Message, String) -> Void = { _, _ in }) {
        self.files = files; self.mac = mac; self.connect = connect; self.announce = announce
        let p = files.load("settings.json", Preferences())
        prefs = p; drafts = files.load("drafts.json", Drafts()); outbox = Self.keptOutbox(files); libraryLast = files.load("library.json", nil); saved = files.load("downloads.json", []); hub = connect(p.address)
    }
    var palette: Palette { .of(prefs.look, macIsDark: dark) }
    var themeName: String { prefs.look == .system ? "System · macOS \(dark ? "dark" : "light")" : palette.name }
    var me: String { prefs.name.isEmpty ? ThisMac.person : prefs.name }
    var online: Bool { link == .online }
    var unread: Int { snap.threads.reduce(0) { $0 + $1.unread } }

    func savePrefs() { do { try files.save("settings.json", prefs) } catch { say(error.localizedDescription) } }
    func setLook(_ l: Preferences.Look) { prefs.look = l; savePrefs() }
    func say(_ t: String) { said = t; Task { try? await Task.sleep(for: .seconds(6)); if said == t { said = nil } } }

    /// Looks for new messages every few seconds while the window's app runs, and less often while HubMachine is away.
    public func start() {
        guard loop == nil else { return }
        desk.live = true
        clearPasted(); clearOutboxFiles()
        loop = Task { [weak self] in
            while !Task.isCancelled { await self?.refresh(); await self?.lookAtHub(); try? await Task.sleep(for: .seconds(self?.online == true ? 4 : 15)) }
        }
    }
    public func finish() { loop?.cancel(); desk.close(); saveDrafts(); (hub as? HubLink)?.close() }
}
