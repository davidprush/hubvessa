// What a hub's Mac must keep free. Going over a limit stops new builds and checks from starting; what runs is never ended.
import Foundation

public struct HubGuard: Codable, Equatable, Sendable {
    public var swap: Int, disk: Int, builds: Int, models: [String], limits: HubCard.Guards
    /// Names of programs that run a model on this Mac. A hub runs none.
    static let modelPrograms: Set<String> = ["ollama", "llama-server", "llama-cli", "mlx_lm.server", "LM Studio", "vllm", "koboldcpp", "whisper-server"]
    static let buildPrograms: Set<String> = ["swift-build", "swift-test", "xcodebuild", "cargo", "gradle", "ninja"]
    public static func read(_ base: URL, limits: HubCard.Guards? = nil, programs: [String]? = nil) -> HubGuard {
        let names = programs ?? running(), free = (try? base.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage).flatMap { $0 }.map(Int.init) ?? Int.max
        return HubGuard(swap: Reading.swapNow()?.used ?? 0, disk: free, builds: names.filter(buildPrograms.contains).count, models: names.filter(modelPrograms.contains).sorted(), limits: limits ?? HubCard.read(base)?.guards ?? .init())
    }
    /// What stands in the way of starting something new, in words. Empty means it may start.
    public var problems: [String] {
        var p: [String] = []; func gb(_ n: Int) -> String { String(format: "%.1f GB", Double(n) / Double(1 << 30)) }
        if swap >= limits.swap { p.append("Swap is \(gb(swap)). The limit is \(gb(limits.swap)).") }; if disk < limits.disk { p.append("Only \(gb(disk)) is free. \(gb(limits.disk)) must stay free.") }
        if builds >= limits.builds { p.append("\(builds) build\(builds == 1 ? " is" : "s are") running. The limit is \(limits.builds).") }; if !models.isEmpty { p.append("A model is running: \(models.joined(separator: ", ")). A hub runs none.") }
        return p
    }
    /// A build that runs is no fault of the hub; the other limits are.
    public var isWell: Bool { var g = self; g.builds = 0; return g.problems.isEmpty }
    public var line: String { problems.isEmpty ? "clear to start: swap \(swap >> 20) MB, \(disk >> 30) GB free, \(builds) build\(builds == 1 ? "" : "s") running, no models" : problems.joined(separator: " ") }
    private static func running() -> [String] {
        guard let r = try? HubShell.start(now: ["/bin/ps", "-axo", "comm="], Data(), 10) else { return [] }; return r.out.split(separator: "\n").map { ($0.trimmingCharacters(in: .whitespaces) as NSString).lastPathComponent }
    }
}
