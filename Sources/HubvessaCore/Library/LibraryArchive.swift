// One ZIP of an export, made and opened again with macOS's own ditto.
import Foundation

enum LibraryArchive {
    /// Beside the folder: its name with .zip, and the ZIP's own SHA-256 next to that. What is in the ZIP is checked before it is kept.
    static func make(of folder: URL, now: Date) async throws -> (file: URL, size: Int, sha256: String) {
        let fm = FileManager.default, parent = folder.deletingLastPathComponent(), name = folder.lastPathComponent, work = parent.appending(path: ".\(name).\(UUID().uuidString).zipping")
        try fm.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]); defer { try? fm.removeItem(at: work) }
        let made = work.appending(path: "made.zip"), opened = work.appending(path: "opened")
        try await run(["-c", "-k", "--norsrc", "--keepParent", folder.path, made.path]); try await run(["-x", "-k", made.path, opened.path])
        guard try LibrarySums.check(opened.appending(path: name)).ok else { throw HubError("What is in the ZIP did not match \(LibrarySums.name).") }
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: made.path)
        let sum = try Checksum.of(file: made), size = (try fm.attributesOfItem(atPath: made.path)[.size] as? Int) ?? 0, to = parent.appending(path: name + ".zip"), note = parent.appending(path: name + ".zip.sha256")
        if fm.fileExists(atPath: to.path) {
            // Only a ZIP that is exactly what an earlier export made is replaced.
            let was = (try? String(contentsOf: note, encoding: .utf8))?.prefix(64)
            if was.map(String.init) == (try? Checksum.of(file: to)) { try fm.removeItem(at: to) } else { try fm.moveItem(at: to, to: Library.free(parent, "\(name), kept \(Library.stamp(now))", ".zip")) }
        }
        try fm.moveItem(at: made, to: to); try Data("\(sum)  \(to.lastPathComponent)\n".utf8).write(to: note, options: .atomic)
        return (to, size, sum)
    }
    private static func run(_ a: [String]) async throws {
        let p = Process(), said = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); p.arguments = a; p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = said
        let code: Int32 = try await withCheckedThrowingContinuation { c in p.terminationHandler = { c.resume(returning: $0.terminationStatus) }; do { try p.run() } catch { p.terminationHandler = nil; c.resume(throwing: error) } }
        guard code == 0 else { let t = String(decoding: said.fileHandleForReading.availableData, as: UTF8.self).split(whereSeparator: \.isNewline).last.map(String.init); throw HubError(t ?? "ditto ended with \(code).") }
    }
}
