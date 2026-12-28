// Whether the Coordinator is woken when a message is stored. The watcher is a LaunchAgent on HubMachine; this only looks at it.
import Foundation

public enum Wake: String, Codable, Sendable {
    /// The watcher is loaded and its last run ended well.
    case on
    /// It is loaded, but its last run ended with an error.
    case failing
    /// It is not loaded, or its script is not there.
    case off
    /// macOS could not be asked.
    case unknown

    public static let label = "com.hubvessa.webhook-wake", script = "bin/hubvessa-webhook-watch.py"
    /// The line in hubvessactl status.
    public var line: String {
        switch self {
        case .on: "on, \(Self.label) is loaded"
        case .failing: "failing, \(Self.label) is loaded but its last run ended with an error"
        case .off: "off, \(Self.label) is not loaded"
        case .unknown: "unknown, macOS did not say whether \(Self.label) is loaded"
        }
    }
    /// Reads what "launchctl print" said. 113 is its answer when there is no such service.
    static func parse(code: Int32, output: String) -> Wake {
        guard code == 0 else { return code == 113 || output.contains("Could not find service") ? .off : .unknown }
        for l in output.split(separator: "\n") {
            let t = l.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("last exit code = ") { let v = t.dropFirst(17); return v.hasPrefix("0") || v.hasPrefix("(never") ? .on : .failing }
        }
        return .on
    }
    /// base is the folder that holds bin and store. Without the bridge or the earlier script there, nothing is asked.
    public static func read(_ base: URL) -> Wake {
        guard FileManager.default.fileExists(atPath: base.appending(path: script).path) || FileManager.default.fileExists(atPath: base.appending(path: WakeConfig.file).path) else { return .off }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl"); p.arguments = ["print", "gui/\(getuid())/\(HubServices(base).label(.wake))"]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = out; p.standardError = out
        guard (try? p.run()) != nil else { return .unknown }
        let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return parse(code: p.terminationStatus, output: String(decoding: d, as: UTF8.self))
    }
}
/// The app looks every few seconds; macOS is asked twice a minute at most.
final class WakeWatch: @unchecked Sendable {
    private let lock = NSLock(), look: @Sendable () -> Wake, every: Double
    private var last: (Wake, Double)?
    init(every: Double = 30, _ look: @escaping @Sendable () -> Wake) { self.every = every; self.look = look }
    func now(_ t: Double = ProcessInfo.processInfo.systemUptime) -> Wake {
        lock.withLock { if let last, t - last.1 < every { return last.0 }; let w = look(); last = (w, t); return w }
    }
}
