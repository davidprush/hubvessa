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
        let t = clock().timeIntervalSince1970
        if tab == .planning { await loadPlanning() }; if tab == .projects { await loadBoard() }
        if tab == .telemetry || tab == .view3D || tab == .graph { await readTelemetry() }
        if tab == .view3D || tab == .graph { for f in ["", "projects", "roadmap"] where listings[f] == nil { var q = Request(.list); q.path = f; if let l = await ask(q)?.listing { listings[f] = l } } }
        if tab == .files { if listings[""] == nil || now { await openFolder(folder) } }
        guard now || records == nil || abs(t - recordsAt) >= 8, !reading else { return }
        reading = true; defer { reading = false }
        var q = Request(.records); q.mark = mark
        if let a = await ask(q) { recordsAt = t; if let r = a.records { records = r }; mark = a.mark; hubProblem = nil }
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
    func forgetHub() { records = nil; mark = nil; recordsAt = 0; hubProblem = nil; listings = [:]; folder = ""; file = nil; looked = nil; hits = nil; telemetry = nil; historyFound = nil; proposals = []; targets = []; texts = [:]; stage4 = false; roster = nil; botInfo = nil; board = nil }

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
