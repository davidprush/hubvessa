// Builds, tests and soaks that HubMachine already has on record. Only reads the job folder and soak logs named in sources.json.
import Foundation

public struct Job: Codable, Equatable, Identifiable, Sendable {
    public var id, name, kind, state: String, started: Double, ended: Double?, swap: Int?
    var detail: String { "\(kind.prefix(1).uppercased() + kind.dropFirst()) of \(name) on \(HubNames.machine). State: \(state)." + (swap.map { " Swap at the end: \(String(format: "%.2f", Double($0) / 1e9)) GB." } ?? "") }
    public init(id: String, name: String, kind: String, state: String, started: Double, ended: Double? = nil, swap: Int? = nil) { self.id = id; self.name = name; self.kind = kind; self.state = state; self.started = started; self.ended = ended; self.swap = swap }

    private struct Record: Codable { var command: String, cwd: String?, started: String, stopped: Bool?, pid: Int32? }
    static func kind(_ c: String) -> String? {
        if c.contains("soak") { return "soak" }; if c.contains("swift test") || c.contains("xcodebuild test") { return "tests" }
        if c.contains("build_dmg") || c.contains("hdiutil create") { return "DMG" }; if c.contains("swift build") || c.contains("xcodebuild") { return "build" }
        return nil
    }
    /// The project's folder name. The command itself is never passed on, since it can hold paths or keys.
    static func name(_ command: String, _ cwd: String?) -> String {
        var path = cwd ?? ""
        if path.isEmpty || ["/tmp", "/private/tmp", NSHomeDirectory()].contains(path), let m = command.firstMatch(of: /cd\s+["']?([^\s"';&$]+)(?=["';&\s]|$)/) { path = String(m.1) }
        let parts = path.split(separator: "/").map(String.init).filter { !["repo", "src", "source", "clone", "work", "tmp", "logs", "log"].contains($0) }
        return parts.last.flatMap { $0 == (NSHomeDirectory() as NSString).lastPathComponent || $0 == "~" ? nil : $0 } ?? "unnamed"
    }
    /// The last "used = 12.00M" line that sysctl vm.swapusage left in a log.
    static func swap(in t: String) -> Int? {
        guard let m = t.matches(of: /used = ([\d.]+)([KMG])/).last, let n = Double(m.1) else { return nil }
        return Int(n * (m.2 == "G" ? 1_073_741_824 : m.2 == "M" ? 1_048_576 : 1024))
    }
    /// A job can end well while the tests in it did not, so the end of its log counts too.
    static func failed(_ t: String) -> Bool { t.contains(/Executed \d+ tests?, with [1-9]\d* failure/) || t.contains(/(?m)^\w*EXIT[ =]+[1-9]/) || t.contains("error: Build failed") || t.contains("error: fatalError") }
    static func read(_ h: HubFolder, most: Int = 200) -> [Job] {
        guard let dir = h.sources.jobs.map(Sources.url) else { return [] }
        let fm = FileManager.default, date = ISO8601DateFormatter()
        var out: [Job] = []
        for n in ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter({ $0.hasSuffix(".json") }).sorted(by: >).prefix(most * 4) where out.count < most {
            guard let r = (try? Data(contentsOf: dir.appending(path: n))).flatMap({ try? JSONDecoder().decode(Record.self, from: $0) }), let k = kind(r.command), let d = date.date(from: r.started) else { continue }
            let id = String(n.dropLast(5)), exit = dir.appending(path: id + ".exit"), code = (try? String(contentsOf: exit, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
            let ended = code == nil ? nil : (try? fm.attributesOfItem(atPath: exit.path)[.modificationDate] as? Date)?.timeIntervalSince1970
            let alive = r.pid.map { $0 > 0 && (kill($0, 0) == 0 || errno == EPERM) } ?? false
            var swap: Int?, bad = false
            if let f = try? FileHandle(forReadingFrom: dir.appending(path: id + ".log")) {
                let size = (try? f.seekToEnd()) ?? 0; try? f.seek(toOffset: size > 8192 ? size - 8192 : 0); let t = String(decoding: (try? f.readToEnd()) ?? Data(), as: UTF8.self); try? f.close(); swap = Self.swap(in: t); bad = Self.failed(t)
            }
            out.append(Job(id: id, name: name(r.command, r.cwd), kind: k, state: code == "0" ? (bad ? "failed" : "done") : code != nil ? "exit \(code!)" : r.stopped == true ? "stopped" : alive ? "running" : "no result", started: d.timeIntervalSince1970, ended: ended, swap: swap))
        }
        return out
    }
}
public struct Soak: Codable, Equatable, Identifiable, Sendable {
    public var id: String, name, project, state, last: String, changed: Double
    public init(id: String, name: String, project: String, state: String, last: String, changed: Double) { self.id = id; self.name = name; self.project = project; self.state = state; self.last = last; self.changed = changed }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var last: (key: String, at: Double, found: [Soak])?
    /// Looks through the folders at most once a minute.
    static func recent(_ h: HubFolder, now: Double) -> [Soak] {
        let key = h.base.path + h.sources.soaks.joined(separator: "|")
        if let l = lock.withLock({ last }), l.key == key, abs(now - l.at) < 60 { return l.found }
        let found = read(h, now: now); lock.withLock { last = (key, now, found) }; return found
    }
    /// Files with "soak" in their name, in the listed folders and up to two levels below.
    static func read(_ h: HubFolder, now: Double) -> [Soak] {
        var out: [Soak] = []; let fm = FileManager.default
        func scan(_ d: URL, _ deep: Int) {
            for u in (try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey], options: [.skipsHiddenFiles])) ?? [] {
                guard let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]), v.isSymbolicLink != true, !HubFolder.isPrivate(u.lastPathComponent) else { continue }
                if v.isDirectory == true { if deep > 0, !["Library", "node_modules", "Pictures", "Music", "Movies"].contains(u.lastPathComponent) { scan(u, deep - 1) }; continue }
                guard u.lastPathComponent.lowercased().contains("soak"), ["log", "md", "txt", "csv", "jsonl"].contains(u.pathExtension.lowercased()) else { continue }
                let at = v.contentModificationDate?.timeIntervalSince1970 ?? 0; var last = ""
                if let f = try? FileHandle(forReadingFrom: u) { let n = (try? f.seekToEnd()) ?? 0; try? f.seek(toOffset: n > 4096 ? n - 4096 : 0); last = String(decoding: (try? f.readToEnd()) ?? Data(), as: UTF8.self).split(separator: "\n").last.map { String($0.prefix(200)) } ?? ""; try? f.close() }
                out.append(Soak(id: u.path, name: u.lastPathComponent, project: Job.name("", u.deletingLastPathComponent().path), state: now - at < 600 ? "recording" : "ended", last: last, changed: at))
            }
        }
        for s in h.sources.soaks { scan(Sources.url(s), 2) }
        // A path names an account, so it stays on HubMachine.
        return out.sorted { $0.changed > $1.changed }.prefix(60).enumerated().map { i, s in var s = s; s.id = "soak\(i)"; return s }
    }
}
