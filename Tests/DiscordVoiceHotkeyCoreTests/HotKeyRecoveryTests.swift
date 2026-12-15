import Foundation
import XCTest
@testable import DiscordVoiceHotkeyCore

final class HotKeyRecoveryTests: XCTestCase {
    func testSecondTextPressStopsAfterPhysicalReleaseWhenCarbonReleaseIsMissing() throws {
        var gate = HotKeyPressGate()
        let runtime = RecoveryRuntime()
        var uploads = 0
        let machine = RecordingSessionMachine(runtime: runtime, transcribe: { _ in uploads += 1 })
        let start = Date(timeIntervalSince1970: 100)
        if gate.handle(isPressed: true) { try machine.toggle(delivery: .text, now: start) }
        // Repeats must not stop capture, even after a long hold.
        gate.observePhysicalKey(isDown: true)
        XCTAssertFalse(gate.handle(isPressed: true))
        // A lost Carbon released event must not wedge the next real press.
        gate.observePhysicalKey(isDown: false)
        if gate.handle(isPressed: true) { try machine.toggle(delivery: .text, now: start.addingTimeInterval(2)) }
        XCTAssertFalse(machine.isRecording)
        XCTAssertEqual(runtime.stops, 1)
        XCTAssertEqual(uploads, 1)
        XCTAssertEqual(runtime.pastes, 0)
        try machine.toggle(delivery: .audio, now: start.addingTimeInterval(3))
        XCTAssertTrue(machine.isRecording, "Network completion must not gate the mic")
    }
}

private final class RecoveryRuntime: RecordingSessionRuntime {
    var stops = 0
    var pastes = 0
    func captureContext(at date: Date) -> RecordingContext { RecordingContext(clipboardToken: "test", frontmostApplicationPID: nil, startedAt: date) }
    func startRecording() throws {}
    func stopRecording(cancel: Bool) -> URL? { stops += 1; return URL(fileURLWithPath: "/fixture.m4a") }
    func activateApplication(pid: Int32?) { XCTFail("Text stop must not activate an app") }
    func pasteAudioFile(_ url: URL) throws { pastes += 1 }
    func deleteRecording(at url: URL) {}
    func shutdownRecordingStorage() {}
    func restoreClipboardNow(token: String) {}
    func restoreClipboardLater(token: String, completion: @escaping () -> Void) {}
}
