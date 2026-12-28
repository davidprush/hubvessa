// Stage 4: proposed edits to the roadmap and the daily plans. A proposal is kept beside the hub, never in it,
// until the owner approves it. Rejecting or leaving a proposal writes nothing to the roadmap or the plans.
import Foundation

public enum EditKind: String, Codable, Sendable, CaseIterable { case replace, add, remove
    public var word: String { switch self { case .replace: "Change a line"; case .add: "Add a line"; case .remove: "Remove a line" } }
}
public enum ProposalState: String, Codable, Sendable { case waiting, approved, rejected
    public var word: String { switch self { case .waiting: "waiting for you"; case .approved: "approved and written"; case .rejected: "rejected, nothing written" } }
}

public struct PlanProposal: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    /// Path inside the hub, such as "roadmap/Garden-Roadmap-2.0.0.md" or "plans/daily/2026-12-24.md".
    public var path: String
    public var kind: EditKind
    /// The line as it is now (for change and remove), or the line to add after (for add; empty adds at the end).
    public var before: String
    /// The new line (for change and add).
    public var after: String
    public var why: String
    public var from: String
    public var made: Double
    /// SHA-256 of the file when the proposal was made, so an approval never writes over a file that changed since.
    public var base: String
    public var state = ProposalState.waiting
    public var decided: Double?
    public var outcome: String?
    public init(id: String = UUID().uuidString.lowercased(), path: String, kind: EditKind, before: String, after: String, why: String, from: String, made: Double, base: String) {
        self.id = id; self.path = path; self.kind = kind; self.before = before; self.after = after; self.why = why; self.from = from; self.made = made; self.base = base
    }
    /// Closed because the file was edited by something else while the approval was being saved, not because the owner rejected it.
    public var closedByConflict: Bool { state == .rejected && outcome?.hasPrefix("Not approved cleanly:") == true }
    /// What Planning shows for this proposal. A conflict is not a rejection, so it is not labelled as one.
    public var stateWord: String { closedByConflict ? "file changed" : state.word }
    public var file: String { (path as NSString).lastPathComponent }
    public var target: String { path.hasPrefix("plans/") ? "plan" : "roadmap" }
}

/// One line of the difference a proposal would make.
public struct DiffLine: Equatable, Sendable, Identifiable {
    public enum Mark: String, Sendable { case same, removed, added }
    public var mark: Mark, text: String, n: Int
    public var id: Int { n }
}

public enum PlanEdits {
    /// Only the roadmap files and the daily plans can be proposed for. Rules, skills, history and everything else are refused.
    public static func allowed(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !path.contains(".."), !path.contains("\0"), parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") }) else { return false }
        if parts.count == 2, parts[0] == "roadmap" { return parts[1].lowercased().contains("roadmap") && parts[1].hasSuffix(".md") }
        if parts.count == 3, parts[0] == "plans", parts[1] == "daily" { return parts[2].wholeMatch(of: /\d{4}-\d{2}-\d{2}\.md/) != nil }
        return false
    }

    /// The file after the edit, or why the edit cannot be made.
    public static func apply(_ e: PlanProposal, to text: String) throws -> String {
        var lines = text.components(separatedBy: "\n")
        let endsNewline = text.hasSuffix("\n")
        if endsNewline { lines.removeLast() }
        func line(_ s: String) throws -> String { let t = s.trimmingCharacters(in: .newlines); guard !t.contains("\n") else { throw HubError("A proposal changes one line at a time.") }; return t }
        switch e.kind {
        case .replace, .remove:
            let hits = lines.indices.filter { lines[$0] == e.before }
            guard hits.count == 1, let i = hits.first else { throw HubError(hits.isEmpty ? "The line to change is no longer in \(e.file)." : "The line to change is in \(e.file) more than once.") }
            if e.kind == .remove { lines.remove(at: i) } else { let a = try line(e.after); guard !a.isEmpty else { throw HubError("The new line is empty.") }; lines[i] = a }
        case .add:
            let a = try line(e.after); guard !a.isEmpty else { throw HubError("The new line is empty.") }
            if e.before.isEmpty { lines.append(a) } else {
                let hits = lines.indices.filter { lines[$0] == e.before }
                guard hits.count == 1, let i = hits.first else { throw HubError("The line to add after is no longer in \(e.file), or is there more than once.") }
                lines.insert(a, at: i + 1)
            }
        }
        return lines.joined(separator: "\n") + (endsNewline ? "\n" : "")
    }

