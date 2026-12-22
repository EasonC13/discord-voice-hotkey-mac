import XCTest
@testable import DiscordVoiceHotkeyCore

final class StatusIconPolicyTests: XCTestCase {
    func testIdleIconUsesFilledHighContrastSymbol() {
        XCTAssertEqual(StatusIconPolicy.symbolName(isRecording: false), "mic.circle.fill")
    }

    func testIdleIconLetsMacOSChooseAdaptiveTemplateColor() {
        XCTAssertEqual(StatusIconPolicy.tint(isRecording: false, isInputMuted: false), .adaptive)
    }

    func testRecordingUsesOrange() {
        XCTAssertEqual(StatusIconPolicy.tint(isRecording: true, isInputMuted: false), .orange)
    }

    func testMutedRedTakesPriorityOverRecording() {
        for recording in [false, true] {
            XCTAssertEqual(StatusIconPolicy.tint(isRecording: recording, isInputMuted: true), .red)
        }
    }
}
