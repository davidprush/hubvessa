// What the window says about waking the Coordinator. It says it is on only when HubMachine reported that.
import HubvessaCore

struct WakeNote: Equatable {
    let tone: Tone, text: String
    init(_ w: Wake?, _ link: LinkState) {
        guard link == .online else { tone = .muted; text = "Live wake can't be checked until \(HubNames.machine) is connected."; return }
        switch w {
        case .on: tone = .good; text = "Live wake is on. \(HubNames.bot) is woken as soon as a message is stored."
        case .failing: tone = .warn; text = "Live wake is set up, but its last run failed. \(HubNames.bot) may not be woken."
        case .off: tone = .warn; text = "Live wake is off. Messages wait until \(HubNames.bot) looks."
        case .unknown, nil: tone = .muted; text = "Live wake status is not known. \(HubNames.machine) did not report it."
        }
    }
}
extension AppModel {
    var wakeNote: WakeNote { WakeNote(wake, link) }
    var wakeStep: String { online && wake == .off ? "3. \(HubNames.bot) finds it the next time it looks." : "3. The webhook wakes \(HubNames.bot) right away." }
}
