// Checks that the Graph's SELECTED pill does not cover the "Search the seed list" skill label,
// in every theme and at every window size, by reading the drawn window with Vision text recognition.
import XCTest
import Vision
@testable import HubvessaCore
@testable import HubvessaUI

@MainActor extension WindowTests {
    func textBoxes(_ r: NSBitmapImageRep) throws -> [(String, CGRect)] {
        let cg = try XCTUnwrap(r.cgImage)
        let req = VNRecognizeTextRequest(); req.recognitionLevel = .accurate; req.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: cg).perform([req])
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        return (req.results ?? []).compactMap { o in
            guard let t = o.topCandidates(1).first?.string else { return nil }
            let b = o.boundingBox
            return (t, CGRect(x: b.minX * w, y: (1 - b.maxY) * h, width: b.width * w, height: b.height * h))
        }
    }
    func testGraphSelectedPillDoesNotCoverSearchTheSeedList() async throws {
        let m = try await stage3(); m.openFleet(.graph)
        XCTAssertNotNil(m.graphNode, "a node is selected, so the pill is shown")
        for (look, theme) in [(Preferences.Look.dark, "dark"), (.light, "light"), (.huddy, "huddy"), (.slate, "slate")] {
            for (n, s) in Self.sizes {
                m.setLook(look)
                let name = "graphfix-\(theme)\(n == "standard" ? "" : "-" + n)"
                let boxes = try textBoxes(try await picture(m, name, s))
                let seed = boxes.filter { $0.0.lowercased().contains("search the seed") }
                // The pill itself is the only text that starts with SELECTED; the details panel reads "· SELECTED · ...".
                let pill = boxes.filter { $0.0.uppercased().hasPrefix("SELECTED") }
                XCTAssertFalse(seed.isEmpty, "\(name): \"Search the seed list\" is not readable")
                XCTAssertFalse(pill.isEmpty, "\(name): the SELECTED pill is not readable")
                for p in pill { for d in seed {
                    XCTAssertFalse(p.1.insetBy(dx: -4, dy: -4).intersects(d.1), "\(name): the SELECTED pill \(p.1) covers \"Search the seed list\" \(d.1)")
                } }
            }
        }
    }
}
