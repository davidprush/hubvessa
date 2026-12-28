// Exporting the library and checking an export, from Settings, the menu or ⌘K.
import SwiftUI
import AppKit
import HubvessaCore

enum LibraryWork: Equatable { case idle, running(LibraryProgress), checking }

extension AppModel {
    static let librarySection = "Export & Library"
    static let sections = ["Appearance", "Connection", "Messages", "Access", "Downloads", librarySection, "Privacy", hubSection]
    var exporting: Bool { libraryWork != .idle }
    var libraryParts: Set<LibraryPart> { Set(prefs.libraryParts) }
    func togglePart(_ p: LibraryPart) { let s = libraryParts.symmetricDifference([p]); prefs.libraryParts = LibraryPart.allCases.filter(s.contains); savePrefs() }
    func toggleZip() { prefs.libraryZip.toggle(); savePrefs() }
    /// Shown as "Documents / Hubvessa Library", never as a whole path.
    var libraryPlace: String { prefs.libraryFolder.pathComponents.suffix(2).filter { $0 != "/" }.joined(separator: " / ") }
    func chooseLibrary() {
        let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false; o.canCreateDirectories = true; o.prompt = "Use folder"; o.message = "The library is kept in a folder named \(LibraryOrder.name) inside the one you choose."
        if o.runModal() == .OK, let u = o.url { setLibrary(u) }
    }
    func setLibrary(_ u: URL) { prefs.library = (u.lastPathComponent == LibraryOrder.name ? u : u.appending(path: LibraryOrder.name)).path; savePrefs(); libraryCheck = nil; libraryProblem = nil }
    func revealLibrary() { NSWorkspace.shared.activateFileViewerSelecting([prefs.libraryFolder]) }
    var libraryIsThere: Bool { FileManager.default.fileExists(atPath: prefs.libraryFolder.appending(path: LibrarySums.name).path) }

    /// ⇧⌘E: shows the panel and starts.
    func askToExport() { tab = .settings; section = Self.librarySection; startExport() }
    func startExport() { guard !exporting else { return }; libraryTask = Task { await exportLibrary() } }
    func stopExport() { libraryTask?.cancel() }
    func exportLibrary() async {
        guard !exporting else { return }
        libraryRun += 1; let run = libraryRun; libraryProblem = nil; libraryCheck = nil; libraryWork = .running(LibraryProgress(0, 0, "Looking at \(HubNames.machine)"))
        let order = LibraryOrder(to: prefs.libraryFolder, parts: libraryParts, zip: prefs.libraryZip), h = hub, now = clock()
        do {
            let r = try await Library.export(order, over: h, now: now) { p in Task { @MainActor in if self.libraryRun == run, case .running = self.libraryWork { self.libraryWork = .running(p) } } }
            libraryLast = r; libraryCheck = r.check; do { try files.save("library.json", r) } catch { libraryProblem = error.localizedDescription }
            say("Library exported, \(r.check.files) files checked")
        } catch is CancellationError { libraryProblem = "The export was stopped. Nothing was replaced." }
        catch { libraryProblem = error.localizedDescription }
        libraryRun += 1; libraryWork = .idle; libraryTask = nil
    }
    func verifyLibrary() async {
        guard !exporting else { return }
        libraryWork = .checking; libraryProblem = nil; let f = prefs.libraryFolder
        do { libraryCheck = try await Task.detached { try LibrarySums.check(f) }.value } catch { libraryCheck = nil; libraryProblem = error.localizedDescription }
        libraryWork = .idle
    }
}
