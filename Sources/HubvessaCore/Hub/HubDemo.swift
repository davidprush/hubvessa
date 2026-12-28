// Made-up hub records for pictures and checks. No real project, person, Mac or file appears here.
import Foundation

extension Demo {
    public static let day = Date(timeIntervalSince1970: 1_798_120_800)
    static func at(_ back: Int, _ h: Int, _ m: Int, _ day: Date) -> Date { Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Calendar.current.date(byAdding: .day, value: -back, to: day)!)! }
    /// Fills an empty folder with hub/ and sources.json.
    public static func fillHub(_ base: URL, day: Date = Demo.day) throws {
        let fm = FileManager.default, iso = ISO8601DateFormatter()
        func put(_ p: String, _ t: String, _ d: Date) throws { let u = base.appending(path: p); try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try Data((t + "\n").utf8).write(to: u); try fm.setAttributes([.modificationDate: d], ofItemAtPath: u.path) }
        func name(_ back: Int) -> String { let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: at(back, 12, 0, day)); return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!) }
        func short(_ back: Int) -> String { at(back, 12, 0, day).formatted(Date.FormatStyle(locale: Locale(identifier: "en_US")).month(.abbreviated).day()) }
        for (v, back, notes) in [("2.1.0", 0, ["Seed Shelf released", "Planner plan drafted", "Rain Log is being watched"]), ("2.0.3", 1, ["Watering chart corrected"]), ("2.0.0", 3, ["Three projects joined into one plan"]), ("1.4.0", 6, ["First shared plan"])] {
            try put("hub/roadmap/Garden-Roadmap-\(v).md", """
                # Garden Roadmap \(v)

                ## Stages
                ### Stage 1 · Sketches
                Status: accepted
                Summary: Draws every bed to scale, so nothing is planted in the shade.
                Depends on: nothing
                Changes data: no
                Models needed: none
                Done when: every bed is drawn and measured.
                - Bed outlines
                - Sun and shade
                - Path widths
                ### Stage 2 · Reading corner
                Status: in progress
                Summary: Shows the plan, the daily list and the weather notes, without changing any of them.
                Depends on: Stage 1 sketches
                Changes data: no
                Models needed: none
                - Plan and daily list
                - Weather history
                - Seed files
                - Live rain gauge
                ### Stage 3 · Bed model
                Status: approved
                Summary: A turning model of the beds.
                Depends on: Stage 2 reading corner
                Changes data: no
                Models needed: none
                - Turn and zoom
                - Choose a bed
                ### Stage 4 · Planting
                Status: later
                Summary: Changes the plan, with approval.
                - Edit with approval
                - Shared roles

                ## Projects
                | Project | State | Last change | Next step |
                | --- | --- | --- | --- |
                | Planner | in progress | \(short(0)) | review the reading corner |
                | Seed Shelf | released | \(short(0)) | watch for a week |
                | Rain Log | soak | \(short(1)) | daily check |
                | Bed Model | plan | \(short(3)) | wait for stage 2 |
                | Tool Shed | ready | \(short(2)) | your release decision |

                ## Notes
                \(notes.map { "- \($0)" }.joined(separator: "\n"))
                """, at(back, 8, 12, day))
        }
        try put("hub/roadmap/garden-stages.csv", "stage,title\n1,Sketches\n2,Reading corner\n3,Bed model\n4,Planting", at(0, 8, 12, day))
        try put("hub/roadmap/watering-chart.md", "# Watering chart (made-up)\n\nTomatoes every second day. Rosemary once a week.", at(1, 17, 40, day))
        func plan(_ back: Int, _ items: [String], _ rest: String = "") throws { try put("hub/plans/daily/\(name(back)).md", "# Plan for \(name(back))\n\n## Plan\n\(items.map { "- \($0)" }.joined(separator: "\n"))\n\(rest)", at(back, 8, 0, day)) }
        try plan(3, ["[x] Measure the beds · done 9:10 AM", "[x] Order cedar · done 2:00 PM"]); try plan(2, ["[x] Draw the paths · done 10:00 AM", "[x] Rain check · done 5:00 PM"])
        try plan(1, ["[x] Label the seeds · done 9:30 AM", "[x] Rain check · done 5:05 PM", "[ ] Sharpen the spade · low"])
        try plan(0, ["[x] Morning rain check · done 8:05 AM", "[x] Read the sketch notes · done 8:20 AM", "[x] Answer the cedar question · done 8:40 AM", "[ ] Review the reading corner · high", "[ ] Choose where the bench goes · decision", "[ ] Write one line for the done criterion · decision", "[ ] Look at Seed Shelf · medium", "[ ] Evening notes · low"], """

            ## Decisions waiting
            - Where the bench goes
            - The done criterion for stage 2

            ## Waiting on \(HubNames.bot)
            - Reuse map for the seed shelf
            - Weather summary

            ## Note
            The sketches are ready for review. Nothing has been planted yet.

            ## Log
            - 8:05 Rain check finished
            - 8:40 Cedar chosen
            - 8:48 Second sheet asked for
            """)
        try plan(-1, ["[ ] Plan review · medium"])
        let events: [(Int, Int, Int, String, String, String, String, String, [String])] = [
            (6, 11, 0, "All", "roadmap", "Garden Roadmap 1.4.0 recorded", HubNames.bot, "The first shared plan.", ["Roadmap 1.4.0"]), (4, 9, 30, "Tool Shed", "check", "Independent check passed", "Checker", "Every hinge was tried twice.", []),
            (3, 13, 7, "All", "standard", "Labels use both names", "Sam", "The common and the botanical name go on every label.", ["Rule · labels"]), (2, 16, 16, "Rain Log", "soak", "Week-long watch started", "Sam", "The gauge is read every morning.", []),
            (2, 18, 15, "Seed Shelf", "check", "Checked with caveats", "Checker", "Two drawers stick in wet weather.", []), (1, 22, 4, "Planner", "decision", "One sheet per bed", "Sam", "Each bed gets its own sheet.", ["Message · 10:04 PM"]),
            (1, 10, 0, "Rain Log", "soak", "Daily check: no gaps", "Checker", "Seven readings, none missing.", []), (0, 7, 30, "Seed Shelf", "release", "Seed Shelf 1.0.2 published", HubNames.bot, "Drawers no longer stick.", ["Roadmap 2.1.0"]),
            (0, 8, 30, "Planner", "plan", "Reading corner drafted", HubNames.bot, "Four stages, one at a time.", ["Roadmap 2.1.0 · Planner"]), (0, 8, 43, "Planner", "rule", "No sprays in the greenhouse", "Sam", "The greenhouse stays free of sprays, in every stage.", ["Message · 8:43 AM", "Roadmap 2.1.0", "Rule · greenhouse"])]
        try put("hub/history/history.jsonl", try events.map { e in let o: [String: Any] = ["when": iso.string(from: at(e.0, e.1, e.2, day)), "project": e.3, "kind": e.4, "event": e.5, "by": e.6, "text": e.7, "links": e.8]; return String(decoding: try JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]), as: UTF8.self) }.joined(separator: "\n"), at(0, 8, 43, day))
        try put("hub/rules/rules.md", """
            # Garden rules

            ## Hard rule
            Rule: No sprays shall ever be used in the greenhouse.
            Why: The greenhouse stays safe for bees. Pests are picked off by hand.

            ## Standing rules
            | Rule | What it means | Set |
            | --- | --- | --- |
            | One sheet per bed | Each bed has its own sheet | \(short(1)) |
            | Both names on labels | Common and botanical | \(short(3)) |
            | Rain check every morning | Before anything is watered | \(short(6)) |
            | Tools go back clean | Wiped and hung up | \(short(4)) |
            | Sketch first | Nothing is planted without a sketch | \(short(3)) |

            ## Approval gates
            | Gate | Waits for | If no answer |
            | --- | --- | --- |
            | Change the plan | Sam | stays waiting |
            | Order more than one tree | Sam | stays waiting |
            | Publish a release | Sam | stays waiting |
            | Lend a tool | Sam | stays waiting |

            ## Deny rules
            | Rule | Why |
            | --- | --- |
            | Sprays in the greenhouse | hard rule |
            | Digging near the pipes | safety |
            | Deleting history entries | append-only |

            ## Who may approve
            | Question | Answer |
            | --- | --- |
            | Approves gated changes | Sam only |
            | Can propose a change | \(HubNames.bot) |
            | Can approve | no bot |

            ## Source
            Set by Sam in Messages and recorded in History.
            """, at(0, 8, 43, day))
        for (id, title, used, back, about) in [("labels", "Label a plant", "\(HubNames.bot), Builders", 1, "Writes one label with both names, the date and the bed. It asks before a name is guessed."), ("rain-check", "Morning rain check", HubNames.bot, 0, "Reads the gauge, compares it with yesterday and says which beds need water."), ("bed-sheet", "Draw a bed sheet", "Builders", 3, "Draws one bed to scale with sun, shade and path widths."), ("release-shelf", "Release a shelf", "Builders, Checker", 2, "Checks every drawer, then writes the release note."), ("seed-search", "Search the seed list", "\(HubNames.bot), Checker", 4, "Finds a seed by any word in its note, with plain full-text search.")] {
            try put("hub/skills/\(id)/SKILL.md", "---\nname: \(id)\ntitle: \(title)\ndescription: \(about)\nlibrary: shared\nused by: \(used)\nchanged: \(short(back))\nchanged by: Sam asked for it\nversion: 3\n---\n# \(title)\n\n\(about)", at(back, 9, 0, day))
            try put("hub/skills/\(id)/CHANGES.md", "# Changes\n- v3 · \(short(back)) · shorter steps\n- v2 · \(short(back + 2)) · asks before guessing\n- v1 · \(short(back + 4)) · first shared version", at(back, 9, 0, day))
        }
        try put("hub/skills/proposals.md", "# Proposed changes\n\n| Proposal | From | When | State |\n| --- | --- | --- | --- |\n| Add frost dates to the bed sheet | \(HubNames.bot) | \(short(0)), 9:03 AM | waiting |", at(0, 9, 3, day))
        try put("hub/projects/planner/reading-corner.md", "# Reading corner (made-up)\n\nThe bench faces south. Marigolds go along the path.", at(0, 8, 30, day)); try put("hub/projects/seed-shelf/release-note.md", "# Seed Shelf 1.0.2\n\nDrawers no longer stick in wet weather.", at(0, 7, 30, day))
        try put("hub/downloads/seed-list.csv", "seed,bed\nmarigold,2\ntomato,1", at(2, 9, 0, day)); try put("sources.json", "{\"desks\":[\"Demo Desk Left\",\"Demo Desk Right\"]}", at(0, 8, 0, day))
        // Made-up proposals for pictures. They wait beside the hub; the roadmap and plans are not changed.
        let store = ProposalStore(base)
        if let road = store.targets().first(where: { $0.path.hasPrefix("roadmap/") }), let t = try? store.read(road.path),
           let line = t.text.components(separatedBy: "\n").first(where: { $0.hasPrefix("Summary: A turning model") }) {
            try store.propose(path: road.path, kind: .replace, before: line, after: "Summary: A turning model of the beds, with sun and shade.", why: "Say what the model shows.", from: HubNames.bot, at: at(0, 9, 12, day).timeIntervalSince1970)
        }
        if let plan = store.targets().last(where: { $0.path.hasPrefix("plans/") }) {
            try store.propose(path: plan.path, kind: .add, before: "", after: "- [ ] Water the seedlings · low", why: "Add the evening watering.", from: HubNames.bot, at: at(0, 9, 30, day).timeIntervalSince1970)
        }
    }
    public static func reading(_ day: Date = Demo.day) -> Reading { Reading(at: day.timeIntervalSince1970, cpu: 0.18, memory: 0.46, memoryTotal: 16 << 30, swap: 0, swapTotal: 0) }
    @Sendable public static func telemetry(_ h: HubFolder) -> Telemetry {
        let now = day.timeIntervalSince1970; var t = Telemetry(now: Reading(at: now, cpu: 0.57, memory: 0.61, memoryTotal: 16 << 30, swap: 451 << 20, swapTotal: 2 << 30))
        func job(_ n: String, _ k: String, _ s: String, _ ago: Double, _ long: Double?) -> Job { Job(id: "\(n)\(ago)", name: n, kind: k, state: s, started: now - ago, ended: long.map { now - ago + $0 }) }
        t.jobs = [job("planner", "tests", "running", 90, nil), job("seed-shelf", "DMG", "done", 1500, 240), job("seed-shelf", "tests", "done", 2400, 300), job("rain-log", "build", "exit 1", 5400, 60), job("rain-log", "build", "done", 7200, 200), job("tool-shed", "tests", "done", 86000, 200)]
        t.soaks = [Soak(id: "a", name: "rain-soak.log", project: "rain-log", state: "recording", last: "day 5: reading stored, no gap", changed: now - 120), Soak(id: "b", name: "shelf-soak.log", project: "seed-shelf", state: "ended", last: "7 days finished", changed: now - 90000)]
        func used(_ i: Int, _ rise: Double) -> Int { let slow = max(0, sin(Double(i) / 9)) * rise, quick = 0.06 * sin(Double(i) / 2.3); return Int((0.42 + slow + quick) * 1_073_741_824) }
        for i in 0..<92 { t.swap.append(Sample(at: now - Double(96 - i) * 900, used: used(i, 0.3))) }
        for i in 1..<60 { t.swap.append(Sample(at: now - Double(60 - i) * 60, used: used(i, 0.05))) }
        t.swap.append(Sample(at: now, used: 451 << 20))
        t.swap.sort { $0.at < $1.at }; t.desks = h.sources.desks
        return t
    }
}
