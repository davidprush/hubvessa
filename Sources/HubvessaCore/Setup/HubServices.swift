// The two things that run by themselves on a hub: the wake bridge and the hub connector. Both are LaunchAgents of the hub's own account.
import Foundation

public struct HubServices: Sendable {
    public enum Kind: String, CaseIterable, Sendable { case wake, connector }
    let base: URL, agents: URL
    /// Asks launchctl. Checks give their own answer, so they never touch a real service.
    let control: @Sendable ([String]) -> (code: Int32, out: String)
    public init(_ base: URL, agents: URL? = nil, control: (@Sendable ([String]) -> (code: Int32, out: String))? = nil) {
        self.base = base; let env = ProcessInfo.processInfo.environment["HUBVESSA_AGENTS"]
        self.agents = agents ?? env.map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/LaunchAgents")
        self.control = control ?? { a in guard let r = try? HubShell.start(now: ["/bin/launchctl"] + a, Data(), 20) else { return (-1, "") }; return (r.code, r.out + r.err) }
    }
    /// Only the usual folder uses the usual names. A hub anywhere else, such as one made for a check, gets names of its own.
    public func label(_ k: Kind) -> String {
        let n = k == .wake ? Wake.label : "com.hubvessa.connector", usual = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Hubvessa")
        return base.standardizedFileURL.path == usual.standardizedFileURL.path ? n : "\(n).\(Checksum.of(Data(base.standardizedFileURL.path.utf8)).prefix(8))"
    }
    var helper: URL { base.appending(path: "bin/hubvessactl") }
    func file(_ k: Kind) -> URL { agents.appending(path: label(k) + ".plist") }
    func plist(_ k: Kind) throws -> Data {
        var d: [String: Any] = ["Label": label(k), "ProgramArguments": [helper.path, k == .wake ? "wake" : "connector"] + (k == .wake ? ["run"] : ["serve"]), "EnvironmentVariables": ["HUBVESSA_STORE": base.appending(path: "store").path], "ProcessType": "Background", "RunAtLoad": true, "StandardOutPath": "/dev/null", "StandardErrorPath": "/dev/null"]
        if k == .wake { d["WatchPaths"] = [base.appending(path: "store/bell").path]; d["StartInterval"] = 900; d["ThrottleInterval"] = 2 } else { d["KeepAlive"] = true; d["ThrottleInterval"] = 10 }
        return try PropertyListSerialization.data(fromPropertyList: d, format: .xml, options: 0)
    }
    private var domains: [String] { ["gui/\(getuid())", "user/\(getuid())"] }
    public func isLoaded(_ k: Kind) -> Bool { domains.contains { control(["print", "\($0)/\(label(k))"]).code == 0 } }
    /// Writes the service's file and starts it. A file by the same name that Hubvessa did not write is kept beside it.
    public func start(_ k: Kind) throws {
        try HubCard.mayChange(base); guard FileManager.default.isExecutableFile(atPath: helper.path) else { throw HubError("The helper is not at \(helper.path) yet.") }
        let fm = FileManager.default, u = file(k), new = try plist(k); try fm.createDirectory(at: agents, withIntermediateDirectories: true)
        if let was = try? Data(contentsOf: u), was != new, !String(decoding: was, as: UTF8.self).contains(helper.path) { let k = u.appendingPathExtension("before-2.0.0"); if !fm.fileExists(atPath: k.path) { try was.write(to: k) } }
        stop(k, forget: false); try new.write(to: u, options: .atomic); try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: u.path)
        for d in domains { for _ in 0..<5 { if control(["bootstrap", d, u.path]).code == 0 { return }; if isLoaded(k) { return }; usleep(200_000) } }
        throw HubError("macOS did not start \(label(k)). Log in once on the hub's Mac as this account, then try again.")
    }
    public func stop(_ k: Kind, forget: Bool = true) { for d in domains { _ = control(["bootout", "\(d)/\(label(k))"]) }; if forget { try? FileManager.default.removeItem(at: file(k)) } }
    public func restart(_ k: Kind) -> Bool { domains.contains { control(["kickstart", "-k", "\($0)/\(label(k))"]).code == 0 } }
    /// Starts what this hub uses and ends what it does not.
    @discardableResult public func match() throws -> [SetupStep] {
        let c = HubCard.read(base), live = c?.refusal() == nil && c != nil; var s: [SetupStep] = []
        for (k, want, name) in [(Kind.wake, live && WakeConfig.read(base) != nil, "Wake bridge"), (.connector, live && c?.connector == true, "Hub connector")] {
            if want { do { try start(k); s.append(SetupStep(name, "started")) } catch { s.append(SetupStep(name, error.localizedDescription, false)) } } else if fileIsOurs(k) { stop(k); s.append(SetupStep(name, "stopped")) } else { s.append(SetupStep(name, k == .wake ? "not set up" : "off")) }
        }
        return s
    }
    private func fileIsOurs(_ k: Kind) -> Bool { (try? String(contentsOf: file(k), encoding: .utf8))?.contains(helper.path) == true }
    func check() -> [SetupStep] {
        let c = HubCard.read(base), wake = WakeConfig.read(base) != nil
        return [SetupStep("Wake bridge", !wake ? "not set up, bots look for messages themselves" : isLoaded(.wake) ? "running" : "not running", !wake || isLoaded(.wake)), SetupStep("Hub connector", c?.connector != true ? "off" : isLoaded(.connector) ? "running" : "not running", c?.connector != true || isLoaded(.connector))]
    }
}