    /// The lines around the change, marked as they are now and as they would be.
    public static func diff(_ e: PlanProposal, in text: String, around: Int = 2) -> [DiffLine] {
        let lines = text.components(separatedBy: "\n")
        var body = lines
        while body.count > 1, body.last == "" { body.removeLast() }
        let anchor = e.kind == .add && e.before.isEmpty ? body.count - 1 : body.firstIndex(of: e.before) ?? 0
        let shown = body
        let lo = max(0, anchor - around), hi = min(shown.count - 1, anchor + around)
        var out: [DiffLine] = [], n = 0
        func add(_ m: DiffLine.Mark, _ t: String) { out.append(DiffLine(mark: m, text: t, n: n)); n += 1 }
        guard lo <= hi else { if e.kind == .add { add(.added, e.after) }; return out }
        for i in lo...hi {
            if i == anchor {
                switch e.kind {
                case .replace: add(.removed, shown[i]); add(.added, e.after)
                case .remove: add(.removed, shown[i])
                case .add: add(.same, shown[i]); add(.added, e.after)
                }
            } else { add(.same, shown[i]) }
        }
        return out
    }
}

/// The proposals, kept in proposals/ beside the hub folder on HubMachine. Reading and writing them never touches hub/.
public struct ProposalStore: Sendable {
    public let base: URL
    var folder: URL { base.appending(path: "proposals") }
    var file: URL { folder.appending(path: "plan-proposals.json") }
    let hub: HubFolder

    public init(hub: HubFolder) { self.base = hub.base; self.hub = hub }
    public init(_ base: URL) { self.base = base; self.hub = HubFolder(base) }

