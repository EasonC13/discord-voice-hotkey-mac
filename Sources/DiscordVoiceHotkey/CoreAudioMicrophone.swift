import CoreAudio
import Foundation
import DiscordVoiceHotkeyCore

/// Injectable property boundary; tests run the production adapter, not a substitute.
protocol AudioPropertyIO {
    func has(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool
    func isSettable(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) throws -> Bool
    func uint32(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) throws -> UInt32
    func string(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) throws -> String
    func set(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress, _ value: UInt32) throws
}

private func checked(_ status: OSStatus) throws {
    guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
}

struct SystemAudioPropertyIO: AudioPropertyIO {
    func has(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        return AudioObjectHasProperty(id, &address)
    }
    func isSettable(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) throws -> Bool {
        var address = address; var settable = DarwinBoolean(false)
        try checked(AudioObjectIsPropertySettable(id, &address, &settable))
        return settable.boolValue
    }
    func uint32(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) throws -> UInt32 {
        var address = address; var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        try checked(AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value))
        guard size == MemoryLayout<UInt32>.size else { throw NSError(domain: "AudioPropertySize", code: 1) }
        return value
    }
    func string(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) throws -> String {
        var address = address
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        try checked(AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value))
        // HAL DeviceUID returns a caller-owned CFObject (AudioHardwareBase.h).
        guard let value else { throw NSError(domain: "AudioPropertySize", code: 2) }
        let string = value.takeRetainedValue()
        guard size == MemoryLayout<Unmanaged<CFString>?>.size else { throw NSError(domain: "AudioPropertySize", code: 2) }
        return string as String
    }
    func set(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress, _ value: UInt32) throws {
        var address = address; var value = value
        try checked(AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value))
    }
}

final class CoreAudioMicrophoneBackend: MicrophoneMuteBackend {
    private let io: AudioPropertyIO
    init(io: AudioPropertyIO = SystemAudioPropertyIO()) { self.io = io }
    private func address(_ selector: AudioObjectPropertySelector, input: Bool = false) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector,
            mScope: input ? kAudioDevicePropertyScopeInput : kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
    }
    private func identity(_ id: UInt32) throws -> MicrophoneIdentity {
        guard try io.uint32(id, address(kAudioDevicePropertyDeviceIsAlive)) == 1 else {
            throw NSError(domain: "AudioDeviceUnavailable", code: 1)
        }
        let uid = try io.string(id, address(kAudioDevicePropertyDeviceUID))
        guard !uid.isEmpty else { throw NSError(domain: "AudioDeviceUnavailable", code: 2) }
        return MicrophoneIdentity(id: id, uid: uid)
    }
    func defaultInput() throws -> MicrophoneIdentity? {
        let id = try io.uint32(AudioObjectID(kAudioObjectSystemObject), address(kAudioHardwarePropertyDefaultInputDevice))
        return id == kAudioObjectUnknown ? nil : try identity(id)
    }
    func canMute(_ device: MicrophoneIdentity) throws -> Bool {
        guard try identity(device.id) == device else { return false }
        // Some Bluetooth HALs have historically applied input mute to output.
        // Refuse rather than risk muting speakers and falsely claiming mic mute.
        let transport = try io.uint32(device.id, address(kAudioDevicePropertyTransportType))
        guard transport != kAudioDeviceTransportTypeBluetooth,
              transport != kAudioDeviceTransportTypeBluetoothLE else { return false }
        let property = address(kAudioDevicePropertyMute, input: true)
        guard io.has(device.id, property) else { return false }
        return try io.isSettable(device.id, property)
    }
    func readMute(_ device: MicrophoneIdentity) throws -> Bool {
        guard try identity(device.id) == device else { throw NSError(domain: "AudioDeviceChanged", code: 1) }
        let value = try io.uint32(device.id, address(kAudioDevicePropertyMute, input: true))
        guard value <= 1 else { throw NSError(domain: "AudioMuteValue", code: 1) }
        return value == 1
    }
    func writeMute(_ value: Bool, to device: MicrophoneIdentity) throws {
        guard try defaultInput() == device, try canMute(device) else {
            throw NSError(domain: "AudioDeviceChanged", code: 2)
        }
        try io.set(device.id, address(kAudioDevicePropertyMute, input: true), value ? 1 : 0)
        guard try defaultInput() == device, try readMute(device) == value else {
            throw NSError(domain: "AudioMuteReadback", code: 1)
        }
    }
}
