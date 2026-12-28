// Puts the helper that comes with the app on the hub's Mac. The copy is checked before it is used and the earlier one is kept.
import Foundation

public struct HelperFile: Sendable {
    public let data: Data, sha256: String
    public init(_ u: URL) throws { guard let d = try? Data(contentsOf: u) else { throw HubError("The helper is missing from this copy of Hubvessa.") }; data = d; sha256 = Checksum.of(d) }
    /// The one in the app, or beside a program that was built from source.
    public static func inApp(_ env: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        let exe = Bundle.main.executableURL?.resolvingSymlinksInPath(), f = [env["HUBVESSA_HELPER"].map { URL(fileURLWithPath: $0) }, exe.map { $0.deletingLastPathComponent().deletingLastPathComponent().appending(path: "Helpers/hubvessactl") }, exe.map { $0.deletingLastPathComponent().appending(path: "hubvessactl") }]
        return f.compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
    public struct Placed: Equatable, Sendable { public var changed: Bool, kept: String?, version: String }
    /// The new file is written beside the old one, compared by SHA-256 and started once. Only then does it take the old one's place.
    public func install(_ s: HubShell, at path: String = Address.usualHelper) async throws -> Placed {
        let out = try await s.run("""
            set -e; umask 077; d=\(HubShell.path(path)); mkdir -p "$(dirname "$d")"; t="$d.new-$$"; trap 'rm -f "$t"' EXIT; cat > "$t"
            sum() { /usr/bin/shasum -a 256 "$1" | cut -d' ' -f1; }
            [ "$(sum "$t")" = \(sha256) ] || { echo "The helper did not arrive whole, so nothing was changed." >&2; exit 9; }
            if [ -e "$d" ] && [ "$(sum "$d")" = \(sha256) ]; then echo "same"; echo "-"; "$d" version; exit 0; fi
            chmod 755 "$t"; v="$("$t" version)" || { echo "The new helper does not run on that Mac, so nothing was changed." >&2; exit 9; }
            k=-; if [ -e "$d" ]; then k="$d.backup-$(sum "$d" | cut -c1-12)"; [ -e "$k" ] || cp -p "$d" "$k"; fi
            mv -f "$t" "$d"; [ "$(sum "$d")" = \(sha256) ] || { echo "The helper on that Mac does not match." >&2; exit 9; }
            echo "placed"; echo "$k"; echo "$v"
            """, input: data)
        let l = out.split(separator: "\n").map(String.init); guard l.count == 3 else { throw HubError("The helper's Mac gave an unexpected answer.") }
        return Placed(changed: l[0] == "placed", kept: l[1] == "-" ? nil : l[1], version: l[2])
    }
}
