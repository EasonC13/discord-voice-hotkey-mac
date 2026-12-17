/// Identity includes UID because CoreAudio object IDs can be reused after unplug.
public struct MicrophoneIdentity: Equatable {
    public let id: UInt32
    public let uid: String
    public init(id: UInt32, uid: String) { self.id = id; self.uid = uid }
}

public protocol MicrophoneMuteBackend: AnyObject {
    func defaultInput() throws -> MicrophoneIdentity?
    func canMute(_ device: MicrophoneIdentity) throws -> Bool
    func readMute(_ device: MicrophoneIdentity) throws -> Bool
    func writeMute(_ value: Bool, to device: MicrophoneIdentity) throws
}

public enum MicrophoneMuteState: String {
    case ready, mutedByApp, restored, alreadyMuted, unsupported, noInput
    case deviceChanged, ownershipLost, failed
}

/// Main-thread-only policy. Never restores at quit or across a changed input.
public final class MicrophoneMuteController {
    private let backend: MicrophoneMuteBackend
    private var owned: MicrophoneIdentity?
    public private(set) var state: MicrophoneMuteState = .ready
    public init(backend: MicrophoneMuteBackend) { self.backend = backend }

    @discardableResult public func toggle() -> MicrophoneMuteState {
        do {
            let current = try backend.defaultInput()
            if let original = owned, original != current {
                owned = nil; state = .deviceChanged; return state
            }
            guard let device = current else { state = .noInput; return state }
            guard try backend.canMute(device) else { state = .unsupported; return state }
            if let original = owned {
                guard original == device else { owned = nil; state = .deviceChanged; return state }
                guard try backend.readMute(device) else { owned = nil; state = .ownershipLost; return state }
                try backend.writeMute(false, to: device)
                guard try !backend.readMute(device) else { state = .failed; return state }
                owned = nil
                state = .restored
            } else {
                guard try !backend.readMute(device) else { state = .alreadyMuted; return state }
                try backend.writeMute(true, to: device)
                guard try backend.readMute(device) else { state = .failed; return state }
                owned = device
                state = .mutedByApp
            }
        } catch { state = .failed }
        return state
    }
}
