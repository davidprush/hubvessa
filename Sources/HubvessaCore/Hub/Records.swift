// Everything the Roadmap, Today, History, Rules and Skills tabs show, read from HubMachine in one go.
import Foundation

public struct Records: Codable, Equatable, Sendable {
    public var roadmaps: [Roadmap] = [], days: [Day] = [], history: [Entry] = [], entries = 0, logs: [String] = [], rules: Rules?, skills: [Skill] = [], proposals: [Proposal] = [], scripts: [HubScript] = [], reminders: [Reminder] = []
    static func read(_ h: HubFolder, _ s: MessageStore) throws -> Records {
        var r = Records(); r.roadmaps = Roadmap.read(h); r.days = Day.read(h); r.rules = Rules.read(h); r.skills = Skill.read(h); r.proposals = Proposal.read(h); r.scripts = HubScript.read(h); r.reminders = ReminderStore(h.root).list(); r.logs = Entry.logs(h)
        let all = try Entry.read(h, s); r.entries = all.count; r.history = Array(all.prefix(Entry.most))
        return r
    }
    /// Changes only when something in it does.
    var mark: String { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]; return (try? e.encode(self)).map(Checksum.of) ?? "" }
}
