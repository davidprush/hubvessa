// hubvessa:// links. Reading one never changes anything.
import Foundation

public enum DeepLink: Equatable, Sendable {
    case files(path: String, folder: Bool)
    case tab(String, segment: String?)
    case knowledge(String, name: String?)
    case roadmap(version: String?, stage: String?)
    case message(String)

    public static func segments(of tab: String) -> [String] {
        switch tab {
        case "plan": ["today", "roadmap", "planning"]
        case "records": ["history", "files"]
        case "fleet": ["telemetry", "3d", "graph"]
        case "knowledge": ["rules", "skills", "scripts"]
        default: []
        }
    }
    public static let tabs = ["messages", "plan", "projects", "records", "fleet", "knowledge", "settings"]

    public static func parse(_ u: URL) -> DeepLink? { parse(u.relativeString) }

    public static func parse(_ s: String) -> DeepLink? {
        guard !s.isEmpty, s.utf8.count <= 2048, !bad(s) else { return nil }
        guard let range = s.range(of: "://"), s[..<range.lowerBound].lowercased() == "hubvessa" else { return nil }
        var rest = String(s[range.upperBound...])
        var fragment: String?
        if let i = rest.firstIndex(of: "#") {
            fragment = String(rest[rest.index(after: i)...])
            rest = String(rest[..<i])
        }
        // Queries never ask for an action; they are ignored.
        if let i = rest.firstIndex(of: "?") { rest = String(rest[..<i]) }
        guard !rest.isEmpty, !rest.contains("@"), !rest.contains(":") else { return nil }
        let trailing = rest.hasSuffix("/")
        if trailing { rest.removeLast() }
        let raw = rest.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard let host = raw.first, !host.contains("%"), host == host.lowercased(), raw.count <= 64 else { return nil }
        var parts: [String] = []
        for p in raw.dropFirst() {
            guard let d = decode(p) else { return nil }
            parts.append(d)
        }
        var stage: String?
        if let fragment, !fragment.isEmpty {
            guard let d = decode(fragment) else { return nil }
            stage = d
        }
        if host == "files" {
            guard stage == nil else { return nil }
            guard !parts.contains(where: HubFolder.isPrivate) else { return nil }
            return .files(path: parts.joined(separator: "/"), folder: trailing || parts.isEmpty)
        }
        if host == "roadmap" {
            guard parts.count <= 1, fragment == nil || !parts.isEmpty || stage == nil else { return nil }
            return .roadmap(version: parts.first, stage: stage)
        }
        var tab = host, sub = parts
        if host == "tab" {
            if parts.isEmpty { return nil }
            tab = parts[0]; sub = Array(parts.dropFirst())
        }
        guard tabs.contains(tab) else { return nil }
        if tab == "plan", sub.first == "roadmap" {
            guard sub.count <= 2 else { return nil }
            if stage != nil, sub.count < 2 { return nil }
            return .roadmap(version: sub.count == 2 ? sub[1] : nil, stage: stage)
        }
        guard stage == nil else { return nil }
        if tab == "knowledge" {
            if host == "knowledge" || sub.count == 2 {
                guard sub.count <= 2 else { return nil }
                if sub.isEmpty { return .tab("knowledge", segment: nil) }
                guard segments(of: "knowledge").contains(sub[0]) else { return nil }
                if sub.count == 2 {
                    if sub[0] != "rules", HubFolder.isPrivate(sub[1]) { return nil }
                    return .knowledge(sub[0], name: sub[1])
                }
                return host == "knowledge" ? .knowledge(sub[0], name: nil) : .tab("knowledge", segment: sub[0])
            }
        }
        if tab == "messages", sub.count == 1, host == "messages" { return .message(sub[0]) }
        if sub.isEmpty { return .tab(tab, segment: nil) }
        guard sub.count == 1 else { return nil }
        var seg = sub[0]
        if tab == "fleet", seg == "view3d" { seg = "3d" }
        guard segments(of: tab).contains(seg) else { return nil }
        return .tab(tab, segment: seg)
    }

    private static func bad(_ s: String) -> Bool {
        s.contains("\\") || s.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }
    }

    private static func decode(_ p: String) -> String? {
        guard !p.isEmpty else { return nil }
        let l = p.lowercased()
        for t in ["%2e", "%2f", "%5c", "%00", "%25"] where l.contains(t) { return nil }
        guard let d = p.removingPercentEncoding, !d.isEmpty, !bad(d), !d.contains("/"), d != ".", d != ".." else { return nil }
        return d
    }

    public static func encode(_ p: String) -> String {
        var ok = CharacterSet.alphanumerics
        // Keep non-ASCII letters encoded so every link is plain ASCII; dots inside a name stay readable.
        ok = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let pieces = p.split(separator: ".", omittingEmptySubsequences: false).map { String($0).addingPercentEncoding(withAllowedCharacters: ok) ?? String($0) }
        return pieces.joined(separator: ".")
    }

    public static func files(_ path: String, folder: Bool = false) -> String {
        if path.isEmpty { return "hubvessa://files/" }
        return "hubvessa://files/" + path.split(separator: "/").map { encode(String($0)) }.joined(separator: "/") + (folder ? "/" : "")
    }
    public static func knowledge(_ kind: String, _ name: String) -> String { "hubvessa://knowledge/" + kind + "/" + encode(name) }
    public static func roadmap(_ version: String, stage: String? = nil) -> String {
        "hubvessa://roadmap/" + encode(version) + (stage.map { "#" + encode($0) } ?? "")
    }
}
