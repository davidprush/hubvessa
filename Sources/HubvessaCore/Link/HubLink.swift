// The app's end of the conversation with HubMachine: one ssh process, kept open while the app runs.
import Foundation

public protocol Hub: Sendable { func call(_ q: Request) async throws -> Reply }

/// HubMachine could not be reached at all, as opposed to a request it refused.
public struct Unreachable: Error, LocalizedError, Equatable, Sendable {
    public let text: String
    public init(_ text: String) { self.text = text }
    public var errorDescription: String? { text }
}

/// Answers from a store on this Mac. Used by checks and pictures.
public struct LocalHub: Hub {
    let service: Service
    public init(_ s: Service) { service = s }
    public func call(_ q: Request) async throws -> Reply { let r = service.answer(q); if let e = r.error { throw HubError(e) }; return r }
}

public final class HubLink: Hub, @unchecked Sendable {
    private let queue = DispatchQueue(label: "hubvessa.link"), watch = DispatchQueue(label: "hubvessa.link.watch")
    private let commands: [[String]], problem: String?, place: String, login: String, patience: Double
    private var live: Live?
    private var good: Int? { didSet { known.withLock { worked = good } } }
    private let known = NSLock()
    private var worked: Int?
    /// The key of the command that reached the store, or nil when ssh's own settings did or none has yet.
    public var key: URL? {
        guard let c = known.withLock({ worked }).map({ commands[$0] }), let i = c.firstIndex(of: "-i"), i + 1 < c.count else { return nil }
        return URL(fileURLWithPath: c[i + 1])
    }

    private final class Live: @unchecked Sendable {
        let process = Process(), input = Pipe(), output = Pipe(), errors: URL, lines: Lines
        init(_ c: [String]) throws {
            errors = FileManager.default.temporaryDirectory.appending(path: "hubvessa-\(UUID().uuidString).txt")
            FileManager.default.createFile(atPath: errors.path, contents: nil, attributes: [.posixPermissions: 0o600])
            lines = Lines(output.fileHandleForReading.fileDescriptor)
            process.executableURL = URL(fileURLWithPath: c[0]); process.arguments = Array(c.dropFirst())
            process.standardInput = input; process.standardOutput = output; process.standardError = try FileHandle(forWritingTo: errors)
            do { try process.run() } catch { try? FileManager.default.removeItem(at: errors); throw Unreachable(c[0] == "/usr/bin/ssh" ? "\(c[0]) could not be started." : "This Mac has no hub yet. Open Settings, then Hub & Bots, to set one up.") }
        }
        func said() -> String { process.waitUntilExit(); return (try? String(contentsOf: errors, encoding: .utf8)) ?? "" }
        func stop() { try? input.fileHandleForWriting.close(); if process.isRunning { process.terminate() } }
        deinit { stop(); try? FileManager.default.removeItem(at: errors) }
    }

    public convenience init(_ a: Address, keys: [URL] = ThisMac.keys(), extra: [String] = []) {
        let first = a.hosts.first ?? a.host
        self.init(commands: a.commands(keys: keys, extra: extra), place: a.here ? "this Mac" : first, login: (a.account.isEmpty ? "" : a.account + "@") + first, problem: a.problem)
    }
    public init(commands: [[String]], place: String, login: String? = nil, problem: String? = nil, patience: Double = 25) { self.commands = commands; self.place = place; self.login = login ?? place; self.problem = problem; self.patience = patience }
    deinit { live?.stop() }
    public func close() { queue.async { self.live?.stop(); self.live = nil } }

