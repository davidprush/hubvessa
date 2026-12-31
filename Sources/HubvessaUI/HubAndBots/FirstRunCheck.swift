// An offscreen first-run check for release testing. It uses only the temporary home it is given.
import SwiftUI
import AppKit
import Vision
import HubvessaCore

private struct FirstRunCheckHub: Hub {
    func call(_ q: Request) async throws -> Reply { throw Unreachable("No hub is connected during this check.") }
}

public enum FirstRunCheck {
    @MainActor public static func run() async -> Int32 {
        let env = ProcessInfo.processInfo.environment
        guard let home = env["HOME"], home.hasPrefix("/"), let user = env["HUBVESSA_CHECK_USER"], !user.isEmpty else {
            fputs("The first-run check needs HOME and HUBVESSA_CHECK_USER.\n", stderr); return 2
        }
        let homeURL = URL(fileURLWithPath: home, isDirectory: true)
        let files = LocalFiles(homeURL.appending(path: "Library/Application Support/Hubvessa"))
        let profile = HubProfile.edition()
        HubNames.current = profile
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let m = AppModel(files: files, mac: user + "-Mac", connect: { _ in FirstRunCheckHub() }, profile: profile)
        defer { m.finish() }
        m.greet()
        let initiallyFirstRun = m.welcome == .choose
        let initialProfile = HubNames.current
        let initialMachines = m.machineSetup.machines

        let size = CGSize(width: 1400, height: 820)
        let win = NSWindow(contentRect: NSRect(origin: NSPoint(x: -10000, y: -10000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        // On screen is not needed; the window is never shown.
        let host = NSHostingView(rootView: RootView(m).frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        win.contentView = host
        defer { win.contentView = nil }

        func accessible(_ o: Any, _ depth: Int = 0) -> [String] {
            guard depth < 40, let obj = o as? NSObject else { return [] }
            var out: [String] = []
            for key in ["accessibilityLabel", "accessibilityTitle", "accessibilityValue", "accessibilityHelp"] {
                let sel = NSSelectorFromString(key)
                if obj.responds(to: sel), let v = obj.perform(sel)?.takeUnretainedValue() as? String, !v.isEmpty { out.append(v) }
            }
            if obj.responds(to: NSSelectorFromString("accessibilityChildren")),
               let children = obj.perform(NSSelectorFromString("accessibilityChildren"))?.takeUnretainedValue() as? [Any] {
                for c in children { out += accessible(c, depth + 1) }
            }
            return out
        }

        func capture() async throws -> String {
            for _ in 0..<6 {
                try await Task.sleep(for: .milliseconds(80))
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()
            }
            let scale = 2.0
            guard let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
                throw HubError("Could not draw the first-run check.")
            }
            r.size = size
            host.cacheDisplay(in: host.bounds, to: r)
            guard let cg = r.cgImage else { throw HubError("Could not read the first-run check.") }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = false
            try VNImageRequestHandler(cgImage: cg).perform([req])
            let ocr = (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return (ocr + accessible(host)).joined(separator: "\n")
        }

        func json<T: Encodable>(_ v: T) throws -> String {
            let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
            return String(decoding: try e.encode(v), as: UTF8.self)
        }

        do {
            var views: [String: String] = [:]
            views["first-run"] = try await capture()
            m.welcome = .machines
            views["first-run-machines"] = try await capture()
            m.welcome = nil
            m.tab = .settings
            for section in AppModel.sections {
                m.section = section
                views["settings-" + section] = try await capture()
            }
            var saved: [String: String] = [:]
            if let names = try? FileManager.default.contentsOfDirectory(atPath: files.folder.path) {
                for n in names where n.hasSuffix(".json") {
                    if let d = try? Data(contentsOf: files.folder.appending(path: n)) { saved[n] = String(decoding: d, as: UTF8.self) }
                }
            }
            var moving = MachineSetup()
            try moving.put(MachineConfig(name: "Home Hub", role: MachineRole.hub.rawValue,
                                         addresses: ["home-hub.example.ts.net", "home-hub.local"], account: user))
            try moving.put(MachineConfig(name: "Second Mac", role: MachineRole.buildHost.rawValue,
                                         addresses: ["second.example"], account: user + "-build"))
            let report: [String: Any] = [
                "firstRun": initiallyFirstRun,
                "user": m.me,
                "account": ThisMac.account,
                "home": files.folder.path,
                "views": views,
                "defaults": [
                    "profile": try json(initialProfile),
                    "preferences": try json(Preferences()),
                    "address": try json(Address()),
                    "machines": try json(initialMachines),
                    "userDefaults": String(describing: UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName) ?? [:])
                ],
                "saved": saved,
                "roles": MachineRole.allCases.map(\.rawValue),
                "sampleMachines": try json(moving)
            ]
            let data = try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys, .prettyPrinted])
            FileHandle.standardOutput.write(data)
            return 0
        } catch {
            fputs("First-run check failed: \(error.localizedDescription)\n", stderr)
            return 1
        }
    }
}
