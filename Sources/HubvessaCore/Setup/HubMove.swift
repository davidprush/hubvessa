// One end of a move: what the helper does on the old hub and on the new one. The app carries the files between them.
import Foundation

public struct MoveFile: Codable, Equatable, Sendable { public var path: String, size: Int, sha256: String, changed: Double }
/// Counted in the store on both ends, so a move is compared by what is in it and not only by its bytes.
public struct MoveCounts: Codable, Equatable, Sendable { public var messages = 0, attachments = 0, reactions = 0, read = 0, replied = 0, rev = 0; public init() {} }
public struct MovePlan: Codable, Equatable, Sendable {
    public var id: String, card: HubCard, files: [MoveFile], folders: [String], counts: MoveCounts, leftOut: [String], made: Double
    public var bytes: Int { files.reduce(0) { $0 + $1.size } }
    /// One SHA-256 over the whole list.
    public var seal: String { Checksum.of(Data(files.sorted { $0.path < $1.path }.map { "\($0.sha256)  \($0.path)\n" }.joined().utf8)) }
}
public struct HubState: Codable, Equatable, Sendable { public var card: HubCard?; public var counts: MoveCounts; public var helper: String; public var free: Int; public var folders: [String]; public var isLive: Bool { card?.state == .live } }
public struct HubAsk: Codable, Sendable {
    public enum Step: String, Codable, Sendable, CaseIterable { case state, begin, renew, piece, prepare, put, compare, hold, activate, retire, resume, discard, prove }
    public var step: Step, id = "", path: String?, offset: Int?, length: Int?, data: Data?, plan: MovePlan?, days: Int?, to: String?, names: [String]?, above: Int?
    public init(_ s: Step, _ id: String = "") { step = s; self.id = id }
}
public struct HubAnswer: Codable, Sendable { public var state: HubState?, plan: MovePlan?, counts: MoveCounts?, have: [String]?, data: Data?, sum: String?, missing: [String]?; public init() {} }

public struct HubMoveDesk: Sendable {
    public let base: URL
    var now: @Sendable () -> Double = { Date().timeIntervalSince1970 }
    public init(_ base: URL) { self.base = base }
    /// What belongs to a hub and goes with it. Everything else in the folder, such as builds and logs, stays where it is.
    static let tops = ["store", "hub", "bots", "proposals", "telemetry", "carried", "sources.json", "wake.json", "access.json"]
    static let pause = 300.0
    private var fm: FileManager { .default }
    private func work(_ id: String) -> URL { base.appending(path: ".moves/\(id)") }
    private func staged(_ id: String) -> URL { base.appending(path: ".staged/\(id)") }

