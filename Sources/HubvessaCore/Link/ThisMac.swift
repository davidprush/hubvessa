// What the app finds out about the Mac it runs on, each time it runs. Nothing about any particular Mac is built in.
import Foundation
import SystemConfiguration

public enum ThisMac {
    public static var name: String { (SCDynamicStoreCopyLocalHostName(nil) as String?) ?? ProcessInfo.processInfo.hostName.split(separator: ".").first.map(String.init) ?? "Mac" }
    public static var person: String { let n = NSFullUserName(); return n.isEmpty ? NSUserName() : n }

    /// This Mac's own SSH keys, found by their .pub files. Private keys are never opened here; only ssh reads them.
    /// A key named after this Mac comes first, then the usual names. ssh checks at most five.
    public static func keys(in folder: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".ssh"), mac: String = ThisMac.name) -> [URL] {
        let fm = FileManager.default, usual = ["id_ed25519", "id_ecdsa", "id_rsa"]
        func plain(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        func rank(_ n: String) -> Int { !plain(mac).isEmpty && plain(n).contains(plain(mac)) ? 0 : usual.firstIndex(of: n).map { $0 + 1 } ?? 9 }
        return ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".pub") }.map { String($0.dropLast(4)) }.filter { fm.fileExists(atPath: folder.appending(path: $0).path) }
            .sorted { (rank($0), $0) < (rank($1), $1) }.prefix(5).map { folder.appending(path: $0) }
    }
}
