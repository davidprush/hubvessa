// Whether the hub's helper is older than the one this app carries, and what to say when it cannot be updated.
import Foundation

public enum HelperUpdate {
    public enum Standing: Equatable, Sendable { case older, same, newer, unknown }

    /// Compares dotted versions by number. A helper that does not say its version is from before 2.0.0.
    public static func standing(hub: String?, bundled: String = HelperVersion.current) -> Standing {
        guard let hub, !hub.trimmingCharacters(in: .whitespaces).isEmpty else { return .older }
        let a = parts(hub), b = parts(bundled)
        guard !a.isEmpty, !b.isEmpty else { return .unknown }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x < y { return .older }
            if x > y { return .newer }
        }
        return .same
    }
    static func parts(_ s: String) -> [Int] {
        let t = s.trimmingCharacters(in: .whitespaces)
        let bits = t.split(separator: ".", omittingEmptySubsequences: false)
        guard !bits.isEmpty, bits.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return [] }
        return bits.compactMap { Int($0) }
    }
    public static func notice(hub: String?, bundled: String = HelperVersion.current, reason: String) -> String {
        let was = (hub?.isEmpty == false) ? hub! : "from before 2.0.0"
        return "The hub's helper is \(was), and this app carries \(bundled). It could not be updated: \(reason)"
    }
}
