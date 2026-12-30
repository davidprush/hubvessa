// The consolidated Records tab: History | Files, with a unified ⓘ info popover.
import SwiftUI
import HubvessaCore

struct RecordsSide: View {
    @ObservedObject var m: AppModel
    var body: some View {
        switch m.recordsSegment {
        case .history: HistorySide(m: m)
        case .files: FilesSide(m: m)
        }
    }
}

struct RecordsStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Segments(RecordsSegment.allCases.map(\.title), m.recordsSegment.rawValue) { m.recordsSegment = RecordsSegment(rawValue: $0) ?? .history }
        switch m.recordsSegment {
        case .history: HistoryStrip(m: m)
        case .files: FilesStrip(m: m)
        }
        InfoButton("records", label: "Records", m: m) {
            InfoSection("HISTORY · APPEND-ONLY") {
                Para("History is append-only and read-only. Past entries on \(HubNames.machine) are never rewritten or removed.")
            }
            Divider()
            InfoSection("FILES · READ-ONLY & SHA-256") {
                Para("Files on \(HubNames.machine) are read-only here. Every download is verified against its SHA-256 checksum before saving to your Downloads folder.")
            }
        }
    }
}

struct RecordsTab: View {
    @ObservedObject var m: AppModel
    var body: some View {
        switch m.recordsSegment {
        case .history: HistoryTab(m: m)
        case .files: FilesTab(m: m)
        }
    }
}
