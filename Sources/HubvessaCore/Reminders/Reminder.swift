// Reminders stored in hub/reminders/reminders.json on HubMachine.
import Foundation

public struct Reminder: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var at: Double
    public var script: String?
    public var link: String?
    public var done: Bool

    public init(id: String = UUID().uuidString, title: String, at: Double, script: String? = nil, link: String? = nil, done: Bool = false) {
        self.id = id
        self.title = title
        self.at = at
        self.script = script?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.link = link?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.done = done
    }
}

public struct ReminderAction: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case list, add, remove, toggle }
    public var kind: Kind
    public var reminder: Reminder?
    public var id: String?
    public var done: Bool?

    public init(_ kind: Kind, reminder: Reminder? = nil, id: String? = nil, done: Bool? = nil) {
        self.kind = kind
        self.reminder = reminder
        self.id = id
        self.done = done
    }
}

public struct ReminderStore: Sendable {
    public let root: URL
    public init(_ hubRoot: URL) { self.root = hubRoot }
    public var folder: URL { root.appending(path: "reminders") }
    public var file: URL { folder.appending(path: "reminders.json") }

    /// Read-only list. Never creates folders or files when none exist.
    public func list() -> [Reminder] {
        guard let data = try? Data(contentsOf: file),
              let items = try? JSONDecoder().decode([Reminder].self, from: data) else { return [] }
        return Self.sorted(items)
    }

    public func add(_ r: Reminder) throws -> [Reminder] {
        let title = r.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw HubError("A reminder needs a title.") }
        var item = r
        item.title = title
        item.script = r.script?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        item.link = r.link?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        var all = list().filter { $0.id != item.id }
        all.append(item)
        let ordered = Self.sorted(all)
        try save(ordered)
        return ordered
    }

    public func remove(_ id: String) throws -> [Reminder] {
        let ordered = Self.sorted(list().filter { $0.id != id })
        try save(ordered)
        return ordered
    }

    public func toggle(_ id: String, done: Bool? = nil) throws -> [Reminder] {
        var all = list()
        guard let idx = all.firstIndex(where: { $0.id == id }) else {
            throw HubError("That reminder was not found.")
        }
        all[idx].done = done ?? !all[idx].done
        let ordered = Self.sorted(all)
        try save(ordered)
        return ordered
    }

    public func answer(_ action: ReminderAction) throws -> [Reminder] {
        switch action.kind {
        case .list: return list()
        case .add:
            guard let r = action.reminder else { throw HubError("There was no reminder to store.") }
            return try add(r)
        case .remove:
            guard let id = action.id, !id.isEmpty else { throw HubError("There was no reminder to remove.") }
            return try remove(id)
        case .toggle:
            guard let id = action.id, !id.isEmpty else { throw HubError("There was no reminder to update.") }
            return try toggle(id, done: action.done)
        }
    }

    private func save(_ items: [Reminder]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(items)
        try data.write(to: file, options: .atomic)
    }

    private static func sorted(_ items: [Reminder]) -> [Reminder] {
        items.sorted {
            if $0.at != $1.at { return $0.at < $1.at }
            return $0.id < $1.id
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
