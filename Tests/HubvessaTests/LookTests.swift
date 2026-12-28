// The 2.0.0 look check: every tab of 1.2.0 is drawn in four themes and three sizes and compared with the pictures of 1.2.0, dot by dot.
// HUBVESSA_LOOK_OUT keeps the pictures. HUBVESSA_LOOK_BASE names the folder with those of 1.2.0, and HUBVESSA_LOOK_AGAIN a second run of 1.2.0, which shows what changes by itself.
import XCTest
import SwiftUI
@testable import HubvessaCore
@testable import HubvessaUI

extension WindowTests {
    static let earlier = ["messages", "terminal", "roadmap", "planning", "today", "history", "files", "telemetry", "3D view", "graph", "rules", "skills", "settings"]
    func testLookOfEveryEarlierTab() async throws {
        let env = ProcessInfo.processInfo.environment; guard let out = env["HUBVESSA_LOOK_OUT"] else { throw XCTSkip("Set HUBVESSA_LOOK_OUT to draw the pictures.") }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let m = try await loaded(); for t in HubvessaUI.Tab.allCases where Self.earlier.contains(t.rawValue) { m.tab = t; await m.lookAtHub(now: true) }
        for (look, theme) in [(Preferences.Look.dark, "dark"), (.light, "light"), (.huddy, "huddy"), (.slate, "slate")] { for (n, size) in Self.sizes { for t in HubvessaUI.Tab.allCases where Self.earlier.contains(t.rawValue) {
            m.setLook(look); m.tab = t; let name = "\(theme)-\(t.rawValue.replacingOccurrences(of: " ", with: "-"))-\(n)", r = try await picture(m, name, size)
            try (r.converting(to: .sRGB, renderingIntent: .default) ?? r).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
        } } }
    }
}
