// Hubvessa --self-check: what is in this copy of the app, then the helper's own check. No window is opened and no hub in use is touched.
import Foundation
import MachO
import HubvessaCore

public enum AppCheck {
    public static func run() async -> [SetupStep] {
        let b = Bundle.main, v = b.infoDictionary?["CFBundleShortVersionString"] as? String ?? "none"; var s = [SetupStep("App", "\(v), \(Tab.allCases.count) tabs, \(Preferences.Look.allCases.count) looks", v == HelperVersion.current && Tab.allCases.count == 14)]
        let web = (0..<_dyld_image_count()).compactMap { _dyld_get_image_name($0).map { String(cString: $0) } }.filter { $0.contains("/WebKit.framework/") }; s.append(SetupStep("No web view", web.isEmpty ? "WebKit is not loaded" : web[0], web.isEmpty))
        let want = ["LICENSE", "NOTICE", "LICENSES/Portora-MIT.txt", "README.md", "OPEN-ANYWAY.md", "AppIcon.icns"], gone = want.filter { !FileManager.default.fileExists(atPath: b.bundleURL.appending(path: "Contents/Resources/\($0)").path) }; s.append(SetupStep("Papers", gone.isEmpty ? "licence, notice and guides are inside" : "missing: " + gone.joined(separator: ", "), gone.isEmpty))
        if let h = HelperFile.inApp(), let t = try? await HubShell(.onThisMac()).run(HubShell.quoted(h.path) + " version") { let n = t.trimmingCharacters(in: .whitespacesAndNewlines); s.append(SetupStep("Helper inside", n, n.contains(HelperVersion.current))) } else { s.append(SetupStep("Helper inside", "missing", false)) }
        return await s + SelfCheck.hub()
    }
}
