// Copies the library out of HubMachine into a folder that can be read without it. It only asks for things; nothing on HubMachine changes.
import Foundation

public enum Library {
    /// Everything is written beside the target and checked there first, so a stopped or failed export leaves an earlier one as it was.
    public static func export(_ o: LibraryOrder, over hub: any Hub, now: Date = Date(), progress: @escaping @Sendable (LibraryProgress) -> Void = { _ in }) async throws -> LibraryResult {
        guard !o.parts.isEmpty else { throw HubError("Choose at least one part to export.") }
        let fm = FileManager.default, to = o.to.resolvingSymlinksInPath().standardizedFileURL, parent = to.deletingLastPathComponent()
        try mayReplace(to)
        do { try fm.createDirectory(at: parent, withIntermediateDirectories: true) } catch { throw HubError("The folder \(parent.path) can't be used. Choose another. \(error.localizedDescription)") }
        let work = parent.appending(path: ".\(to.lastPathComponent).\(UUID().uuidString).partial")
        do { try fm.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]) } catch { throw HubError("The folder \(parent.path) can't be written to. Choose another. \(error.localizedDescription)") }
        defer { try? fm.removeItem(at: work) }

        var job = Job(hub: hub, work: work, now: now, progress: progress)
        try await job.fill(o.parts)
        progress(LibraryProgress(job.total, job.total, "Checking every file"))
        let check = try LibrarySums.check(work)
        guard check.ok else { throw HubError("The export did not pass its own check, so it was not kept. \(check.line).") }
        try Task.checkCancellation()

        var r = LibraryResult(folder: to.path, at: now.timeIntervalSince1970, messages: job.messages, check: check, leftOut: job.leftOut)
        r.kept = try place(work, at: to, now: now)
        if o.zip {
            progress(LibraryProgress(job.total, job.total, "Making the ZIP"))
            do { let z = try await LibraryArchive.make(of: to, now: now); r.zip = z.file.path; r.zipSize = z.size; r.zipSHA256 = z.sha256 }
            catch { throw HubError("The library was exported and checked at \(to.path), but the ZIP was not made. \(error.localizedDescription)") }
        }
        return r
    }

    // MARK: The target

    static func isExport(_ f: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: f.appending(path: LibrarySums.name).path), let d = try? Data(contentsOf: f.appending(path: LibraryManifest.name)), let m = try? JSONDecoder().decode(LibraryManifest.self, from: d) else { return false }
        return m.app == LibraryManifest.app
    }
    /// An export takes the place of an earlier export or an empty folder, and of nothing else.
    static func mayReplace(_ to: URL) throws {
        var folder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: to.path, isDirectory: &folder) else { return }
        guard folder.boolValue else { throw HubError("\(to.path) is a file. Choose another place for the library.") }
        guard let inside = try? FileManager.default.contentsOfDirectory(atPath: to.path) else { throw HubError("The folder \(to.path) can't be read. Choose another.") }
        guard inside.allSatisfy({ $0 == ".DS_Store" }) || isExport(to) else { throw HubError("The folder \(to.path) holds other files. Choose an empty folder or an earlier export.") }
    }
    static func stamp(_ d: Date) -> String { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"; return f.string(from: d) }
    static func free(_ folder: URL, _ name: String, _ end: String = "") -> URL {
        var u = folder.appending(path: name + end), n = 2
        while FileManager.default.fileExists(atPath: u.path) { u = folder.appending(path: "\(name) \(n)\(end)"); n += 1 }
        return u
    }
    /// Puts the new export in place. An earlier one that was changed since is put aside, never thrown away. Returns where.
    private static func place(_ work: URL, at to: URL, now: Date) throws -> String? {
        let fm = FileManager.default, parent = to.deletingLastPathComponent()
        guard fm.fileExists(atPath: to.path) else { try fm.moveItem(at: work, to: to); return nil }
        try mayReplace(to)
        let was = isExport(to), same = was && (try? LibrarySums.check(to))?.ok == true, old = parent.appending(path: ".\(to.lastPathComponent).\(UUID().uuidString).old")
        try fm.moveItem(at: to, to: old)
        do { try fm.moveItem(at: work, to: to) } catch { try? fm.moveItem(at: old, to: to); throw error }
        guard was, !same else { try? fm.removeItem(at: old); return nil }
        let aside = free(parent, "\(to.lastPathComponent), kept \(stamp(now))")
        try fm.moveItem(at: old, to: aside); return aside.path
    }

    // MARK: Reading HubMachine

    private struct Job {
        let hub: any Hub, work: URL, now: Date, progress: @Sendable (LibraryProgress) -> Void
        var files: [LibraryFile] = [], leftOut: [String] = [], messages = 0, done = 0, total = 0, taken = Set<String>()
        init(hub: any Hub, work: URL, now: Date, progress: @escaping @Sendable (LibraryProgress) -> Void) { self.hub = hub; self.work = work; self.now = now; self.progress = progress }

        mutating func step(_ doing: String) throws { try Task.checkCancellation(); progress(LibraryProgress(done, total, doing)); done += 1 }
        mutating func write(_ d: Data, _ path: String) throws {
            let u = work.appending(path: path)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try d.write(to: u); files.append(LibraryFile(path: path, size: d.count, sha256: Checksum.of(d)))
        }
        /// A path that no other file in the export has, also on disks that take Name and name for the same.
        mutating func path(_ folder: String, _ name: String) -> String {
            let n = FileName.safe(name).replacingOccurrences(of: "\\", with: "-"), e = (n as NSString).pathExtension, b = (n as NSString).deletingPathExtension
            var p = "\(folder)/\(n)", i = 2
            while !taken.insert(p.lowercased()).inserted { p = "\(folder)/\(b) \(i)\(e.isEmpty ? "" : ".\(e)")"; i += 1 }
            return p
        }
        /// Fetches one file with its SHA-256 checked on arrival.
        mutating func fetch(_ a: Attachment, to path: String, from op: Request.Op) async throws {
            let u = work.appending(path: path)
            try await Transfer.fetch(Attachment(id: a.id, name: u.lastPathComponent, size: a.size, sha256: a.sha256), into: u.deletingLastPathComponent(), from: op, over: hub)
            files.append(LibraryFile(path: path, size: a.size, sha256: a.sha256))
        }
        func walk(_ folder: String, depth: Int = 0) async throws -> (files: [HubFile], cut: [String]) {
            guard depth < 12 else { return ([], ["\(folder): too many folders inside each other"]) }
            var q = Request(.list); q.path = folder
            let l: Listing
            // A hub without this folder simply has none of it.
            do { guard let x = try await hub.call(q).listing else { return ([], []) }; l = x } catch is HubError { return ([], []) }
            var out = l.files, cut = l.cut ? ["\(folder): only the first 2000 names"] : []
            for f in l.folders { let r = try await walk(f.path, depth: depth + 1); out += r.files; cut += r.cut }
            return (out, cut)
        }

        mutating func fill(_ parts: Set<LibraryPart>) async throws {
            progress(LibraryProgress(0, 0, "Looking at \(HubNames.machine)"))
            var threads: [(Conversation, [Message])] = []
            if !parts.isDisjoint(with: [.messages, .attachments, .metadata]) {
                for c in try await hub.call(Request(.sync)).snapshot?.threads ?? [] {
                    var q = Request(.sync); q.thread = c.id; q.limit = 1_000_000
                    guard let s = try await hub.call(q).snapshot else { throw HubError("\(HubNames.machine) did not send the conversation \(c.title).") }
                    threads.append((c, s.messages)); messages += s.messages.count
                }
            }
            var hubFiles: [HubFile] = []
            for p in LibraryPart.allCases where parts.contains(p) { for f in p.folders { let w = try await walk(f); hubFiles += w.files; leftOut += w.cut } }
            let attached = parts.contains(.attachments) ? threads.flatMap { $0.1.flatMap(\.files) } : []
            total = hubFiles.count + attached.count + (parts.contains(.messages) ? threads.count : 0) + (parts.contains(.metadata) ? 2 : 0)

            var placed: [String: String] = [:]
            for a in attached {
                try step(a.name)
                let p = path("attachments", "\(a.id.prefix(8).lowercased())-\(a.name)")
                do { try await fetch(a, to: p, from: .get); placed[a.id] = p } catch let e as HubError { leftOut.append("\(a.name): \(e.text)") }
            }
            if parts.contains(.messages) {
                let pages = LibraryPages(now: now)
                for (c, m) in threads { try step(c.title); try write(Data(pages.thread(c, m, files: placed).utf8), path("messages", "\(c.id).md")) }
            }
            if parts.contains(.metadata) {
                try step("messages.json"); let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                try write(e.encode(threads.flatMap(\.1)), path("messages", "messages.json"))
                try step("messages.sqlite")
                do {
                    guard let a = try await hub.call(Request(.library)).attachment else { throw HubError("\(HubNames.machine) did not make a copy.") }
                    try await fetch(a, to: path("messages", "messages.sqlite"), from: .library)
                } catch let e as HubError { leftOut.append("messages.sqlite: \(e.text)") }
            }
            for f in hubFiles {
                try step(f.name)
                do { try await fetch(f) } catch let e as HubError { leftOut.append("\(f.path): \(e.text)") }
            }
            try finish(parts, threads.map { LibraryManifest.Thread(id: $0.0.id, title: $0.0.title, messages: $0.1.count) })
        }
        /// A hub file. One that changes while it is copied is tried once more.
        private mutating func fetch(_ f: HubFile) async throws {
            let p = path((f.path as NSString).deletingLastPathComponent, f.name)
            for again in [true, false] {
                var q = Request(.look); q.path = f.path
                guard let n = try await hub.call(q).look?.file, let sum = n.sha256 else { throw HubError("\(HubNames.machine) did not send it.") }
                do { try await fetch(Attachment(id: f.path, name: f.name, size: n.size, sha256: sum), to: p, from: .piece); break } catch let e as HubError { if !again { throw e } }
            }
            // The hub never lists key files. A key pasted into another file stays behind too.
            let u = work.appending(path: p)
            if files.last?.size ?? 0 <= 4 << 20, let d = try? Data(contentsOf: u), Self.holdsKey(String(decoding: d, as: UTF8.self)) { try FileManager.default.removeItem(at: u); files.removeLast(); throw HubError("It holds a private key, so it was not copied.") }
        }
        static func holdsKey(_ t: String) -> Bool { t.range(of: "-----BEGIN [A-Z ]*PRIVATE KEY-----\\s+[A-Za-z0-9+/=]{40,}", options: .regularExpression) != nil }

        private mutating func finish(_ parts: Set<LibraryPart>, _ threads: [LibraryManifest.Thread]) throws {
            files.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            let e = LibraryPages.entries(files, threads: threads), pages = LibraryPages(now: now), n = files.count, bytes = files.reduce(0) { $0 + $1.size }
            try write(Data(pages.index(e, count: n, bytes: bytes, leftOut: leftOut).utf8), "INDEX.md"); try write(Data(pages.page(e, count: n, bytes: bytes, leftOut: leftOut).utf8), "index.html")
            let iso = ISO8601DateFormatter(); iso.timeZone = .current
            let m = LibraryManifest(version: HelperVersion.current, exported: iso.string(from: now), parts: LibraryPart.allCases.filter(parts.contains).map(\.rawValue), threads: threads, files: files, leftOut: leftOut), j = JSONEncoder()
            j.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; try write(j.encode(m), LibraryManifest.name)
            try Data(LibrarySums.text(files).utf8).write(to: work.appending(path: LibrarySums.name))
        }
    }
}
