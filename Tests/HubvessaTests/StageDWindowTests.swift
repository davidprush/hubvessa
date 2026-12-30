// 2.0.0 in the window: the Projects tab, and fourteen tabs in the smallest window.
import XCTest
import SwiftUI
@testable import HubvessaCore
@testable import HubvessaUI

extension WindowTests {
    func testFourteenTabsFitTheSmallestWindowInEveryTheme() async throws {
        let m = try await staffed(); XCTAssertEqual(HubvessaUI.Tab.allCases.count, 7); XCTAssertEqual(HubvessaUI.Tab.allCases, [.messages, .plan, .projects, .records, .fleet, .knowledge, .settings])
        for t in HubvessaUI.Tab.allCases { m.tab = t; await m.lookAtHub(now: true) }
        for (l, n) in Self.looks { m.setLook(l); for t in HubvessaUI.Tab.allCases { m.tab = t; try await drawn(m, "smallest-\(t.rawValue.replacingOccurrences(of: " ", with: "-"))-\(n)", Self.sizes[2].1, full: true) } }
    }
    func testProjectsInEveryThemeAndSize() async throws {
        let m = try await staffed(); m.tab = .projects
        for (l, n) in Self.looks { m.setLook(l); for x in ProjectList.allCases { m.projectPick = ProjectPick(list: x); for (s, z) in Self.sizes { try await drawn(m, "projects-\(x)-\(n)-\(s)", z, full: s != "large" || x == .works || x == .review) } } }
        m.setLook(.slate); m.projectPick = ProjectPick(); m.newProject(); try await drawn(m, "projects-new-slate", Self.sizes[2].1); XCTAssertNotNil(m.projectPick.form); m.projectPick.form = nil
        let empty = Board(); m.board = empty; for x in ProjectList.allCases { m.projectPick = ProjectPick(list: x); try await drawn(m, "projects-\(x)-empty", Self.sizes[2].1, full: false) }
    }
}
