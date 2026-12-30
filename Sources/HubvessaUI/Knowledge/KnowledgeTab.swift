// The consolidated Knowledge tab: Rules | Skills, with a unified ⓘ info popover (keeping HARD RULE on canvas).
import SwiftUI
import HubvessaCore

struct KnowledgeSide: View {
    @ObservedObject var m: AppModel
    var body: some View {
        switch m.knowledgeSegment {
        case .rules: RulesSide(m: m)
        case .skills: SkillsSide(m: m)
        case .scripts: ScriptsSide(m: m)
        }
    }
}

struct KnowledgeStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Segments(KnowledgeSegment.allCases.map(\.title), m.knowledgeSegment.rawValue) { m.knowledgeSegment = KnowledgeSegment(rawValue: $0) ?? .rules }
        switch m.knowledgeSegment {
        case .rules: RulesStrip(m: m)
        case .skills: SkillsStrip(m: m)
        case .scripts: ScriptsStrip(m: m)
        }
        InfoButton("knowledge", label: "Knowledge", m: m) {
            InfoSection("RULE ORDER") {
                Para("1. A deny rule blocks.\n2. Otherwise an approval gate waits for you.\n3. Otherwise the action is read-only and allowed.")
            }
            if let s = m.records?.rules?.source, !s.isEmpty {
                Divider()
                InfoSection("RULE SOURCE") {
                    Para(s)
                }
            }
            Divider()
            InfoSection("SKILL CHANGE RULE") {
                Para("Skills change only when you say so. A bot may propose a change; it waits until you approve it.")
            }
        }
    }
}

struct KnowledgeTab: View {
    @ObservedObject var m: AppModel
    var body: some View {
        switch m.knowledgeSegment {
        case .rules: RulesTab(m: m)
        case .skills: SkillsTab(m: m)
        case .scripts: ScriptsTab(m: m)
        }
    }
}
