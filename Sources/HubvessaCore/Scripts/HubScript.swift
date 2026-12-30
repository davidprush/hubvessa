// Shell scripts kept in hub/scripts/ on HubMachine. Read only.
import Foundation

public struct HubScript: Codable, Equatable, Identifiable, Sendable {
    public var name: String
    public var path: String
    public var language: CodeLanguage
    public var body: String
    public var changed: Double
    public var sha256: String
    public var id: String { path }

    public init(name: String, path: String, language: CodeLanguage, body: String, changed: Double = 0, sha256: String = "") {
        self.name = name
        self.path = path
        self.language = language
        self.body = body
        self.changed = changed
        self.sha256 = sha256
    }

    static func read(_ h: HubFolder) -> [HubScript] {
        let files = ((try? h.list("scripts"))?.files ?? [])
            .filter { f in
                let l = f.name.lowercased()
                return l.hasSuffix(".zsh") || l.hasSuffix(".sh")
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return files.compactMap { f in
            guard let body = h.text(f.path) else { return nil }
            let lang: CodeLanguage = f.name.lowercased().hasSuffix(".zsh") ? .zsh : .shell
            return HubScript(
                name: f.name,
                path: f.path,
                language: lang,
                body: body,
                changed: f.changed,
                sha256: f.sha256 ?? Checksum.of(Data(body.utf8))
            )
        }
    }
}