    public func answer(_ q: HubAsk) throws -> HubAnswer {
        var r = HubAnswer()
        if q.step != .state, q.step != .prove { guard UUID(uuidString: q.id) != nil else { throw HubError("The move has no valid number.") } }
        switch q.step {
        case .state: r.state = try state()
        case .prove: r.sum = try prove()
        case .begin: r.plan = try locked { try begin(q.id, q.names ?? []) }
        case .renew: try locked { try renew(q.id) }
        case .piece: r.data = try piece(q.id, q.path ?? "", q.offset ?? 0, q.length ?? 1 << 19)
        case .prepare: guard let p = q.plan, p.id == q.id else { throw HubError("The list of files is missing.") }; r.have = try locked { try prepare(p) }
        case .put: try put(q.id, q.path ?? "", q.offset ?? 0, q.data ?? Data())
        case .compare: let c = try compare(q.id); r.counts = c.counts; r.sum = c.sum
        case .hold: try locked { try hold(q.id) }
        case .activate: r.missing = try locked { try activate(q.id, named: q.to) }; r.state = try state()
        case .retire: try locked { try retire(q.id, to: q.to, days: q.days ?? 14) }; r.state = try state()
        case .resume: try locked { try resume(q.id, above: q.above ?? 0) }; r.state = try state()
        case .discard: try locked { try putBack(q.id); try? fm.removeItem(at: staged(q.id)); try? fm.removeItem(at: plan(q.id)); try? fm.removeItem(at: work(q.id)) }
        }
        return r
    }
    /// One step of a move at a time on each Mac.
    private func locked<T>(_ f: () throws -> T) throws -> T {
        let d = open(base.appending(path: ".hub-lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600); guard d >= 0 else { throw HubError("\(base.path) can't be written to.") }
        defer { close(d) }; guard flock(d, LOCK_EX) == 0 else { throw HubError("The hub is busy.") }; return try f()
    }
    private func db(_ readOnly: Bool = true) throws -> SQL { try SQL(base.appending(path: "store/messages.sqlite").path, readOnly: readOnly) }
    static func counts(_ q: SQL) throws -> MoveCounts {
        func n(_ s: String) throws -> Int { try q.query(s) { $0.int(0) }.first ?? 0 }
        let has = Set(try q.query("SELECT name FROM sqlite_master WHERE type='table'") { $0.text(0) }); var c = MoveCounts(); guard has.contains("messages") else { return c }
        c.messages = try n("SELECT COUNT(*) FROM messages"); c.attachments = try n("SELECT COUNT(*) FROM attachments WHERE message IS NOT NULL"); if has.contains("reactions") { c.reactions = try n("SELECT COUNT(*) FROM reactions") }
        c.read = try n("SELECT COUNT(*) FROM messages WHERE read IS NOT NULL"); c.replied = try n("SELECT COUNT(*) FROM messages WHERE replied IS NOT NULL"); c.rev = try n("SELECT value FROM meta WHERE key='rev'"); return c
    }
    public func state() throws -> HubState {
        let there = fm.fileExists(atPath: base.appending(path: "store/messages.sqlite").path), free = (try? base.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage).flatMap { $0 }.map(Int.init) ?? 0
        return HubState(card: HubCard.read(base), counts: there ? try Self.counts(db()) : MoveCounts(), helper: HelperVersion.current, free: free, folders: HubFolder(base).sources.folders.map(\.name))
    }

    // MARK: The old hub

    private func begin(_ id: String, _ names: [String]) throws -> MovePlan {
        guard var c = HubCard.read(base) else { throw HubError("This hub has no hub.json yet. Run hubvessactl setup first.") }
        if let p = c.pause, p.move == id { c.pause = nil }; if let no = c.refusal(at: now()) { throw HubError(no) }
        c.pause = .init(move: id, until: now() + Self.pause); try c.write(base)
        do {
            // A message that was being stored when the pause began is finished first, so it is in the copy.
            let q = try db(false); try q.run("BEGIN IMMEDIATE"); try q.run("COMMIT")
            let w = work(id); try? fm.removeItem(at: w); try fm.createDirectory(at: w, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let copy = w.appending(path: "messages.sqlite"); try q.run("VACUUM INTO ?", [.text(copy.path)]); try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy.path)
            var plain = c; plain.pause = nil
            let l = try listing(id, names), p = MovePlan(id: id, card: plain, files: l.files, folders: l.folders, counts: try Self.counts(SQL(copy.path, readOnly: true)), leftOut: l.left, made: now())
            try JSONEncoder().encode(p).write(to: w.appending(path: "plan.json"), options: .atomic); return p
        } catch { try? resume(id, above: 0); throw error }
    }
    /// Every ordinary file of the hub with its SHA-256. The store is read from the copy made for this move.
    private func listing(_ id: String, _ names: [String]) throws -> (files: [MoveFile], folders: [String], left: [String]) {
        var files: [MoveFile] = [], folders: [String] = [], left: [String] = []
        func add(_ u: URL, _ path: String) throws { let a = try fm.attributesOfItem(atPath: u.path); files.append(MoveFile(path: path, size: a[.size] as? Int ?? 0, sha256: try Checksum.of(file: u), changed: (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)) }
        func walk(_ u: URL, _ path: String, secret: Bool) throws {
            for n in try fm.contentsOfDirectory(atPath: u.path).sorted() where n != ".DS_Store" {
                let f = u.appending(path: n), p = path + "/" + n; var s = stat(); guard lstat(f.path, &s) == 0 else { continue }
                if path == "store", n != "attachments" { continue }
                if !secret, HubFolder.isPrivate(n) { left.append("\(p): it looks like a key or a hidden file"); continue }
                switch s.st_mode & S_IFMT { case S_IFDIR: folders.append(p); try walk(f, p, secret: secret); case S_IFREG: try add(f, p); default: left.append("\(p): it is a link, not a file") }
            }
        }
        try add(work(id).appending(path: "messages.sqlite"), "store/messages.sqlite")
        for t in Self.tops { let u = base.appending(path: t); var dir: ObjCBool = false; guard fm.fileExists(atPath: u.path, isDirectory: &dir) else { continue }; if dir.boolValue { folders.append(t); try walk(u, t, secret: true) } else { try add(u, t) } }
        let known = HubFolder(base).sources.folders
        for n in names { guard let f = known.first(where: { $0.name == n }), Self.isPath(n), !n.contains("/") else { throw HubError("There is no project folder called \(n).") }; let u = Sources.url(f.path); if u.path.hasPrefix(base.appending(path: "carried").path + "/") { continue }; folders += ["carried", "carried/\(n)"]; try walk(u, "carried/\(n)", secret: false) }
        return (files, Array(Set(folders)).sorted(), left)
    }
    private func held(_ id: String) throws -> HubCard { guard let c = HubCard.read(base), c.pause?.move == id else { throw HubError("This move is not under way on this Mac any more. Start it again.") }; return c }
    private func renew(_ id: String) throws { var c = try held(id); guard let u = c.pause?.until else { return }; guard now() < u else { throw HubError("The pause for this move ran out, so new messages may have come in. Start it again.") }; c.pause?.until = now() + Self.pause; try c.write(base) }
    private func piece(_ id: String, _ path: String, _ offset: Int, _ length: Int) throws -> Data {
        _ = try held(id); guard Self.isPath(path) else { throw HubError("That is not part of the hub.") }
        var u = path == "store/messages.sqlite" ? work(id).appending(path: "messages.sqlite") : base.appending(path: path)
        if path.hasPrefix("carried/"), !fm.fileExists(atPath: u.path) { let p = path.split(separator: "/", maxSplits: 2).map(String.init); guard p.count == 3, let f = HubFolder(base).sources.folders.first(where: { $0.name == p[1] }) else { throw HubError("That is not part of the hub.") }; u = Sources.url(f.path).appending(path: p[2]) }
        guard let h = try? FileHandle(forReadingFrom: u) else { throw HubError("\(path) can't be read.") }; defer { try? h.close() }
        try h.seek(toOffset: UInt64(max(0, offset))); return try h.read(upToCount: min(max(1, length), 1 << 20)) ?? Data()
    }
    /// The last look before the switch: nothing may have changed since the copy. From here the pause has no end.
    private func hold(_ id: String) throws {
        var c = try held(id); if c.pause?.until == nil { return }
        guard let p = (try? Data(contentsOf: work(id).appending(path: "plan.json"))).flatMap({ try? JSONDecoder().decode(MovePlan.self, from: $0) }) else { throw HubError("The list of this move is missing. Start it again.") }
        try renew(id); let carried = Set(p.files.compactMap { f in f.path.hasPrefix("carried/") ? f.path.split(separator: "/").dropFirst().first.map(String.init) : nil })
        // Readings of this Mac go on by themselves and are not the hub's own work.
        func own(_ f: [MoveFile]) -> [MoveFile] { f.filter { !$0.path.hasPrefix("telemetry/") }.sorted { $0.path < $1.path } }
        let known = Set(HubFolder(base).sources.folders.map(\.name)), l = try listing(id, carried.filter(known.contains).sorted()); guard own(l.files) == own(p.files), try Self.counts(db()) == p.counts else { throw HubError("Something on the old hub changed during the copy. Nothing was switched. Start the move again.") }
        c = try held(id); c.pause = .init(move: id, until: nil); try c.write(base)
    }
    /// The old hub becomes a read-only copy. SQLite itself refuses changes from here on, also from an older helper.
    private func retire(_ id: String, to: String?, days: Int) throws {
        guard var c = HubCard.read(base) else { throw HubError("This Mac has no hub.") }
        guard (1...365).contains(days) else { throw HubError("Keep the old hub for 1 to 365 days.") }
        if c.state == .retired { return }; guard c.pause == nil || c.pause?.move == id else { throw HubError("Another move is under way.") }
        c.state = .retired; c.pause = .init(move: id, until: nil); c.movedTo = to; c.keepUntil = now() + Double(days) * 86_400; try c.write(base)
        let q = try db(false); for (n, s) in try Self.locks(q) { try q.run("CREATE TRIGGER IF NOT EXISTS \(n) \(s) BEGIN SELECT RAISE(ABORT,'This hub has moved. This copy is read-only'); END") }
    }
    private static func locks(_ q: SQL) throws -> [(String, String)] {
        try q.query("SELECT name FROM sqlite_master WHERE type='table' AND name IN ('messages','attachments','reactions','extras','activity','threads','wakes')") { $0.text(0) }.flatMap { t in ["INSERT", "UPDATE", "DELETE"].map { ("hub_moved_\(t)_\($0.lowercased())", "BEFORE \($0) ON \(t)") } }
    }
    /// Takes the old hub back into use. Its number goes above the other copy's, so there is never a doubt which one counts.
    private func resume(_ id: String, above: Int) throws {
        guard var c = HubCard.read(base) else { throw HubError("This Mac has no hub.") }
        if c.state == .live, c.pause == nil { return }
        guard c.pause?.move == id else { throw HubError("This hub is part of another move.") }
        if fm.fileExists(atPath: base.appending(path: "store/messages.sqlite").path) { let q = try db(false); for t in try q.query("SELECT name FROM sqlite_master WHERE type='trigger' AND name LIKE 'hub_moved_%'", [], { $0.text(0) }) { try q.run("DROP TRIGGER IF EXISTS \(t)") } }
        c.state = .live; c.pause = nil; c.movedTo = nil; c.keepUntil = nil; if above >= c.generation { c.generation = above + 1 }; try c.write(base); try? fm.removeItem(at: work(id))
    }

    // MARK: The new hub

    static func isPath(_ p: String) -> Bool { let s = p.split(separator: "/", omittingEmptySubsequences: false); return !s.isEmpty && !s.contains { $0.isEmpty || $0 == "." || $0 == ".." } && !p.contains("\0") }
    private static func belongs(_ p: String) -> Bool { isPath(p) && tops.contains(String(p.split(separator: "/")[0])) }
    private func plan(_ id: String) -> URL { base.appending(path: ".staged/\(id).json") }
    private func planned(_ id: String) throws -> MovePlan { guard let p = (try? Data(contentsOf: plan(id))).flatMap({ try? JSONDecoder().decode(MovePlan.self, from: $0) }) else { throw HubError("This Mac has no list for this move. Start it again.") }; return p }
    /// A Mac takes a hub only when it has none, or when it holds the retired copy of this very hub.
    private func mayTake(_ p: MovePlan) throws {
        let s = try state(); guard let c = s.card else { guard s.counts.messages == 0 else { throw HubError("This Mac already has a hub with messages. Nothing was changed.") }; return }
        if c.id == p.card.id { guard c.state != .live else { throw HubError("This Mac already is the hub in use.") }; guard c.generation <= p.card.generation else { throw HubError("The copy on this Mac is newer. Nothing was changed.") } }
        else { guard s.counts.messages == 0 else { throw HubError("This Mac already has another hub with messages. Nothing was changed.") } }
    }
    private func prepare(_ p: MovePlan) throws -> [String] {
        try mayTake(p); guard p.files.allSatisfy({ Self.belongs($0.path) && $0.size >= 0 }), p.folders.allSatisfy(Self.belongs), Set(p.files.map(\.path)).count == p.files.count else { throw HubError("The list of files is not one of a hub.") }
        let free = try state().free, need = p.bytes + (1 << 30); guard free == 0 || free > need else { throw HubError("This Mac needs \(need >> 20) MB free for the hub and has \(free >> 20) MB.") }
        try fm.createDirectory(at: staged(p.id), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); try JSONEncoder().encode(p).write(to: plan(p.id), options: .atomic)
        for f in p.folders { try fm.createDirectory(at: staged(p.id).appending(path: f), withIntermediateDirectories: true) }
        return p.files.filter { f in let u = staged(p.id).appending(path: f.path); return (try? fm.attributesOfItem(atPath: u.path)[.size] as? Int) == f.size && (try? Checksum.of(file: u)) == f.sha256 }.map(\.path)
    }
    private func put(_ id: String, _ path: String, _ offset: Int, _ data: Data) throws {
        guard let f = try planned(id).files.first(where: { $0.path == path }) else { throw HubError("\(path) is not on the list of this move.") }
        let u = staged(id).appending(path: path); if offset == 0 { try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); guard fm.createFile(atPath: u.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw HubError("\(path) could not be written.") } }
        let h = try FileHandle(forWritingTo: u); defer { try? h.close() }; guard try h.seekToEnd() == UInt64(offset), offset + data.count <= f.size else { throw HubError("Part of \(path) went missing on the way.") }
        try h.write(contentsOf: data); guard offset + data.count == f.size else { return }
        try h.synchronize(); guard try Checksum.of(file: u) == f.sha256 else { try? fm.removeItem(at: u); throw HubError("\(path) did not arrive intact: its SHA-256 does not match.") }
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: f.changed)], ofItemAtPath: u.path)
    }
    /// Reads every staged file again from the disk and counts what is in the store.
    private func compare(_ id: String) throws -> (counts: MoveCounts, sum: String) {
        let p = try planned(id), s = staged(id); var there = Set<String>()
        for case let u as URL in fm.enumerator(at: s, includingPropertiesForKeys: [.isRegularFileKey]) ?? .init() where (try? u.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { there.insert(String(u.resolvingSymlinksInPath().path.dropFirst(s.resolvingSymlinksInPath().path.count + 1))) }
        guard there == Set(p.files.map(\.path)) else { throw HubError("The copy does not have the same files: \(there.symmetricDifference(p.files.map(\.path)).sorted().prefix(3).joined(separator: ", ")).") }
        for f in p.files { guard try Checksum.of(file: s.appending(path: f.path)) == f.sha256 else { throw HubError("\(f.path) does not match its SHA-256. Nothing was switched.") } }
        let q = try SQL(s.appending(path: "store/messages.sqlite").path, readOnly: true); guard try q.query("PRAGMA integrity_check", [], { $0.text(0) }) == ["ok"] else { throw HubError("The copied store is damaged. Nothing was switched.") }
        let c = try Self.counts(q); guard c == p.counts else { throw HubError("The copied store does not hold the same messages. Nothing was switched.") }; return (c, p.seal)
    }
    /// Puts the checked copy in place. What was there is kept aside. Asked again after a cut, it goes on where it stopped.
    private func activate(_ id: String, named: String?) throws -> [String] {
        if let c = HubCard.read(base), c.state == .live, !fm.fileExists(atPath: plan(id).path), fm.fileExists(atPath: base.appending(path: "backups/before-move-\(id)").path) { return missing() }
        let p = try planned(id), s = staged(id), aside = base.appending(path: "backups/before-move-\(id)"), mark = base.appending(path: ".staged/\(id).switching")
        if !fm.fileExists(atPath: mark.path) { try mayTake(p); _ = try compare(id); try fm.createDirectory(at: aside, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); try Data().write(to: mark) }
        let coming = Set((p.files.map(\.path) + p.folders).map { String($0.split(separator: "/")[0]) })
        for t in Self.tops + [HubCard.file] {
            let new = s.appending(path: t), here = base.appending(path: t), old = aside.appending(path: t)
            // Without a staged one here, this name was already switched before a cut, unless nothing by it is coming at all.
            guard fm.fileExists(atPath: new.path) || !coming.contains(t) && t != HubCard.file || t == HubCard.file && HubCard.read(base)?.state != .live else { continue }
            if fm.fileExists(atPath: here.path) { try? fm.removeItem(at: old); try fm.moveItem(at: here, to: old) }
            if fm.fileExists(atPath: new.path) { try fm.moveItem(at: new, to: here) }
        }
        // The full shell is not carried along: the owner of the new Mac turns it on there.
        try recreatePaths(p); var c = p.card; if let named, !named.isEmpty { c.machine = named }; c.shell = false; c.generation += 1; c.state = .live; c.pause = nil; c.movedTo = nil; c.keepUntil = nil; try c.write(base)
        for u in [s, plan(id), mark] { try? fm.removeItem(at: u) }; return missing()
    }
    /// Undoes a switch that stopped half way: what had come in goes, and what was there before returns.
    private func putBack(_ id: String) throws {
        let mark = base.appending(path: ".staged/\(id).switching"), aside = base.appending(path: "backups/before-move-\(id)"); guard fm.fileExists(atPath: mark.path), let p = try? planned(id) else { return }
        let coming = Set((p.files.map(\.path) + p.folders).map { String($0.split(separator: "/")[0]) })
        for t in Self.tops + [HubCard.file] {
            let here = base.appending(path: t), old = aside.appending(path: t)
            if coming.contains(t), !fm.fileExists(atPath: staged(id).appending(path: t).path), fm.fileExists(atPath: here.path) { try fm.removeItem(at: here) }
            if fm.fileExists(atPath: old.path), !fm.fileExists(atPath: here.path) { try fm.moveItem(at: old, to: here) }
        }
        try? fm.removeItem(at: aside); try fm.removeItem(at: mark)
    }
    /// Folders that came along are now inside the hub's own folder, so their old paths are replaced.
    private func recreatePaths(_ p: MovePlan) throws {
        let u = base.appending(path: "sources.json"); guard var j = (try? Data(contentsOf: u)).flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any], var f = j["folders"] as? [[String: Any]] else { return }
        let came = Set(p.folders.filter { $0.hasPrefix("carried/") && $0.split(separator: "/").count == 2 }.map { String($0.dropFirst(8)) }); guard !came.isEmpty else { return }
        for i in f.indices { if let n = f[i]["name"] as? String, came.contains(n) { f[i]["path"] = base.appending(path: "carried/\(n)").path } }
        j["folders"] = f; try JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]).write(to: u, options: .atomic)
    }
    /// Places named in sources.json that this Mac does not have.
    private func missing() -> [String] { let s = HubFolder(base).sources; return s.folders.filter { !fm.fileExists(atPath: Sources.url($0.path).path) }.map(\.name) + ([s.jobs].compactMap { $0 } + s.soaks).filter { !fm.fileExists(atPath: Sources.url($0).path) } }

    /// Stores a message and a file in a store of its own, reads both back after opening it again, and takes it away.
    public func prove() throws -> String {
        let f = base.appending(path: ".check-\(UUID().uuidString)"); defer { try? fm.removeItem(at: f) }
        let names = HubNames.current; defer { HubNames.current = names }
        let d = Data((0..<70_000).map { UInt8(truncatingIfNeeded: $0 &* 31) }), s = try MessageStore(f.appending(path: "store")), sum = Checksum.of(d); let id = UUID().uuidString; guard let a = try s.receive(id, name: "check.bin", offset: 0, data: d, sha256: sum) else { throw HubError("The test file was not stored.") }
        let m = try s.add(Message(thread: HubNames.key, from: .owner, name: "Check", body: "Round trip", files: [a])), t = try MessageStore(f.appending(path: "store"))
        guard try t.find(m.id)?.files == [a], try Checksum.of(file: t.path(a)) == sum, try t.unread(for: .bot).count == 1 else { throw HubError("The round trip did not give back what was stored.") }; return sum
    }
    /// Deletes a retired copy once its time is over. Never before, and never by itself.
    public func removeRetired() throws {
        try locked {
            guard let c = HubCard.read(base), c.state == .retired, let u = c.keepUntil else { throw HubError("There is no retired hub on this Mac.") }
            guard now() >= u else { throw HubError("This copy is kept until \(ShellCommands.stamp(u)).") }
            for t in Self.tops + [HubCard.file, ".moves", ".staged"] { let x = base.appending(path: t); if fm.fileExists(atPath: x.path) { try fm.removeItem(at: x) } }
        }
    }
}
