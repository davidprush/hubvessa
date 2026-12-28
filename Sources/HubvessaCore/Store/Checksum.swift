// SHA-256 for attachments, read in pieces so large files stay out of memory.
import Foundation
extension String { public func or(_ t: String) -> String { isEmpty ? t : self } }
import CryptoKit

public enum Checksum {
    public static func of(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
    public static func of(file: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: file); defer { try? h.close() }
        var s = SHA256()
        while let d = try h.read(upToCount: 1 << 20), !d.isEmpty { s.update(data: d) }
        return s.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
public enum FileName {
    /// A name that is safe to create in a folder: no path, no leading dot, no control characters.
    public static func safe(_ s: String) -> String {
        var t = String(s.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespaces)
        while t.hasPrefix(".") { t.removeFirst() }
        while t.utf8.count > 200 { t.removeFirst() }
        return t.isEmpty ? "file" : t
    }
}
