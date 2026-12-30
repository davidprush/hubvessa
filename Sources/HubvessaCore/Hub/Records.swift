// Everything the Roadmap, Today, History, Rules and Skills tabs show, read from HubMachine in one go.
import Foundation

public struct Records: Codable, Equatable, Sendable {
    public var roadmaps: [Roadmap] = [], days: [Day] = [], history: [Entry] = [], entries = 0, logs: [String] = [], rules: Rules?, skills: [Skill] = [], proposals: [Proposal] = [], scripts: [HubScript] = [], reminders: [Reminder] = []
    public init(roadmaps: [Roadmap] = [], days: [Day] = [], history: [Entry] = [], entries: Int = 0, logs: [String] = [], rules: Rules? = nil, skills: [Skill] = [], proposals: [Proposal] = [], scripts: [HubScript] = [], reminders: [Reminder] = []) {
        self.roadmaps = roadmaps; self.days = days; self.history = history; self.entries = entries; self.logs = logs; self.rules = rules; self.skills = skills; self.proposals = proposals; self.scripts = scripts; self.reminders = reminders
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        roadmaps = try c.decodeIfPresent([Roadmap].self, forKey: .roadmaps) ?? []
        days = try c.decodeIfPresent([Day].self, forKey: .days) ?? []
        history = try c.decodeIfPresent([Entry].self, forKey: .history) ?? []
        entries = try c.decodeIfPresent(Int.self, forKey: .entries) ?? 0
        logs = try c.decodeIfPresent([String].self, forKey: .logs) ?? []
        rules = try c.decodeIfPresent(Rules.self, forKey: .rules)
        skills = try c.decodeIfPresent([Skill].self, forKey: .skills) ?? []
        proposals = try c.decodeIfPresent([Proposal].self, forKey: .proposals) ?? []
        scripts = try c.decodeIfPresent([HubScript].self, forKey: .scripts) ?? []
        reminders = try c.decodeIfPresent([Reminder].self, forKey: .reminders) ?? []
    }
    static func read(_ h: HubFolder, _ s: MessageStore) throws -> Records {
        var r = Records(); r.roadmaps = Roadmap.read(h); r.days = Day.read(h); r.rules = Rules.read(h); r.skills = Skill.read(h); r.proposals = Proposal.read(h); r.scripts = HubScript.read(h); r.reminders = ReminderStore(h.root).list(); r.logs = Entry.logs(h)
        let all = try Entry.read(h, s); r.entries = all.count; r.history = Array(all.prefix(Entry.most))
        return r
    }
    /// Changes only when something in it does.
    var mark: String { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]; return (try? e.encode(self)).map(Checksum.of) ?? "" }
}
