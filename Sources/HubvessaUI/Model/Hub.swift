// Asking HubMachine for what the read-only tabs show. Every request here only reads.
import SwiftUI
import HubvessaCore

/// A file copied to this Mac, remembered here only.
struct Saved: Codable, Equatable, Identifiable {
    var id: String { "\(at) \(name)" }
    var name: String, at: Double, sha256: String
}

extension AppModel {
    /// Reads what the open tab needs. Records are asked for at most every 8 seconds and sent only when they changed.
    func lookAtHub(now: Bool = false) async {
        guard tab.reads, online else { return }
        if tab == .plan && planSegment == .planning { await loadPlanning() }; if tab == .projects { await loadBoard() }
        if tab == .fleet { await readTelemetry() }
        if tab == .fleet && (fleetSegment == .view3D || fleetSegment == .graph) { await refreshFleetListings() }
        if tab == .records && recordsSegment == .files { await syncFiles() }
        await readRecords(now: now)
    }

    private func readRecords(now: Bool) async {
        guard tab.reads, online else { return }
        let t = clock().timeIntervalSince1970
        guard now || records == nil || abs(t - recordsAt) >= 8 else { return }
        while let inFlight = recordsTask {
            await inFlight.value
            guard now else { return }
        }
        guard tab.reads, online else { return }
        let t2 = clock().timeIntervalSince1970
        guard now || records == nil || abs(t2 - recordsAt) >= 8 else { return }
        guard !reading else { return }
        let task = Task { [weak self] in
            guard let self else { return }
            self.reading = true
            defer {
                self.reading = false
                self.recordsTask = nil
            }
            var q = Request(.records); q.mark = self.mark
            if let a = await self.ask(q) {
                self.recordsAt = t2
                if let r = a.records {
                    self.records = r
                    self.reminderList = r.reminders
                    await self.reminderScheduler.sync(r.reminders, now: self.clock()); self.reminderPermissionDenied = self.reminderScheduler.permissionDenied
                }
                self.mark = a.mark
                self.hubProblem = nil
            }
        }
        recordsTask = task
        await task.value
    }
    /// One request. A problem is kept for the tab to show, and an answer from an address no longer in use is dropped.
    func ask(_ q: Request) async -> Reply? {
        let r = round
        do { let a = try await hub.call(q); return r == round ? a : nil }
        catch {
            guard r == round else { return nil }
            if error is Unreachable { link = .offline(error.localizedDescription) } else { hubProblem = error.localizedDescription }
            return nil
        }
    }

    /// Lists one folder without treating a missing folder as a hub problem.
    func listing(_ path: String) async -> Listing? {
        var q = Request(.list); q.path = path
        let r = round
        do {
            let a = try await hub.call(q)
            return r == round ? a.listing : nil
        } catch {
            if r == round, error is Unreachable { link = .offline(error.localizedDescription) }
            return nil
        }
    }

    /// Re-reads the Fleet 3D and Graph folders every time those views are looked at.
    func refreshFleetListings() async {
        for f in ["", "projects", "roadmap"] {
            if let l = await listing(f) { if listings[f] != l { listings[f] = l } }
            else if f != "" { listings[f] = nil }
        }
    }

    /// Re-lists cached folders, drops folders that are gone, and clears a preview whose file disappeared.
    func syncFiles() async {
        var paths = Set(listings.keys)
        paths.insert("")
        var walk = folder
        while true {
            paths.insert(walk)
            if walk.isEmpty { break }
            walk = (walk as NSString).deletingLastPathComponent
        }
        for p in paths.sorted() {
            if let l = await listing(p) {
                if listings[p] != l { listings[p] = l }
            } else {
                listings[p] = nil
            }
        }
        if !folder.isEmpty, listings[folder] == nil {
            var up = (folder as NSString).deletingLastPathComponent
            while !up.isEmpty, listings[up] == nil {
                listings[up] = nil
                up = (up as NSString).deletingLastPathComponent
            }
            folder = up
            file = nil
            looked = nil
        }
        // Drop cached listings whose folder is no longer named by its parent.
        for p in listings.keys where !p.isEmpty {
            let parent = (p as NSString).deletingLastPathComponent
            let name = (p as NSString).lastPathComponent
            if let parentList = listings[parent], !parentList.folders.contains(where: { $0.path == p || $0.name == name }) {
                listings[p] = nil
            }
        }
        if let f = file {
            let still = listings.values.contains { $0.files.contains { $0.path == f } } || (hits?.hits.contains { $0.file.path == f } ?? false)
            if let fresh = await lookQuiet(f) {
                if looked?.file != fresh.file || looked?.text != fresh.text { looked = fresh }
            } else {
                file = nil
                looked = nil
            }
            if !still && looked == nil { file = nil }
        }
        if hits != nil, !fileQuery.trimmingCharacters(in: .whitespaces).isEmpty {
            var q = Request(.find); q.text = fileQuery.trimmingCharacters(in: .whitespaces); q.path = folder
            let r = round
            do {
                let a = try await hub.call(q)
                if r == round, let h = a.hits { hits = h }
            } catch {
                if r == round, error is Unreachable { link = .offline(error.localizedDescription) }
            }
            if let f = file, !(hits?.hits.contains { $0.file.path == f } ?? false) {
                if await lookQuiet(f) == nil { file = nil; looked = nil }
            }
        }
    }