    public func call(_ q: Request) async throws -> Reply {
        try await withCheckedThrowingContinuation { c in queue.async { c.resume(with: Result { try self.ask(q) }) } }
    }
    private func ask(_ q: Request) throws -> Reply {
        if let problem { throw Unreachable(problem) }
        let l = try live ?? connect()
        live = l
        do { let r = try exchange(l, q); if let e = r.error { throw HubError(e) }; return r }
        catch let e as Unreachable { l.stop(); live = nil; throw e }
    }
    private func targetPlace(_ cmd: [String]) -> String { Address.host(of: cmd) ?? place }
    private func targetLogin(_ cmd: [String]) -> String {
        guard let h = Address.host(of: cmd) else { return login }
        if let i = cmd.firstIndex(of: "-l"), i + 1 < cmd.count { return cmd[i + 1] + "@" + h }
        return NSUserName() + "@" + h
    }
    /// The account and host a connection error names, such as hubuser@hub.local.
    static func tried(_ login: String, _ place: String) -> String {
        login.contains("@") ? login : (login.isEmpty ? place : login + "@" + place)
    }
    private func exchange(_ l: Live, _ q: Request, patience: Double? = nil, place overridePlace: String? = nil, login overrideLogin: String? = nil) throws -> Reply {
        let p = overridePlace ?? place, lg = overrideLogin ?? login
        let fired = Flag(), alarm = DispatchWorkItem { fired.set(); l.process.terminate() }
        watch.asyncAfter(deadline: .now() + (patience ?? self.patience), execute: alarm); defer { alarm.cancel() }
        do {
            try Wire.write(Wire.line(q), to: l.input.fileHandleForWriting.fileDescriptor)
            // A login script may print something first, so lines that are not an answer are passed over.
            for _ in 0..<200 { guard let b = try l.lines.next() else { break }; if b.first == UInt8(ascii: "{"), let r = try? JSONDecoder().decode(Reply.self, from: b) { return r } }
        } catch is HubError {}
        l.stop()
        throw Unreachable(fired.on ? "\(HubNames.machine) did not answer in time at \(Self.tried(lg, p))." : Self.explain(l.said(), p, login: lg))
    }
    private func connect() throws -> Live {
        var worst: Unreachable?, skippedHosts = Set<String>(), triedHosts: [String] = []
        for i in (good.map { [$0] } ?? []) + commands.indices.filter({ $0 != good }) {
            let cmd = commands[i], h = targetPlace(cmd), lg = targetLogin(cmd)
            if skippedHosts.contains(h) { continue }
            if !triedHosts.contains(h) { triedHosts.append(h) }
            do {
                let l = try Live(cmd), r = try exchange(l, Request(.hello), patience: min(patience, 10), place: h, login: lg)
                guard r.app == Reply.name else { l.stop(); worst = worst ?? Unreachable("\(h) answered, but not as Hubvessa's message store."); continue }
                guard r.protocolVersion == Reply.version else { l.stop(); throw Unreachable("\(HubNames.machine)'s hubvessactl is a different version. Update it from this app.") }
                good = i; return l
            } catch let e as Unreachable {
                if e.text.contains("different version") { throw e }
                // Another key can only help when the login or the command was turned down; skip remaining keys for this host and try the next fallback address.
                if e.text.contains("can't be found") || e.text.contains("is not answering") || e.text.contains("identity") {
                    skippedHosts.insert(h)
                    if worst == nil { worst = e }
                    continue
                }
                if worst == nil || e.text.contains("message store is not set up") { worst = e }
            }
        }
        if triedHosts.count > 1, let w = worst {
            let named = triedHosts.map { h -> String in
                if let cmd = commands.first(where: { targetPlace($0) == h }) { return targetLogin(cmd) }
                return h
            }
            throw Unreachable("Tried \(named.joined(separator: ", ")). \(w.text)")
        }
        throw worst ?? Unreachable("\(HubNames.machine) can't be reached.")
    }
    /// Turns what ssh printed into what happened and what to do.
    static func explain(_ s: String, _ place: String, login: String? = nil) -> String {
        let t = s.lowercased(), who = tried(login ?? place, place)
        if t.contains("could not resolve") { return "\(HubNames.machine) can't be found at \(who). Check the address in Settings, that this Mac is on the same network or Tailscale, and that VPN LAN access (such as ProtonVPN) is enabled." }
        if t.contains("identification has changed") { return "The identity of \(who) has changed since this Mac last connected. Nothing was sent. Check that it is really \(HubNames.machine) before connecting again." }
        if t.contains("host key verification failed") || t.contains("host key is known") { return "This Mac has not confirmed the identity of \(who) yet. In Terminal, run ssh \(who) once, check the fingerprint, and answer yes." }
        if t.contains("permission denied") || t.contains("too many authentication") { return "\(who) did not accept this Mac's SSH key. Check the account in Settings, and that this Mac's public key is allowed there." }
        if t.contains("refused") || t.contains("timed out") || t.contains("no route") || t.contains("unreachable") || t.contains("is down") || t.contains("not permitted") { return "\(HubNames.machine) is not answering at \(who). Check that it is on, that Remote Login is on there, that Tailscale or VPN LAN access (such as ProtonVPN) allows the route, and that Hubvessa is allowed under Privacy & Security, Local Network." }
        if t.contains("no such file") || t.contains("not found") { return "\(who) was reached, but the message store is not set up there. Put hubvessactl where Settings says it is." }
        if let l = s.split(whereSeparator: \.isNewline).last(where: { $0.hasPrefix("hubvessactl:") }) { return "\(HubNames.machine)'s message store reported: \(l.dropFirst(13))" }
        return "The connection to \(HubNames.machine) closed."
    }
}
final class Flag: @unchecked Sendable { private let l = NSLock(); private var v = false; var on: Bool { l.withLock { v } }; func set() { l.withLock { v = true } } }
