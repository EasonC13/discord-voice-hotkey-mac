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

    func testUnsupportedAndFailedWriteNeverClaimMute() {
        let device = Device()
        let controller = MicrophoneMuteController(backend: device)
        device.supported = false
        XCTAssertEqual(controller.toggle(), .unsupported)
        XCTAssertTrue(device.writes.isEmpty)
        device.supported = true; device.failWrite = true
        XCTAssertEqual(controller.toggle(), .failed)
        XCTAssertFalse(device.muted)
    }

    func testPreMutedInputIsNeverUnmuted() {
        let device = Device(); device.muted = true
        let controller = MicrophoneMuteController(backend: device)
        XCTAssertEqual(controller.toggle(), .alreadyMuted)
        XCTAssertEqual(controller.toggle(), .alreadyMuted)
        XCTAssertTrue(device.writes.isEmpty)
    }

    func testChangedUnsupportedDeviceDropsOwnershipEvenWhenOriginalReturns() {
        let device = Device()
        let controller = MicrophoneMuteController(backend: device)
        XCTAssertEqual(controller.toggle(), .mutedByApp)
        device.current = .init(id: 11, uid: "input-B"); device.supported = false
        XCTAssertEqual(controller.toggle(), .deviceChanged)
        device.current = .init(id: 10, uid: "input-A"); device.supported = true
        XCTAssertEqual(controller.toggle(), .alreadyMuted)
        XCTAssertEqual(device.writes, [true])
    }

    func testReusedObjectIDDoesNotUnmuteDifferentUID() {
        let device = Device()
        let controller = MicrophoneMuteController(backend: device)
        _ = controller.toggle()
        device.current = .init(id: 10, uid: "replacement")
        XCTAssertEqual(controller.toggle(), .deviceChanged)
        XCTAssertEqual(device.writes, [true])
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
