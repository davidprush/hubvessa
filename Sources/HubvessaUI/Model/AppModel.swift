// What the window shows. Each feature adds its own actions in its own folder.
import SwiftUI
import HubvessaCore

enum Tab: String, CaseIterable, Sendable {
    case messages, plan, projects, records, fleet, knowledge, settings
    var works: Bool { true }
    /// The read-only / hub-backed tabs. They look at HubMachine and change nothing there unless approved.
    var reads: Bool { [.plan, .projects, .records, .fleet, .knowledge].contains(self) }
    var title: String { rawValue.capitalized }
}
enum PlanSegment: Int, CaseIterable, Sendable {
    case today, roadmap, planning
    var title: String { switch self { case .today: "Today"; case .roadmap: "Roadmap"; case .planning: "Planning" } }
}
enum RecordsSegment: Int, CaseIterable, Sendable {
    case history, files
    var title: String { switch self { case .history: "History"; case .files: "Files" } }
}
enum FleetSegment: Int, CaseIterable, Sendable {
    case telemetry, view3D, graph
    var title: String { switch self { case .telemetry: "Telemetry"; case .view3D: "3D view"; case .graph: "Graph" } }
}
enum KnowledgeSegment: Int, CaseIterable, Sendable {
    case rules, skills, scripts
    var title: String { switch self { case .rules: "Rules"; case .skills: "Skills"; case .scripts: "Scripts" } }
}
enum Showing: Int, Sendable { case all, files, decisions }
enum LinkState: Equatable, Sendable { case looking, online, offline(String) }
struct Dialog { var title: String, text: String, ok: String, bad = false, single = false, action: (() -> Void)? }

@MainActor public final class AppModel: ObservableObject {
    @Published var tab = Tab.messages {
        didSet {
            if tab != oldValue {
                media.stop()
                openInfo = nil
                if tab.reads { hubProblem = nil; Task { await lookAtHub() } }
                if tab == .messages { autoMarkRead() }
            }
        }
    }
    @Published var planSegment = PlanSegment.today { didSet { if planSegment != oldValue { openInfo = nil; if tab == .plan { Task { await lookAtHub() } } } } }
    @Published var recordsSegment = RecordsSegment.history { didSet { if recordsSegment != oldValue { media.stop(); openInfo = nil; if tab == .records { Task { await lookAtHub() } } } } }
    @Published var fleetSegment = FleetSegment.telemetry { didSet { if fleetSegment != oldValue { openInfo = nil; if tab == .fleet { Task { await lookAtHub() } } } } }
    @Published var knowledgeSegment = KnowledgeSegment.rules { didSet { if knowledgeSegment != oldValue { openInfo = nil } } }
    /// Bottom Terminal Drawer state, available beneath all 7 tabs.
    @Published var drawerOpen = false
    @Published var drawerHeight: CGFloat = 280
    /// Compact collapsible Attachments strip under the Messages composer.
    @Published var attachmentsOpen = true
    /// Which native macOS ⓘ info popover is currently open (nil when none).
    @Published var openInfo: String?

    @Published var prefs: Preferences
    @Published var dark = true               // the Mac's own appearance, for the System theme
    @Published var link = LinkState.looking {
        didSet {
            if link == .online, oldValue != .online, pendingLink != nil { retryDeepLink() }
            if case .offline = link, pendingLink != nil { linkNotice = "\(HubNames.machine) can't be reached. This link opens when the connection returns." }
        }
    }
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
    @Published var file: String? { didSet { if file != oldValue { media.stop() } } }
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
    @Published var scriptsPick = ScriptsPick()
    @Published var thumbnailGrid = false
    @Published var linkNotice: String?
    var pendingLink: DeepLink?
    var linkedRecords: Records?
    var linkGeneration = 0
    var lastSystemLink: (url: String, at: Date, source: String)?
    let media = MediaPlayback()
    let thumbnails: NSCache<NSString, Picture> = { let c = NSCache<NSString, Picture>(); c.totalCostLimit = 16 * 1024 * 1024; return c }()
    private(set) lazy var previewCache = PreviewCache(files.folder.appending(path: "preview-cache"))
    @Published var reminderForm = ReminderForm()
    @Published var reminderList: [Reminder]?
    @Published var reminderProblem: String?
    var reminderScheduler = ReminderScheduler()
    @Published var reminderPermissionDenied = false
    @Published var reminderWake = 0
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
    /// Set when the hub's helper is older than this app's and could not be updated. Settings shows it with an Update helper button.
    @Published var helperNotice: String?
    /// Tests replace the update. Nil uses the helper that comes with the app.
    var helperUpdater: (@MainActor () async throws -> String)?
    var helperUpdateBusy = false
    var helperUpdateAttempted = false
    /// Set when the hub's helper is older than this app's and could not be updated. Settings shows it with an Update helper button.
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
    var mark: String?, recordsAt = 0.0, reading = false, recordsTask: Task<Void, Never>?, historyTask: Task<Void, Never>?, fileTask: Task<Void, Never>?
    /// Pictures use a made-up day and reading.
    var clock: () -> Date = { Date() }, demoReading: Reading?
    private(set) lazy var shelf = ImageShelf(files.pictures) { [unowned self] in hub }
    let files: LocalFiles, mac: String, announce: @MainActor (Message, String) -> Void
    let connect: @Sendable (Address) -> any Hub
    var hub: any Hub {
        didSet {
            if !initializingHub, machineSetup.configured, !(hub is MonitoredHub) {
                hub = MonitoredHub(hub, access: access)
            }
        }
    }
    var initializingHub = true
    let access = MachineAccess()
    @Published var machineSetup = MachineSetup()
    /// The Terminal Drawer's shells. Nothing starts before the drawer is opened.
    private(set) lazy var desk = TerminalDesk(files: files) { [unowned self] in try terminalLaunch($0) }
    /// 1.0.1: whether the person can see the window, and the mark-read requests on their way or refused, by conversation and message.
    var watching = false, marking: Set<String> = [], markedFailed: Set<String> = []
    var seen: [String: Int]?, busy = false, again = false, loop: Task<Void, Never>?, searchTask: Task<Void, Never>?, saveTask: Task<Void, Never>?, jumpTask: Task<Void, Never>?
    var finder: Finder?
    /// Changes when the address does, so an answer from the old one is ignored.
    var round = 0
    /// Which conversation and how many messages `snap` holds.
    var loaded = ""

