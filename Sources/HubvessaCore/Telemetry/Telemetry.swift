// HubMachine's readings for the Telemetry tab, and the swap line over time.
import Foundation

public struct Sample: Codable, Equatable, Sendable { public var at: Double, used: Int; public init(at: Double, used: Int) { self.at = at; self.used = used } }
public struct Telemetry: Codable, Equatable, Sendable {
    public var now: Reading, jobs: [Job] = [], soaks: [Soak] = [], swap: [Sample] = [], desks: [String] = [], hasJobs = true
    public var machines: [MachineConfig] = [], primaryBuilder = "", fallbackBuilder = ""
    public init(now: Reading) { self.now = now }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        now = try c.decode(Reading.self, forKey: .now)
        jobs = (try? c.decodeIfPresent([Job].self, forKey: .jobs)) ?? []
        soaks = (try? c.decodeIfPresent([Soak].self, forKey: .soaks)) ?? []
        swap = (try? c.decodeIfPresent([Sample].self, forKey: .swap)) ?? []
        desks = (try? c.decodeIfPresent([String].self, forKey: .desks)) ?? []
        hasJobs = (try? c.decodeIfPresent(Bool.self, forKey: .hasJobs)) ?? true
        machines = (try? c.decodeIfPresent([MachineConfig].self, forKey: .machines)) ?? []
        primaryBuilder = (try? c.decodeIfPresent(String.self, forKey: .primaryBuilder)) ?? ""
        fallbackBuilder = (try? c.decodeIfPresent(String.self, forKey: .fallbackBuilder)) ?? ""
    }
    public static func read(_ h: HubFolder) -> Telemetry {
        var t = Telemetry(now: .now()); let s = h.sources, from = t.now.at - 86400
        t.jobs = Job.read(h, most: 100); t.soaks = Soak.recent(h, now: t.now.at); t.hasJobs = s.jobs != nil
        var allDesks = s.desks
        for m in s.machines where !allDesks.contains(where: { $0.caseInsensitiveCompare(m.name) == .orderedSame }) { allDesks.append(m.name) }
        t.desks = allDesks; t.machines = s.machines; t.primaryBuilder = s.primaryBuilder; t.fallbackBuilder = s.fallbackBuilder
        // Swap that builds printed at their end counts too, so the line also covers time without an app connected.
        t.swap = (SwapLog(h.base).since(from) + t.jobs.compactMap { j in j.ended.flatMap { e in e >= from ? j.swap.map { Sample(at: e, used: $0) } : nil } } + [Sample(at: t.now.at, used: t.now.swap)]).sorted { $0.at < $1.at }
        return t
    }
}
/// Hubvessa's own swap readings, one a minute while an app is connected, in telemetry/ next to the message store.
struct SwapLog: Sendable {
    let folder: URL
    init(_ base: URL) { folder = base.appending(path: "telemetry") }
    private func file(_ t: Double) -> URL { folder.appending(path: "swap-\(Date(timeIntervalSince1970: t).formatted(.iso8601.year().month().day())).csv") }
    func note(_ used: Int, at t: Double) {
        let f = file(t), fm = FileManager.default
        if let d = (try? fm.attributesOfItem(atPath: f.path))?[.modificationDate] as? Date, abs(t - d.timeIntervalSince1970) < 58 { return }
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fd = open(f.path, O_WRONLY | O_CREAT | O_APPEND, 0o600); guard fd >= 0 else { return }
        try? Wire.write(Data("\(Int(t)),\(used)\n".utf8), to: fd); close(fd)
    }
    func since(_ from: Double) -> [Sample] {
        Set([file(from), file(from + 86400)]).flatMap { u in ((try? String(contentsOf: u, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { l in let p = l.split(separator: ","); return p.count == 2 ? Double(p[0]).flatMap { a in Int(p[1]).map { Sample(at: a, used: $0) } } : nil } }.filter { $0.at >= from }.sorted { $0.at < $1.at }
    }
}
