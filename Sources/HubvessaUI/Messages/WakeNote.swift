// What the window says about waking Strategist. It says it is on only when HubMachine reported that.
import HubvessaCore

struct WakeNote: Equatable {
    let tone: Tone, text: String
    init(_ w: Wake?, _ link: LinkState) {
        guard link == .online else { tone = .muted; text = "Live wake can't be checked until HubMachine is connected."; return }
        switch w {
        case .on: tone = .good; text = "Live wake is on. Strategist is woken as soon as a message is stored."
        case .failing: tone = .warn; text = "Live wake is set up, but its last run failed. Strategist may not be woken."
        case .off: tone = .warn; text = "Live wake is off. Messages wait until Strategist looks."
        case .unknown, nil: tone = .muted; text = "Live wake status is not known. HubMachine did not report it."
        }
    }
}
extension AppModel {
    var wakeNote: WakeNote { WakeNote(wake, link) }
    var wakeStep: String { online && wake == .off ? "3. Strategist finds it the next time it looks." : "3. The webhook wakes Strategist right away." }
}
