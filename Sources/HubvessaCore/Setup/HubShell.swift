// Runs a short script on the Mac that is or becomes the hub: this one, or another over ssh with the keys the app already uses.
import Foundation

public struct ShellResult: Sendable { public var code: Int32, out: String, err: String }
public struct HubShell: Sendable {
    public let place: String, isHere: Bool
    /// Each is tried until one logs in; the script is added at the end.
    let ways: [[String]]; let problem: String?
    public init(_ a: Address, keys: [URL] = ThisMac.keys(), extra: [String] = []) {
        isHere = a.here; place = a.here ? "this Mac" : a.host; problem = a.problem
        ways = a.here ? [["/bin/sh", "-c"]] : a.commands(keys: keys, extra: extra).map { Array($0.dropLast()) }
    }
    public static func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    /// "~/x" as the shell on that Mac understands it, and everything else as it is written.
    public static func path(_ p: String) -> String { p.hasPrefix("~/") ? "\"$HOME\"/" + quoted(String(p.dropFirst(2))) : quoted(p) }

    /// What the script printed. A script that fails is an error with its own words.
    @discardableResult public func run(_ script: String, input: Data = Data(), within seconds: Double = 60) async throws -> String {
        let r = try await result(script, input: input, within: seconds)
        guard r.code == 0 else { let t = r.err.split(whereSeparator: \.isNewline).last.map(String.init) ?? r.out; throw HubError(t.isEmpty ? "A step on \(place) ended with \(r.code)." : t) }
        return r.out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    public func result(_ script: String, input: Data = Data(), within seconds: Double = 60) async throws -> ShellResult {
        if let problem { throw Unreachable(problem) }
        var worst: ShellResult?
        var skipped = Set<String>()
        for w in ways {
            let h = Address.host(of: w) ?? place
            if skipped.contains(h) { continue }
            let r = try await Self.start(w + [isHere ? script : "/bin/sh -c " + Self.quoted(script)], input, seconds)
            // 255 is ssh's own answer for a login that did not work. Only then is the next key tried.
            guard !isHere, r.code == 255 else { return r }
            worst = worst ?? r; let t = r.err.lowercased()
            if !t.contains("permission denied"), !t.contains("too many auth") {
                // Only retry another address when ssh could not establish the connection, so a script is never run twice.
                let beforeLogin = ["could not resolve hostname", "connection refused", "no route to host", "network is unreachable", "connection timed out", "operation timed out", "host is down"]
                if beforeLogin.contains(where: { t.contains($0) }) { skipped.insert(h); continue }
                break
            }
        }
        throw Unreachable(HubLink.explain(worst?.err ?? "", place))
    }
    static func start(_ c: [String], _ input: Data, _ seconds: Double) async throws -> ShellResult {
        try await withCheckedThrowingContinuation { k in DispatchQueue.global().async { k.resume(with: Result { try start(now: c, input, seconds) }) } }
    }
    static func start(now c: [String], _ input: Data = Data(), _ seconds: Double = 60, in folder: URL? = nil) throws -> ShellResult {
        let p = Process(), i = Pipe(), o = Pipe(), e = Pipe(), late = Flag(); p.executableURL = URL(fileURLWithPath: c[0]); p.arguments = Array(c.dropFirst()); p.standardInput = i; p.standardOutput = o; p.standardError = e; if let folder { p.currentDirectoryURL = folder }
        do { try p.run() } catch { throw HubError("\(c[0]) could not be started.") }
        let alarm = DispatchWorkItem { late.set(); p.terminate() }; DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: alarm); defer { alarm.cancel() }
        final class Got: @unchecked Sendable { var d = Data() }; let err = Got(), g = DispatchGroup(), fd = i.fileHandleForWriting
        DispatchQueue.global().async(group: g) { err.d = e.fileHandleForReading.readDataToEndOfFile() }
        DispatchQueue.global().async(group: g) { try? Wire.write(input, to: fd.fileDescriptor); try? fd.close() }
        let out = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); g.wait()
        guard !late.on else { throw HubError("A step took longer than \(Int(seconds)) seconds and was stopped.") }
        return ShellResult(code: p.terminationStatus, out: String(decoding: out, as: UTF8.self), err: String(decoding: err.d, as: UTF8.self))
    }
}
