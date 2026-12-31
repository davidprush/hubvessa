// Which program a terminal session runs: this Mac's own zsh, or ssh to HubMachine as Settings, Connection says.
import Foundation

public struct TerminalLaunch: Equatable, Sendable {
    public var path: String, arguments: [String], environment: [String: String], folder: String
    public init(path: String, arguments: [String], environment: [String: String] = Self.environment(), folder: String = NSHomeDirectory()) { self.path = path; self.arguments = arguments; self.environment = environment; self.folder = folder }

    public static func local(_ env: [String: String] = Self.environment()) -> TerminalLaunch { TerminalLaunch(path: "/bin/zsh", arguments: ["-l"], environment: env) }

    /// The same address, account and key as the app's own connection. ssh asks its questions in the terminal.
    /// With the key that is known to work only that one is offered; otherwise ssh's own settings come first, then this Mac's keys.
    public static func remote(_ a: Address, key: URL? = nil, keys: [URL] = [], environment: [String: String] = Self.environment()) throws -> TerminalLaunch {
        if let p = a.problem { throw HubError(p) }
        var c = ["-tt", "-o", "ConnectTimeout=10", "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=3", "-o", "ClearAllForwardings=yes", "-o", "ForwardAgent=no", "-o", "ControlMaster=no", "-o", "ControlPath=none"]
        if let port = a.port { c += ["-p", String(port)] }
        let account = a.account.trimmingCharacters(in: .whitespaces); if !account.isEmpty { c += ["-l", account] }
        let alias = a.hostKeyAlias.trimmingCharacters(in: .whitespaces); if !alias.isEmpty { c += ["-o", "HostKeyAlias=" + alias] }
        let id = a.identity.trimmingCharacters(in: .whitespaces)
        if !id.isEmpty { c += ["-o", "IdentitiesOnly=yes", "-i", (id as NSString).expandingTildeInPath] }
        else if let key { c += ["-o", "IdentitiesOnly=yes", "-i", key.path] }
        else { c += keys.flatMap { ["-i", $0.path] } }
        return TerminalLaunch(path: "/usr/bin/ssh", arguments: c + ["--", a.hosts.first ?? a.host.trimmingCharacters(in: .whitespaces)], environment: environment)
    }
    /// What an app has, plus what a terminal adds. Nothing about Hubvessa's own folders is passed on.
    public static func environment(_ from: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var e = from.filter { k, _ in !["HUBVESSA_", "XPC_", "__CF", "__XPC", "DYLD_", "XCTest", "TERM_SESSION"].contains { k.hasPrefix($0) } && !["SHLVL", "PWD", "OLDPWD", "_", "TERMINFO", "COLUMNS", "LINES"].contains(k) }
        e["TERM"] = "xterm-256color"; e["COLORTERM"] = "truecolor"; e["TERM_PROGRAM"] = "Hubvessa"; e["TERM_PROGRAM_VERSION"] = HelperVersion.current
        if e["LC_ALL"] == nil, e["LC_CTYPE"] == nil, e["LANG"] == nil { e["LANG"] = "en_US.UTF-8" }
        if e["HOME"] == nil { e["HOME"] = NSHomeDirectory() }; if e["USER"] == nil { e["USER"] = NSUserName() }; if e["LOGNAME"] == nil { e["LOGNAME"] = NSUserName() }
        if e["SHELL"] == nil { e["SHELL"] = "/bin/zsh" }; if e["PATH"] == nil { e["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin" }
        return e
    }
}
