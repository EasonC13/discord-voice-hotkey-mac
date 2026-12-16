import Foundation
import XCTest
@testable import DiscordVoiceHotkeyCore

final class DiagnosticsTests: XCTestCase {
    func testTargetRejectionReasonsRoundTripWithoutAXContents() throws {
        let reasons = ["targetApplicationUnavailable", "targetWindowUnavailable", "targetInputUnavailable",
            "targetRoleUnsupported", "targetSecureInput", "targetWindowMismatch", "targetValueUnavailable",
            "targetSelectionUnavailable", "targetObserverUnavailable", "targetFocusObservationUnsupported",
            "targetValueObservationUnsupported", "targetSelectionObservationUnsupported",
            "targetWindowObservationUnsupported", "targetWebObservationUnsupported"]
        for reason in reasons {
            let decoded = try JSONDecoder().decode(DiagnosticOutcome.self, from: Data("\"\(reason)\"".utf8))
            XCTAssertEqual(decoded.rawValue, reason)
        }
        for raw in ["AXValue secret draft", "https://private.invalid", "AXRole custom"] {
            XCTAssertThrowsError(try JSONDecoder().decode(DiagnosticOutcome.self, from: JSONEncoder().encode(raw)))
        }
    }

    func testPersistentBoundedTypedEventsAndPrivatePermissions() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("diagnostics.json")
        let log = Diagnostics(file: file, capacity: 3)
        for _ in 0..<10 { log.record(.network, .httpResponse, code: 503) }
        XCTAssertFalse(log.persistenceFailed)
        let reloaded = Diagnostics(file: file, capacity: 3)
        XCTAssertEqual(reloaded.events.count, 3)
        XCTAssertTrue(reloaded.text.contains("httpResponse"))
        XCTAssertTrue(reloaded.text.contains("503"))
        XCTAssertLessThan(try Data(contentsOf: file).count, 4096)
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        // All recorded labels are closed enums: no text, URLs, paths, headers,
        // credentials, AX values, audio or clipboard content enter the schema.
        XCTAssertFalse(reloaded.text.contains("/fixture"))
    }

    func testPersistenceFailureKeepsInMemoryEvidence() {
        let log = Diagnostics(file: URL(fileURLWithPath: "/dev/null/no-log"))
        log.record(.recording, .started)
        XCTAssertTrue(log.persistenceFailed)
        XCTAssertEqual(log.events.count, 1)
        XCTAssertTrue(log.text.contains("started"))
    }
}
