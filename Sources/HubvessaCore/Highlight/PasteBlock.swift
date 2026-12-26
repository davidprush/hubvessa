// Code that is meant to be pasted into a terminal, and the SHA-256 of exactly what Copy puts on the clipboard.
import Foundation

public struct PasteBlock: Equatable, Sendable {
    public let code: String, sha256: String
    /// Nil when the code is not for a shell.
    public init?(_ b: CodeBlock) {
        guard b.language.isShell || b.language == .other && Self.looksLikeShell(b.code), !b.code.isEmpty else { return nil }
        code = b.code; sha256 = Checksum.of(Data(b.code.utf8))
    }
    /// Short enough for a badge. The whole one is in its tooltip.
    public var badge: String { "sha256:" + sha256.prefix(8) }
    public func isExactly(_ t: String?) -> Bool { t.map { Checksum.of(Data($0.utf8)) == sha256 } ?? false }

    private static let commands: Set<String> = ["cd", "export", "curl", "brew", "ssh", "scp", "sudo", "zsh", "bash", "sh", "git", "shasum", "hdiutil", "open", "mkdir", "cp", "mv", "rm", "ls", "chmod", "ditto", "xattr", "codesign", "launchctl", "defaults", "pipx", "swift", "hubvessactl", "source"]
    /// Unnamed code whose first command is one people paste into a terminal.
    static func looksLikeShell(_ t: String) -> Bool {
        for l in t.split(whereSeparator: \.isNewline) {
            let s = l.trimmingCharacters(in: .whitespaces); if s.isEmpty || s.hasPrefix("#") { continue }
            let words = s.split(separator: " "), first = words.first.map { String($0.split(separator: "/").last ?? $0) } ?? ""
            return commands.contains(first) && !s.hasSuffix("{") && !s.contains(" = ")
        }
        return false
    }
}
