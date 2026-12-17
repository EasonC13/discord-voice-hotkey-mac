import XCTest
import CoreAudio
import DiscordVoiceHotkeyCore
@testable import DiscordVoiceHotkey

final class CoreAudioMicrophoneTests: XCTestCase {
    final class IO: AudioPropertyIO {
        var defaultID: UInt32 = 10
        var uid = "fixture-input"
        var muted: UInt32 = 0
        var settable = true
        var present = true
        var transport = kAudioDeviceTransportTypeBuiltIn
        var writeStatus: OSStatus = 0
        var ignoreWrites = false
        var readStatus: OSStatus = 0
        var writes: [UInt32] = []
        func has(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool { present }
        func isSettable(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) throws -> Bool { settable }
        func uint32(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) throws -> UInt32 {
            switch address.mSelector {
            case kAudioHardwarePropertyDefaultInputDevice: return defaultID
            case kAudioDevicePropertyDeviceIsAlive: return 1
            case kAudioDevicePropertyTransportType: return transport
            case kAudioDevicePropertyMute:
                if readStatus != 0 { throw NSError(domain: "fixture", code: Int(readStatus)) }
                XCTAssertEqual(address.mScope, kAudioDevicePropertyScopeInput)
                XCTAssertEqual(address.mElement, kAudioObjectPropertyElementMain)
                return muted
            default: XCTFail("Unexpected scalar selector"); return 0
            }
        }
        func string(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) throws -> String { uid }
        func set(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress, _ value: UInt32) throws {
            XCTAssertEqual(id, 10)
            XCTAssertEqual(address.mSelector, kAudioDevicePropertyMute)
            XCTAssertEqual(address.mScope, kAudioDevicePropertyScopeInput)
            XCTAssertEqual(address.mElement, kAudioObjectPropertyElementMain)
            if writeStatus != 0 { throw NSError(domain: "fixture", code: Int(writeStatus)) }
            writes.append(value)
            if !ignoreWrites { muted = value }
        }
    }
    func testNativeAdapterUsesOnlyInputMainMuteAndVerifiesReadback() {
        let io = IO(); let backend = CoreAudioMicrophoneBackend(io: io)
        let controller = MicrophoneMuteController(backend: backend)
        XCTAssertEqual(controller.toggle(), .mutedByApp)
        XCTAssertEqual(controller.toggle(), .restored)
        XCTAssertEqual(io.writes, [1, 0])
    }
    func testAbsentReadOnlyAndBluetoothAreUnsupportedWithoutWrites() {
        for mode in 0..<3 {
            let io = IO()
            if mode == 0 { io.present = false }
            if mode == 1 { io.settable = false }
            if mode == 2 { io.transport = kAudioDeviceTransportTypeBluetooth }
            let controller = MicrophoneMuteController(backend: CoreAudioMicrophoneBackend(io: io))
            XCTAssertEqual(controller.toggle(), .unsupported)
            XCTAssertTrue(io.writes.isEmpty)
        }
    }
    func testAcknowledgedButIgnoredWriteFailsNativeReadback() {
        let io = IO(); io.ignoreWrites = true
        let controller = MicrophoneMuteController(backend: CoreAudioMicrophoneBackend(io: io))
        XCTAssertEqual(controller.toggle(), .failed)
        XCTAssertFalse(controller.isInputMuted)
        XCTAssertEqual(io.writes, [1])
    }
    func testReadErrorAndMissingInputNeverWrite() {
        let io = IO(); io.readStatus = -50
        let controller = MicrophoneMuteController(backend: CoreAudioMicrophoneBackend(io: io))
        XCTAssertEqual(controller.toggle(), .failed)
        XCTAssertTrue(io.writes.isEmpty)
        io.defaultID = 0
        XCTAssertEqual(controller.toggle(), .noInput)
        XCTAssertTrue(io.writes.isEmpty)
    }
    func testChangedDefaultAtNativeWriteDoesNotTouchOldOrNewDevice() throws {
        let io = IO(); let backend = CoreAudioMicrophoneBackend(io: io)
        let original = try XCTUnwrap(backend.defaultInput())
        io.defaultID = 11
        XCTAssertThrowsError(try backend.writeMute(false, to: original))
        XCTAssertTrue(io.writes.isEmpty)
    }
    func testNativeWriteErrorNeverClaimsMute() {
        let io = IO(); io.writeStatus = -50
        let controller = MicrophoneMuteController(backend: CoreAudioMicrophoneBackend(io: io))
        XCTAssertEqual(controller.toggle(), .failed)
        XCTAssertTrue(io.writes.isEmpty)
    }
    func testUIDChangeAtWriteCannotUnmuteReusedDevice() throws {
        let io = IO(); let backend = CoreAudioMicrophoneBackend(io: io)
        let original = try XCTUnwrap(backend.defaultInput())
        io.uid = "new-device"
        XCTAssertThrowsError(try backend.writeMute(false, to: original))
        XCTAssertTrue(io.writes.isEmpty)
    }
}