    public init(files: LocalFiles, mac: String = ThisMac.name, connect: @escaping @Sendable (Address) -> any Hub = { HubLink($0) }, announce: @escaping @MainActor (Message, String) -> Void = { _, _ in }, profile: HubProfile? = nil) {
        self.files = files; self.mac = mac; self.connect = connect; self.announce = announce
        let loadedPreferences = files.load("settings.json", Preferences())
        let p = profile.map { loadedPreferences.applying($0, thisMac: mac) } ?? loadedPreferences
        if p != loadedPreferences {
            let saved = files.folder.appending(path: "settings.json")
            if FileManager.default.fileExists(atPath: saved.path) {
                do {
                    _ = try JSONDecoder().decode(Preferences.self, from: Data(contentsOf: saved))
                    let backup = files.folder.appending(path: "settings-before-2.2.2-connection.json")
                    if !FileManager.default.fileExists(atPath: backup.path) { try FileManager.default.copyItem(at: saved, to: backup) }
                    try files.save("settings.json", p)
                } catch { NSLog("Hubvessa: connection settings were not saved: %@", error.localizedDescription) }
            }
        }
        prefs = p
        machineSetup = files.load(MachineSetup.file, MachineSetup())
        drawerHeight = CGFloat(max(160, min(520, p.drawerHeight)))
        drafts = files.load("drafts.json", Drafts()); outbox = Self.keptOutbox(files); libraryLast = files.load("library.json", nil); saved = files.load("downloads.json", []); hub = connect(p.address)
        access.monitoring = machineSetup.monitorsOnly(mac: mac)
        if machineSetup.configured {
            hub = MonitoredHub(hub, access: access)
            var n = HubNames.current
            if let active = machineSetup.machine(machineSetup.activeHub), active.role == MachineRole.hub.rawValue {
                let expected = machineSetup.address(of: active, helper: p.helper)
                if expected == p.address {
                    n.machine = active.name; n.role = active.role
                    n.addresses = expected.here ? [] : expected.hosts
                    n.account = expected.account; n.identity = expected.identity; n.hostKeyAlias = expected.hostKeyAlias
                }
            }
            HubNames.current = machineSetup.apply(to: n)
        }
        initializingHub = false
    }
    var palette: Palette { .of(prefs.look, macIsDark: dark) }
    var themeName: String { prefs.look == .system ? "System · macOS \(dark ? "dark" : "light")" : palette.name }
    var me: String { prefs.name.isEmpty ? ThisMac.person : prefs.name }
    var online: Bool { link == .online }
    var unread: Int { snap.threads.reduce(0) { $0 + $1.unread } }

    func savePrefs() { do { try files.save("settings.json", prefs) } catch { say(error.localizedDescription) } }
    func setLook(_ l: Preferences.Look) { prefs.look = l; savePrefs() }
    func say(_ t: String) { said = t; Task { try? await Task.sleep(for: .seconds(6)); if said == t { said = nil } } }

    func openPlan(_ seg: PlanSegment) { planSegment = seg; tab = .plan }
    func openRecords(_ seg: RecordsSegment) { recordsSegment = seg; tab = .records }
    func openFleet(_ seg: FleetSegment) { fleetSegment = seg; tab = .fleet }
    func openKnowledge(_ seg: KnowledgeSegment) { knowledgeSegment = seg; tab = .knowledge }
    func toggleDrawer() {
        drawerOpen.toggle()
        if drawerOpen { desk.focus() } else if openInfo == "terminal" { openInfo = nil }
    }
    func setDrawerHeight(_ h: CGFloat, max ceiling: CGFloat) {
        let top = max(200, ceiling)
        drawerHeight = min(top, max(160, h))
    }
    func commitDrawerHeight() {
        prefs.drawerHeight = Double(drawerHeight.rounded())
        savePrefs()
    }

    /// Looks for new messages every few seconds while the window's app runs, and less often while HubMachine is away.
    public func start() {
        guard loop == nil else { return }
        desk.live = true
        clearPasted(); clearOutboxFiles()
        loop = Task { [weak self] in
            while !Task.isCancelled { await self?.refresh(); await self?.lookAtHub(); try? await Task.sleep(for: .seconds(self?.online == true ? 4 : 15)) }
        }
    }
    public func finish() { media.stop(); recordsTask?.cancel(); recordsTask = nil; loop?.cancel(); desk.close(); saveDrafts(); hubLink?.close() }
}

extension AppModel {
    /// After sleep, or a time-zone change, schedule future reminders again and refresh the missed marks.
    public func remindersDidWake() {
        reminderWake += 1
        Task { await reminderScheduler.sync(reminders, now: clock()); reminderPermissionDenied = reminderScheduler.permissionDenied }
    }
}
