// The consolidated Fleet tab: Telemetry | 3D view | Graph, with a unified ⓘ info popover.
import SwiftUI
import HubvessaCore

struct FleetSide: View {
    @ObservedObject var m: AppModel
    var body: some View {
        switch m.fleetSegment {
        case .telemetry: TelemetrySide(m: m)
        case .view3D: View3DSide(m: m)
        case .graph: GraphSide(m: m)
        }
    }
}

struct FleetStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Segments(FleetSegment.allCases.map(\.title), m.fleetSegment.rawValue) { m.fleetSegment = FleetSegment(rawValue: $0) ?? .telemetry }
        switch m.fleetSegment {
        case .telemetry: TelemetryStrip(m: m)
        case .view3D: View3DStrip(m: m)
        case .graph: GraphStrip(m: m)
        }
        InfoButton("fleet", label: "Fleet", m: m) {
            InfoSection("WHAT TELEMETRY READS") {
                Para("Telemetry reads CPU, memory, swap (with the 2 GB cap), builds, soak records, and recent activity on \(HubNames.machine), plus local CPU and memory on this Mac.")
            }
            Divider()
            InfoSection("WHAT ISN'T COLLECTED") {
                Para("Telemetry is strictly read-only and never changes the desk Macs. Other desk Macs are not read unless something is installed there, and no local models run on \(HubNames.machine).")
            }
            Divider()
            InfoSection("3D VIEW & GRAPH") {
                Para("3D view and Graph are read-only visual maps of the hub, projects, processes, rules, skills, and bots. Selecting or opening a node only navigates to that tab and changes nothing on \(HubNames.machine).")
            }
        }
    }
}

struct FleetTab: View {
    @ObservedObject var m: AppModel
    var body: some View {
        switch m.fleetSegment {
        case .telemetry: TelemetryTab(m: m)
        case .view3D: View3DTab(m: m)
        case .graph: GraphTab(m: m)
        }
    }
}
