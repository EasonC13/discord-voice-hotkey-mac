import XCTest
@testable import DiscordVoiceHotkeyCore

final class MicrophoneMuteTests: XCTestCase {
    final class Device: MicrophoneMuteBackend {
        var current: MicrophoneIdentity? = .init(id: 10, uid: "input-A")
        var muted = false
        var supported = true
        var failWrite = false
        var writes: [Bool] = []
        func defaultInput() throws -> MicrophoneIdentity? { current }
        func canMute(_ device: MicrophoneIdentity) throws -> Bool { supported }
        func readMute(_ device: MicrophoneIdentity) throws -> Bool { muted }
        func writeMute(_ value: Bool, to device: MicrophoneIdentity) throws {
            writes.append(value)
            if !failWrite { muted = value }
        }
    }

    func testTwoTogglesRestoreOriginalUnmutedState() {
        let device = Device()
        let controller = MicrophoneMuteController(backend: device)
        XCTAssertEqual(controller.toggle(), .mutedByApp)
        XCTAssertTrue(device.muted)
        XCTAssertEqual(controller.toggle(), .restored)
        XCTAssertFalse(device.muted)
        XCTAssertEqual(device.writes, [true, false])
    }
}