    func lookQuiet(_ path: String) async -> FileLook? {
        var q = Request(.look); q.path = path
        let r = round
        guard let a = try? await hub.call(q), r == round else { return nil }
        return a.look
    }

    func forgetHub() { media.stop(); thumbnails.removeAllObjects(); recordsTask?.cancel(); recordsTask = nil; records = nil; mark = nil; recordsAt = 0; hubProblem = nil; listings = [:]; folder = ""; file = nil; looked = nil; hits = nil; telemetry = nil; historyFound = nil; proposals = []; targets = []; texts = [:]; stage4 = false; roster = nil; botInfo = nil; board = nil; reminderList = nil; reminderProblem = nil }

    /// Copies a file from the hub to this Mac's download folder and checks its SHA-256. Nothing on HubMachine changes.
    func save(_ path: String) async {
        var q = Request(.look); q.path = path
        do {
            guard let f = try await hub.call(q).look?.file, let sum = f.sha256 else { return }
            let a = Attachment(id: path, name: f.name, size: f.size, sha256: sum)
            guard FileManager.default.fileExists(atPath: Transfer.target(a, in: prefs.folder).path) else { return await keep(a, replace: false) }
            dialog = Dialog(title: "Replace \(f.name)?", text: "A file with this name is already in \(prefs.folder.lastPathComponent). Replacing it can't be undone.", ok: "Replace", bad: true) { Task { await self.keep(a, replace: true) } }
        } catch { failed(path, error) }
    }
    func keep(_ a: Attachment, replace: Bool) async {
        guard fetching.insert(a.id).inserted else { return }
        defer { fetching.remove(a.id) }
        do {
            let u = try await Transfer.fetch(a, into: prefs.folder, replace: replace, from: .piece, over: hub)
            saved = Array(([Saved(name: u.lastPathComponent, at: clock().timeIntervalSince1970, sha256: a.sha256)] + saved).prefix(20)); try? files.save("downloads.json", saved)
            say("Saved \(u.lastPathComponent), SHA-256 checked")
        } catch { failed(a.name, error) }
    }
    private func failed(_ n: String, _ e: any Error) { dialog = Dialog(title: "\((n as NSString).lastPathComponent) was not saved", text: e.localizedDescription, ok: "OK", single: true, action: nil) }

    /// Opens the conversation with the Coordinator with the subject filled in. Nothing is sent until Send is pressed.
    func askAbout(_ what: String) {
        open(HubNames.key); showing = .all; tab = .messages
        let line = "About \(what): "; if !typed.contains(line) { typed = typed.isEmpty ? line : typed + "\n" + line }
    }
}
extension When {
    static func short(_ t: Double) -> String { Date(timeIntervalSince1970: t).formatted(Date.FormatStyle(locale: Locale(identifier: "en_US")).month(.abbreviated).day()) + " " + time(t) }
    static let zone = TimeZone.current.localizedName(for: .shortGeneric, locale: Locale(identifier: "en_US")) ?? ""
    /// "2026-01-31" as a date at noon, so no time zone moves it to another day.
    static func date(_ d: String) -> Date? { let p = d.split(separator: "-").compactMap { Int($0) }; return p.count == 3 ? Calendar(identifier: .gregorian).date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) : nil }
    static func plain(_ d: Date) -> String { let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!) }
    static func weekday(_ d: String) -> String { date(d).map { let s = Date.FormatStyle(locale: Locale(identifier: "en_US")); return $0.formatted(s.weekday(.abbreviated)) + " " + $0.formatted(s.day()) } ?? d }
}
