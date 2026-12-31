// What the Settings tab changes.
import SwiftUI
import AppKit
import HubvessaCore

extension AppModel {
    /// Uses the address as it now stands, dropping the old connection first.
    func reconnect() {
        savePrefs(); round += 1; hubLink?.close(); hub = connect(prefs.address)
        link = .looking; snap = Snapshot(); loaded = ""; seen = nil; found = nil; helperUpdateAttempted = false; helperNotice = nil; forgetHub()
        Task { await refresh(); await lookAtHub() }
    }
    func setWay(_ w: Preferences.Way) { guard w != prefs.way else { return }; prefs.way = w; reconnect() }
    func pickNearby(_ h: String) { prefs.localHost = h; reconnect() }
    func chooseFolder() { let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false; o.canCreateDirectories = true; o.prompt = "Use folder"; if o.runModal() == .OK, let u = o.url { prefs.downloads = u.path; savePrefs() } }
    func toggleNotify() { prefs.notify.toggle(); savePrefs() }
    func look() { if finder == nil { finder = Finder { [weak self] in self?.nearby = $0 } }; finder?.start() }
    var folderName: String { prefs.folder.pathComponents.suffix(2).filter { $0 != "/" }.joined(separator: " / ") }
}

/// Lists Macs on this network that allow Remote Login, by their .local names.
@MainActor final class Finder: NSObject, @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate {
    private let browser = NetServiceBrowser(), report: ([String]) -> Void
    private var services: [NetService] = [], names: [String: String] = [:], on = false
    init(_ r: @escaping ([String]) -> Void) { report = r; super.init(); browser.delegate = self }
    func start() { guard !on else { return }; on = true; browser.searchForServices(ofType: "_ssh._tcp.", inDomain: "local.") }
    private func tell() { report(Set(names.values).sorted { $0.localizedStandardCompare($1) == .orderedAscending }) }
    func netServiceBrowser(_ b: NetServiceBrowser, didFind s: NetService, moreComing: Bool) { services.append(s); s.delegate = self; s.resolve(withTimeout: 5) }
    func netServiceBrowser(_ b: NetServiceBrowser, didRemove s: NetService, moreComing: Bool) { services.removeAll { $0.name == s.name }; names[s.name] = nil; tell() }
    func netServiceBrowser(_ b: NetServiceBrowser, didNotSearch e: [String: NSNumber]) { on = false }
    func netServiceDidResolveAddress(_ s: NetService) { if let h = s.hostName { names[s.name] = h.hasSuffix(".") ? String(h.dropLast()) : h; tell() } }
}
