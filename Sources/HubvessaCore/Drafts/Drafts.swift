// Messages being typed. They are saved on this Mac until HubMachine confirms it has stored them.
import Foundation

public struct Draft: Codable, Equatable, Sendable {
    public struct File: Codable, Equatable, Identifiable, Sendable { public var id = UUID().uuidString, path: String; public init(path: String) { self.path = path }; public var name: String { (path as NSString).lastPathComponent } }
    public var id = UUID().uuidString, text = "", files: [File] = [], decision = false
    /// What was last tried under this id. An unchanged retry keeps the id, so it can never be stored twice.
    public var tried: String?
    public init(text: String = "") { self.text = text }
    public var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && files.isEmpty }
    var mark: String { "\(decision)|\(files.map(\.id).joined(separator: ","))|\(text)" }
    public mutating func willTry() { if let tried, tried != mark { id = UUID().uuidString; for i in files.indices { files[i].id = UUID().uuidString } }; tried = mark }
}
public struct Drafts: Codable, Equatable, Sendable {
    public var by: [String: Draft] = [:]
    public init() {}
}
