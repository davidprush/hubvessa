// Keeps the hub's helper as new as the one this app carries, when the two speak the same protocol.
import Foundation
import HubvessaCore

extension AppModel {
    /// On the first connection, and after this app is updated, an older helper on the hub is replaced. The earlier one is kept beside it.
    func considerHelperUpdate() async {
        guard online, !helperUpdateBusy, !helperUpdateAttempted, !access.monitoring else { return }
        switch HelperUpdate.standing(hub: helperVersion) {
        case .older:
            helperUpdateAttempted = true
            helperUpdateBusy = true
            defer { helperUpdateBusy = false }
            await updateHubHelper()
        case .same, .newer, .unknown:
            if helperNotice != nil { helperNotice = nil }
        }
    }

    /// Uses the existing helper-update path. A failure leaves a notice in Settings.
    func updateHubHelper() async {
        do {
            if access.monitoring { throw HubError("This Mac is a read-only monitor.") }
            let version: String
            if let helperUpdater { version = try await helperUpdater() }
            else {
                guard let u = HelperFile.inApp() else { throw HubError("The helper is missing from this copy of Hubvessa.") }
                let placed = try await HelperFile(u).install(HubShell(place.address), at: prefs.helper)
                version = placed.version
            }
            helperVersion = version
            helperNotice = nil
            if HelperUpdate.standing(hub: version) == .older {
                helperNotice = HelperUpdate.notice(hub: version, reason: "the helper on the hub is still \(version).")
            }
        } catch {
            helperNotice = HelperUpdate.notice(hub: helperVersion, reason: error.localizedDescription)
        }
    }
}
