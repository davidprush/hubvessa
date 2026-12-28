// The line at the end of the conversation while the Coordinator is working on something there.
import SwiftUI
import HubvessaCore

struct ActivityRow: View {
    @Environment(\.pal) private var p
    @Environment(\.awake) private var picture
    @Environment(\.accessibilityReduceMotion) private var still
    let activity: Activity
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Group { if picture || still { dot } else { dot.phaseAnimator([1.0, 0.3]) { d, o in d.opacity(o) } animation: { _ in .easeInOut(duration: 1.1) } } }
            (Text("\(HubNames.bot) is working…").font(.ui(12, .semibold)).foregroundStyle(p.tx) + Text(activity.text.isEmpty ? "" : " " + activity.text).font(.ui(12)).foregroundStyle(p.t2)).lineLimit(2).fixedSize(horizontal: false, vertical: true).help(activity.text)
            Spacer(minLength: 0)
        }.padding(.horizontal, 4).padding(.vertical, 5).accessibilityElement(children: .combine)
    }
    private var dot: some View { Circle().fill(p.ac).frame(width: 7, height: 7) }
}
