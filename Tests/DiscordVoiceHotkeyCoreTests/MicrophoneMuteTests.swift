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

    func testWakeSameUIDRecoversOnlyOnExplicitUse() {
        for record in [false, true] {
            let device = Device(), controller = MicrophoneMuteController(backend: device)
            XCTAssertEqual(controller.toggle(), .mutedByApp)
            controller.willSleep()
            device.current = nil; controller.inputRouteDidChange(); controller.refresh()
            controller.didWake(); controller.refresh()
            device.current = .init(id: 42, uid: "input-A")
            controller.inputRouteDidChange(); controller.refresh()
            XCTAssertEqual(device.writes, [true])
            if record {
                XCTAssertTrue(controller.startRecording { XCTAssertFalse(device.muted) })
            } else { XCTAssertEqual(controller.toggle(), .restored) }
            XCTAssertEqual(device.writes, [true, false])
        }
    }

    func testDifferentWakeInputOrExternalUnmuteRevokesRecovery() {
        for replacement in [true, false] {
            let device = Device(), controller = MicrophoneMuteController(backend: device)
            _ = controller.toggle(); controller.willSleep(); controller.didWake()
            if replacement { device.current = .init(id: 10, uid: "input-B") }
            else { device.muted = false }
            controller.refresh(); device.muted = true
            device.current = .init(id: 10, uid: "input-A"); controller.refresh()
            XCTAssertEqual(controller.toggle(), .alreadyMuted)
            XCTAssertEqual(device.writes, [true])
        }
    }

    func testManualRecoveryAfterRelaunchNeverTogglesOrTargetsReplacement() {
        let device = Device(); device.muted = true
        let controller = MicrophoneMuteController(backend: device)
        controller.refresh(); let original = controller.recoveryTarget
        XCTAssertNotNil(original)
        device.current = .init(id: 10, uid: "replacement")
        XCTAssertEqual(controller.unmuteCurrentInput(expected: original), .deviceChanged)
        XCTAssertTrue(device.writes.isEmpty)
        controller.refresh(); let selected = controller.recoveryTarget
        device.failWrite = true
        XCTAssertEqual(controller.unmuteCurrentInput(expected: selected), .failed)
        device.failWrite = false
        XCTAssertEqual(controller.unmuteCurrentInput(expected: selected), .restored)
        _ = controller.unmuteCurrentInput(expected: selected)
        XCTAssertEqual(device.writes, [false, false])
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

    func testRecordingAdmissionRestoresOwnedMuteAndStartsOnceForEitherMode() {
        for _ in ["Ctrl+R", "Ctrl+T"] {
            let device = Device()
            let controller = MicrophoneMuteController(backend: device)
            _ = controller.toggle()
            var starts = 0
            XCTAssertTrue(controller.startRecording { starts += 1 })
            XCTAssertEqual(starts, 1)
            XCTAssertFalse(device.muted)
            XCTAssertEqual(device.writes, [true, false])
        }
    }

    func testFailedUnmuteKeepsRecordingIdleAndMuteIcon() {
        let device = Device()
        let controller = MicrophoneMuteController(backend: device)
        _ = controller.toggle(); device.failWrite = true
        var starts = 0
        XCTAssertFalse(controller.startRecording { starts += 1 })
        XCTAssertEqual(starts, 0)
        XCTAssertTrue(controller.isInputMuted)
    }

    func testObservedExternalUnmuteRevokesOwnershipAndIcon() {
        let device = Device()
        let controller = MicrophoneMuteController(backend: device)
        _ = controller.toggle()
        device.muted = false
        controller.refresh()
        XCTAssertFalse(controller.isInputMuted)
        device.muted = true
        XCTAssertEqual(controller.toggle(), .alreadyMuted)
        XCTAssertEqual(device.writes, [true])
    }

    func testUnplugAndReturnNeverAutomaticallyUnmute() {
        let device = Device()
        let controller = MicrophoneMuteController(backend: device)
        _ = controller.toggle()
        device.current = nil; controller.refresh()
        device.current = .init(id: 10, uid: "input-A")
        XCTAssertEqual(controller.toggle(), .alreadyMuted)
        XCTAssertEqual(device.writes, [true])
    }

    func testRecordingAfterDeviceChangeIsRejectedWithoutMutingNewInput() {
        let device = Device()
        let controller = MicrophoneMuteController(backend: device)
        _ = controller.toggle()
        device.current = .init(id: 11, uid: "new-input")
        var starts = 0
        XCTAssertFalse(controller.startRecording { starts += 1 })
        XCTAssertEqual(starts, 0)
        XCTAssertEqual(device.writes, [true])
    }

    func testMutedIconTakesPrecedenceEvenDuringActiveRecording() {
        XCTAssertEqual(StatusIconPolicy.symbolName(isRecording: false, isInputMuted: true), "mic.slash.circle.fill")
        XCTAssertEqual(StatusIconPolicy.symbolName(isRecording: true, isInputMuted: true), "mic.slash.circle.fill")
        XCTAssertEqual(StatusIconPolicy.symbolName(isRecording: true, isInputMuted: false), "record.circle.fill")
    }

    func testObservedRouteNotificationRevokesEvenIfDeviceReturnedBeforeRead() {
        let device = Device()
        let controller = MicrophoneMuteController(backend: device)
        _ = controller.toggle()
        controller.inputRouteDidChange()
        XCTAssertEqual(controller.toggle(), .alreadyMuted)
        XCTAssertEqual(device.writes, [true])
    }

    func testUnsupportedPropertyNeverDisplaysProvenMute() {
        let device = Device(); device.muted = true; device.supported = false
        let controller = MicrophoneMuteController(backend: device)
        XCTAssertEqual(controller.toggle(), .unsupported)
        XCTAssertFalse(controller.isInputMuted)
    }

    func testLostSupportRevokesRestorationAuthority() {
        let device = Device()
        let controller = MicrophoneMuteController(backend: device)
        _ = controller.toggle()
        device.supported = false; controller.refresh()
        device.supported = true
        XCTAssertEqual(controller.toggle(), .alreadyMuted)
        XCTAssertEqual(device.writes, [true])
    }

    func testFailedRestoreAbandonsAuthorityRatherThanUnmutingLater() {
        let device = Device()
        let controller = MicrophoneMuteController(backend: device)
        _ = controller.toggle(); device.failWrite = true
        XCTAssertEqual(controller.toggle(), .failed)
        device.failWrite = false
        XCTAssertEqual(controller.toggle(), .alreadyMuted)
        XCTAssertEqual(device.writes, [true, false])
        XCTAssertTrue(device.muted)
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