    public func all() -> [PlanProposal] { (try? load()) ?? [] }
    /// A proposals file that is there but cannot be read is an error, so it is never written over.
    private func load() throws -> [PlanProposal] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        guard let d = try? Data(contentsOf: file), let a = try? JSONDecoder().decode([PlanProposal].self, from: d) else { throw HubError("\(file.lastPathComponent) on \(HubNames.machine) cannot be read, so nothing was changed.") }
        return a.sorted { $0.made > $1.made }
    }
    /// The proposals as they stand, with an approval that could not be recorded yet shown as what it came to.
    public func shown() -> [PlanProposal] {
        var a = all()
        if let n = pending(), let i = a.firstIndex(where: { $0.id == n.id && $0.state == .waiting }) { a[i].settle(verdict(n), at: n.at) }
        return a
    }
    private func save(_ all: [PlanProposal], in dir: Int32) throws { try staged(all, in: dir).place() }
    /// The proposals written out in full under a temporary name, so only a rename is left to do.
    private struct Staged {
        let new: NewFile, store: ProposalStore, was: String
        /// A helper that does not wait for this one may have written meanwhile. Its change is not written over.
        func place() throws {
            guard store.sum() == was else { throw HubError("another helper changed the proposals at the same moment") }
            try new.place(as: store.file.lastPathComponent)
        }
    }
    private func staged(_ all: [PlanProposal], in dir: Int32) throws -> Staged {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        let d = try NewFile(in: dir), t = try e.encode(all), was = sum(); try d.write(t)
        // Both checksums are noted before the rename, so a helper stopped on either side of it is not taken for an older one.
        try write(Format(helper: HelperVersion.current, known: [was, Checksum.of(t)], mixed: mixed() ? true : nil), in: dir)
        return Staged(new: d, store: self, was: was)
    }

    // MARK: Which helper wrote last

    /// Kept beside the proposals from 0.5.4 on. Older helpers do not know it, so a proposals file it does not describe was
    /// written by one of them, or by hand.
    struct Format: Codable { var format = HelperVersion.format; var helper: String?; var known: [String]?; var mixed: Bool? }
    static let format = ".format-version"
    private func sum() -> String { (try? Checksum.of(file: file)) ?? "none" }
    private func written() throws -> Format? {
        let u = folder.appending(path: Self.format)
        guard FileManager.default.fileExists(atPath: u.path) else { return nil }
        guard let d = try? Data(contentsOf: u) else { throw HubError("proposals/\(Self.format) on \(HubNames.machine) cannot be read, so nothing was changed.") }
        let f: Format
        if let n = Int(String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) { f = Format(format: n) }
        else if let j = try? JSONDecoder().decode(Format.self, from: d) { f = j }
        else { throw HubError("proposals/\(Self.format) on \(HubNames.machine) is not one this helper knows, so nothing was changed. Update hubvessactl there.") }
        guard f.format <= HelperVersion.format else {
            throw HubError("The proposals on \(HubNames.machine) were saved by a newer helper\(f.helper.map { ", \($0)" } ?? "") (format \(f.format)). This is \(HelperVersion.current), which knows format \(HelperVersion.format), so nothing was changed. Update hubvessactl there.")
        }
        return f
    }
    private func write(_ f: Format, in dir: Int32) throws { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; let d = try NewFile(in: dir); try d.write(try e.encode(f)); try d.place(as: Self.format) }
    private func mixed() -> Bool { guard let f = try? written() else { return false }; return f.mixed == true || f.known.map { !$0.contains(sum()) } ?? false }
    private static var mixedText: String { "The proposals on \(HubNames.machine) were changed by an older hubvessactl, or by hand, since helper \(HelperVersion.current) or later last saved them. Older helpers do not wait for this one, so use only one version." }

    // MARK: One helper at a time, and finishing or clearing up what a stopped one left

    /// Runs with proposals/ open and locked, after clearing up. Another helper that is still writing is waited for.
    private func locked<T>(_ f: (Int32) throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let dir = try SafeFiles.folder(base, [folder.lastPathComponent]); defer { close(dir) }
        _ = try written()
        // macOS can answer "no such file" when several helpers create the lock in the same instant, so that is tried again.
        var l: Int32 = -1, tries = 0
        repeat { l = openat(dir, ".lock", O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600); tries += 1 } while l < 0 && errno == ENOENT && tries < 100
        guard l >= 0 else { throw SystemError() }; defer { close(l) }
        tries = 0
        while flock(l, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK || errno == EINTR else { throw SystemError() }
            tries += 1; guard tries < 200 else { throw HubError("Another change to the proposals is still being written. Try again in a moment.") }
            usleep(25_000)
        }
        _ = try written()
        settle(dir); sweep(dir)
        return try f(dir)
    }
    /// The same, for a change: refused while an earlier approval is unfinished, and once after another version wrote.
    private func changing<T>(_ f: (Int32) throws -> T) throws -> T {
        try locked { dir in
            try HubCard.mayChange(base)
            _ = try load()
            if let n = pending() { throw HubError(unfinished(n)) }
            if mixed() {
                // Said once. The next try goes on from the proposals as they are now.
                try? write(Format(helper: HelperVersion.current, known: [sum()]), in: dir)
                throw HubError(Self.mixedText + " Nothing was changed. Look the proposals over, then try again.")
            }
            return try f(dir)
        }
    }
    /// Finishes or clears up what a helper that was stopped part way left behind. The helper calls this whenever it starts.
    public func recover() {
        if FileManager.default.fileExists(atPath: folder.path), (try? locked { _ in }) != nil { return }
        do { _ = try written() } catch { return }   // Written by a newer helper, which clears up after itself.
        // Without the lock, a temporary file that is in use is still protected by its own lock.
        sweep(nil)
    }
    private static let watched = [["roadmap"], ["plans", "daily"]]
    private func sweep(_ proposals: Int32?) {
        if let proposals { SafeFiles.sweep(proposals, empty: true) }
        for parts in Self.watched { if let d = try? SafeFiles.folder(hub.root, parts) { SafeFiles.sweep(d); close(d) } }
    }
    /// What someone should know about: another version's changes, an unfinished approval, and files kept under a temporary name.
    public func notices() -> [String] {
        var out: [String] = []
        do { _ = try written(); _ = try load() } catch { out.append(error.localizedDescription) }
        if mixed() { out.append(Self.mixedText) }
        if let n = pending() { out.append(unfinished(n)) }
        for parts in Self.watched { if let d = try? SafeFiles.folder(hub.root, parts) {
            for t in SafeFiles.temps(d) {
                let f = openat(d, t, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC); defer { if f >= 0 { close(f) } }
                var s = stat(); if f >= 0, fstat(f, &s) == 0, SafeFiles.tagged(f, t, s) { continue }
                out.append("hub/\(parts.joined(separator: "/"))/\(t) was not made by this helper, so it was kept. Look at it, then move or remove it.")
            }
            close(d)
        } }
        return out
    }

    /// Kept only while an approval is being written: what the file will be once it is, and which files are changing places.
    /// It is first written before the temporary file is made (`temp` alone), and again when the exchange is next (`new` and `old`).
    struct Approving: Codable { var id: String, path: String, base: String, after: String, at: Double, temp: String? = nil, new: Known? = nil, old: Known? = nil
        var name: String { (path as NSString).lastPathComponent }
        var parts: [String] { path.split(separator: "/").dropLast().map(String.init) }
    }
    /// A file as it was when the exchange was next. The folder's disk is the same, so its number, which a restart may change, is left out.
    struct Known: Codable { let inode: UInt64, size: Int64, sec: Int, nsec: Int
        init(_ m: FileMark) { inode = m.inode; size = m.size; sec = m.sec; nsec = m.nsec }
        func fits(_ s: stat) -> Bool { let m = FileMark(s); return m.inode == inode && m.size == size && m.sec == sec && m.nsec == nsec }
    }
    static let note = ".hubvessa-approving.json"
    func write(_ a: Approving, in dir: Int32) throws { let d = try NewFile(in: dir); try d.write(try JSONEncoder().encode(a)); try d.place(as: Self.note) }
    private func pending() -> Approving? { (try? Data(contentsOf: folder.appending(path: Self.note))).flatMap { try? JSONDecoder().decode(Approving.self, from: $0) } }

    /// What an approval that did not finish came to, read from the files themselves.
    enum Verdict { case waiting, written, conflict
        /// Another file was exchanged by mistake and is under the temporary name. `ours` is in its place.
        case misplaced(ours: FileMark)
        case unknown }
    private func verdict(_ n: Approving) -> Verdict {
        guard PlanEdits.allowed(n.path) else { return .waiting }
        if n.temp != nil, n.new == nil { return .waiting }   // Stopped before the exchange was next.
        let d: Int32
        do { d = try SafeFiles.folder(hub.root, n.parts) } catch { return [ENOENT, ENOTDIR, ELOOP].contains((error as? SystemError)?.code) ? .conflict : .unknown }
        defer { close(d) }
        let t = SafeFiles.sum(d, n.name), h = n.temp.flatMap { SafeFiles.facts(d, $0) }
        if let t, let h, let new = n.new, let old = n.old, new.inode == t.facts.st_ino && t.sha == n.after || old.fits(t.facts), !new.fits(h), !old.fits(h) { return .misplaced(ours: FileMark(t.facts)) }
        if t?.sha == n.base { return .waiting }
        if t?.sha == n.after { return .written }
        // The file is neither. If the new text is still under the temporary name, it was never put in place.
        if let h, let new = n.new, new.fits(h) { return .waiting }
        return .conflict
    }
    private func unfinished(_ n: Approving) -> String {
        if case .conflict = verdict(n) { return PlanProposal.conflict(n.name) + " This is recorded as soon as the proposals can be saved. Nothing more was written." }
        return "The approval for \(n.name) is not finished, because the proposals or its folder cannot be written\(n.temp.map { " (see \($0) there)" } ?? ""). Nothing more was changed. Once they can be written, the next try finishes it."
    }
    /// Finishes an approval that was stopped or could not be saved. If its file was written, the proposal is marked approved. If the file
    /// was not written, it stays waiting. If something else has written the file since, that is kept and the proposal is closed.
    /// The note stays until this has worked, so a later run can try again.
    private func settle(_ dir: Int32) {
        guard SafeFiles.facts(dir, Self.note) != nil else { return }
        guard let n = pending() else { unlinkat(dir, Self.note, 0); return }
        guard var a = try? load() else { return }
        if let i = a.firstIndex(where: { $0.id == n.id && $0.state == .waiting }) {
            var v = verdict(n), tries = 0
            while case .misplaced(let ours) = v {
                tries += 1
                guard tries < 4, let temp = n.temp, let d = try? SafeFiles.folder(hub.root, n.parts) else { return }; defer { close(d) }
                guard SafeFiles.putBack(d, temp, n.name, ours) else { return }
                _ = fsync(d); v = verdict(n)
            }
            if case .unknown = v { return }
            if a[i].settle(v, at: n.at) { guard (try? save(a, in: dir)) != nil else { return } }
        }
        clear(n); unlinkat(dir, Self.note, 0)
    }
    /// Removes the new file or the old one from the temporary name, and only if it is exactly the one that was noted.
    private func clear(_ n: Approving) {
        guard PlanEdits.allowed(n.path), let temp = n.temp, SafeFiles.isTemp(temp), let d = try? SafeFiles.folder(hub.root, n.parts) else { return }; defer { close(d) }
        let sha = SafeFiles.sum(d, temp)?.sha
        SafeFiles.clear(d, temp) { f, s in
            // Before the exchange was next, nothing else can be here. A file without its tag yet is still empty.
            guard let new = n.new, let old = n.old else { return s.st_size == 0 || SafeFiles.tagged(f, temp, s) }
            return new.fits(s) && sha == n.after || old.fits(s) && sha == n.base
        }
        let f = openat(d, n.name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC); guard f >= 0 else { return }; defer { close(f) }
        var s = stat(); if fstat(f, &s) == 0, s.st_ino == n.new?.inode { SafeFiles.unstamp(f) }
    }

    /// The text and SHA-256 of a file that may be proposed for.
    public func read(_ path: String) throws -> (text: String, sha: String) {
        try checkReal(path)
        let look = try hub.look(path)
        guard let t = look.text, !look.cut else { throw HubError("\(look.file.name) is too large or not plain text.") }
        return (t, look.file.sha256 ?? Checksum.of(Data(t.utf8)))
    }
    /// The name must be a roadmap or a daily plan, and the file it really leads to, after every symlink is resolved,
    /// must be that same file inside hub/roadmap or hub/plans/daily. A link to rules, skills or anything else is refused,
    /// and so is a file with a second name (a hard link), because that other name may be a rule or a skill.
    @discardableResult public func checkReal(_ path: String) throws -> FileMark {
        let no = HubError("Only the roadmap and the daily plans can be proposed for. Rules, skills and history stay read-only.")
        guard PlanEdits.allowed(path) else { throw no }
        let named = hub.root.appending(path: path)
        var st = stat()
        guard lstat(named.path, &st) == 0 else { throw HubError("\((path as NSString).lastPathComponent) is not on \(HubNames.machine).") }
        guard st.st_mode & S_IFMT == S_IFREG else { throw HubError("\((path as NSString).lastPathComponent) is a link or not a plain file, so it cannot be proposed for.") }
        guard st.st_nlink == 1 else { throw HubError("\((path as NSString).lastPathComponent) is a hard link: the same file has another name, so it cannot be proposed for.") }
        func real(_ u: URL) -> String? { realpath(u.path, nil).map { p in defer { free(p) }; return String(cString: p) } }
        guard let r = real(named), let root = real(hub.root) else { throw no }
        guard r == root + "/" + path else { throw HubError("\((path as NSString).lastPathComponent) leads outside the roadmap and the daily plans, so it cannot be proposed for.") }
        let parts = path.split(separator: "/").map(String.init)
        guard PlanEdits.allowed(parts.joined(separator: "/")) else { throw no }
        return FileMark(st)
    }

    /// Swaps in the new text all at once. It is written to a new file in the same folder and exchanged with the old one only
    /// when it is complete, so a write that fails leaves the old file as it was. The old file is kept until `commit` has
    /// succeeded; if it does not, the old file itself is put back. `ready` is told which two files are next to change places, and
    /// `undone` that they did not. The other closures are for the tests.
    ///
    /// On a disk that cannot exchange two files in one step (anything but APFS) the approval is refused. A plain rename would work
    /// there, but it would silently destroy an edit saved in the last instant, with nothing left to put back.
    func replace(_ path: String, with new: Data, base: String, temp: String = SafeFiles.temp(), beforeOpen: () throws -> Void = {}, beforeSwap: () throws -> Void = {}, inWindow: () throws -> Void = {}, swap: SafeFiles.Swap = SafeFiles.swap,
                 ready: (FileMark, FileMark) throws -> Void = { _, _ in }, undone: () -> Void = {}, commit: () throws -> Void = {}) throws {
        let name = (path as NSString).lastPathComponent, parts = path.split(separator: "/").dropLast().map(String.init)
        let moved = HubError("\(name) was not written: it was replaced or linked while it was being approved.")
        func trying<T>(_ f: () throws -> T) throws -> T {
            do { return try f() } catch let e as SystemError { throw HubError("\(name) was not written and is unchanged: \(e.localizedDescription).") } catch is FileMoved { throw moved }
            catch is NoExchange { throw HubError("\(name) was not written and is unchanged: the disk the hub is on cannot exchange two files in one step, so an edit saved at the same moment could be lost. Keep the hub on an APFS disk.") }
        }
        // Everything below is relative to this one folder, and only counts if the file in it is the one that was checked.
        let checked = try checkReal(path)
        try beforeOpen()
        let dir = try trying { try SafeFiles.folder(hub.root, parts) }; defer { close(dir) }
        guard (try? hub.root.appending(path: parts.joined(separator: "/")).resourceValues(forKeys: [.volumeSupportsSwapRenamingKey]))?.volumeSupportsSwapRenaming != false else { return try trying { throw NoExchange() } }
        // Opened for writing only so a write-protected file stays protected; nothing is written through it.
        let old = openat(dir, name, O_RDWR | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard old >= 0 else { return try trying { throw SystemError() } }; defer { close(old) }
        var s = stat()
        guard fstat(old, &s) == 0, FileMark(s) == checked, s.st_nlink == 1, s.st_mode & S_IFMT == S_IFREG else { throw moved }
        guard Checksum.of(try FileHandle(fileDescriptor: old, closeOnDealloc: false).readToEnd() ?? Data()) == base else { throw HubError("Not written: \(name) changed after this proposal was made. Propose it again.") }

        let draft = try trying { try NewFile(in: dir, temp: temp) }; defer { draft.discard(or: checked) }
        var back = true; defer { if back { undone() } }   // Before the new file is removed.
        let mine = try trying {
            try draft.write(new)
            SafeFiles.copyAttributes(old, draft.fd)
            guard fchmod(draft.fd, s.st_mode & 0o7777) == 0, fsync(draft.fd) == 0 else { throw SystemError() }
            return try draft.mark()
        }
        try ready(mine, checked)
        try beforeSwap()
        // Checked a last time: the path, walked again, must lead to this same folder and this same single file.
        try trying {
            let again = try SafeFiles.folder(hub.root, parts); defer { close(again) }
            var a = stat(), d = stat()
            guard fstat(again, &a) == 0, fstat(dir, &d) == 0, a.st_dev == d.st_dev, a.st_ino == d.st_ino, try checkReal(path) == checked else { throw FileMoved() }
            do { try SafeFiles.exchange(dir, temp, mine, name, checked, inWindow: inWindow, swap: swap) } catch is FileStuck {
                back = false
                throw HubError("\(name) was replaced while it was being approved, and the other file could not be put back yet. It is kept as \(temp) in the same folder, and the next run puts it back.")
            }
        }
        back = false; SafeFiles.unstamp(draft.fd); _ = fsync(dir)
        do { try commit() } catch {
            let why = error.localizedDescription
            do { try SafeFiles.exchange(dir, temp, checked, name, mine, swap: swap) } catch { throw HubError("\(name) was written, but the approval could not be recorded (\(why)) and the file could not be put back.") }
            _ = fsync(dir)
            throw HubError("\(name) was put back as it was, because the approval could not be recorded: \(why).")
        }
    }

    /// Files that can be proposed for.
    public func targets() -> [HubFile] {
        // Newest roadmap first, as the Roadmap tab lists them.
        let road = ((try? hub.list("roadmap"))?.files ?? []).filter { PlanEdits.allowed($0.path) && (try? checkReal($0.path)) != nil }.sorted { a, b in
            let va = a.name.firstMatch(of: /\d+(?:\.\d+)+/).map { String($0.0) } ?? "", vb = b.name.firstMatch(of: /\d+(?:\.\d+)+/).map { String($0.0) } ?? ""
            return va.compare(vb, options: .numeric) == .orderedDescending
        }
        let plans = ((try? hub.list("plans/daily"))?.files ?? []).filter { PlanEdits.allowed($0.path) && (try? checkReal($0.path)) != nil }.suffix(14).reversed()
        return road + plans
    }

    /// Records a proposal. Nothing in the hub changes.
    @discardableResult public func propose(path: String, kind: EditKind, before: String, after: String, why: String, from: String, at: Double = Date().timeIntervalSince1970) throws -> PlanProposal {
        try changing { dir in
            let (text, sha) = try read(path)
            var p = PlanProposal(path: path, kind: kind, before: before, after: after, why: why, from: from, made: at, base: sha)
            _ = try PlanEdits.apply(p, to: text)
            p.outcome = nil
            var a = all(); a.append(p); try save(a, in: dir)
            return p
        }
    }
    /// the owner rejects: the proposal is marked, and the roadmap and plans stay as they are.
    @discardableResult public func reject(_ id: String, at: Double = Date().timeIntervalSince1970) throws -> PlanProposal {
        try changing { dir in
            var a = all(); let i = try waiting(id, in: a)
            a[i].state = .rejected; a[i].decided = at; a[i].outcome = "Rejected. Nothing was written."
            try save(a, in: dir); return a[i]
        }
    }
    private func waiting(_ id: String, in a: [PlanProposal]) throws -> Int {
        guard let i = a.firstIndex(where: { $0.id == id }) else { throw HubError("That proposal is not there.") }
        if a[i].state == .rejected, let o = a[i].outcome, o == PlanProposal.conflict(a[i].file) { throw HubError(o) }
        guard a[i].state == .waiting else { throw HubError("That proposal was already \(a[i].state.word).") }
        return i
    }
    /// the owner approves: only now is the file written, and only if it is unchanged since the proposal was made.
    @discardableResult public func approve(_ id: String, at: Double = Date().timeIntervalSince1970) throws -> PlanProposal { try approving(id, at: at) }
    /// The file and the proposal's new state are both written out in full first, so a full disk or a protected folder is found
    /// before anything changes. Then the file is swapped in and the state renamed into place; if that rename fails, the file is
    /// put back. `beforeStatus` is for the tests: it runs when the file has been written and the state has not. So is `swap`.
    @discardableResult func approving(_ id: String, at: Double, beforeStatus: () throws -> Void = {}, swap: SafeFiles.Swap = SafeFiles.swap) throws -> PlanProposal {
        try changing { dir in
            var a = all(); let i = try waiting(id, in: a), p = a[i]
            let (text, sha) = try read(p.path)
            guard sha == p.base else {
                a[i].outcome = "Not written: \(p.file) changed after this proposal was made. Propose it again."
                try save(a, in: dir); throw HubError(a[i].outcome!)
            }
            let next = Data(try PlanEdits.apply(p, to: text).utf8), temp = SafeFiles.temp()
            a[i].approve(at: at)
            var n = Approving(id: p.id, path: p.path, base: p.base, after: Checksum.of(next), at: at, temp: temp)
            func recording<T>(_ f: () throws -> T) throws -> T { do { return try f() } catch { throw HubError("\(p.file) was not written and is unchanged, because the approval could not be recorded: \(error.localizedDescription).") } }
            let status = try recording { let s = try staged(a, in: dir); try write(n, in: dir); return s }
            do {
                try replace(p.path, with: next, base: p.base, temp: temp, swap: swap, ready: { new, old in n.new = Known(new); n.old = Known(old); try recording { try write(n, in: dir) } },
                            undone: { unlinkat(dir, Self.note, 0) }, commit: { try beforeStatus(); try status.place() })
            } catch {
                // Normally this only removes the note. If the file could not be put back, it records what the approval came to instead.
                settle(dir)
                if let m = pending(), case .conflict = verdict(m) { throw HubError(unfinished(m)) }
                if let done = all().first(where: { $0.id == id }), done.state != .waiting { if done.state == .approved { return done }; throw HubError(done.outcome ?? error.localizedDescription) }
                throw error
            }
            unlinkat(dir, Self.note, 0)
            return a[i]
        }
    }
}
extension PlanProposal {
    mutating func approve(at: Double) { state = .approved; decided = at; outcome = "Approved. \(file) was written." }
    static func conflict(_ file: String) -> String { "Not approved cleanly: \(file) was also edited by another process while saving approval state. Your external edit was kept; review \(file) before proposing again." }
    /// Returns true when the proposal is closed by it.
    @discardableResult mutating func settle(_ v: ProposalStore.Verdict, at: Double) -> Bool {
        switch v {
        case .written: approve(at: at); return true
        case .conflict: state = .rejected; decided = at; outcome = Self.conflict(file); return true
        case .waiting, .misplaced, .unknown: return false
        }
    }
}
