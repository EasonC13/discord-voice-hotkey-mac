import Foundation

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
    public private(set) var recoveryTarget: MicrophoneIdentity?
    private var sleeping = false
    private var wakeUID: String?
    private var wakeDeadline: TimeInterval = 0

    // A sleep snapshot is session-only. No HAL writes on sleep, wake or refresh.
    public func willSleep() {
        guard !sleeping else { return }
        sleeping = true
        wakeUID = owned?.uid
        owned = nil
        recoveryTarget = nil
    }

    public func didWake() {
        guard sleeping else { return }
        sleeping = false
        wakeDeadline = ProcessInfo.processInfo.systemUptime + 15
        refresh()
    }

    // Only an explicit menu choice can rescue a mute left by an older process.
    // Bind the action to the exact device seen when the menu opened.
    @discardableResult public func unmuteCurrentInput(expected: MicrophoneIdentity?) -> MicrophoneMuteState {
        guard !sleeping, let device = expected, !device.uid.isEmpty,
              device == recoveryTarget else { return .deviceChanged }
        do {
            guard try backend.defaultInput() == device else { refresh(); return .deviceChanged }
            guard try backend.canMute(device) else { refresh(); return .unsupported }
            guard try backend.readMute(device) else { refresh(); return .ready }
            guard try backend.defaultInput() == device else { refresh(); return .deviceChanged }
            owned = nil; wakeUID = nil; errorCode = nil
            try backend.writeMute(false, to: device)
            guard try backend.defaultInput() == device, try !backend.readMute(device) else {
                refresh(); state = .failed; return state
            }
            refresh(); if state == .ready { state = .restored }
        } catch {
            refresh(); state = .failed; errorCode = (error as NSError).code
        }
        return state
    }
    public private(set) var state: MicrophoneMuteState = .ready
    public private(set) var isInputMuted = false
    public private(set) var errorCode: Int?
    public init(backend: MicrophoneMuteBackend) { self.backend = backend }

    /// Read-only reconciliation. Observed route changes/unplug and external
    /// unmute revoke restoration; returning to the device cannot re-acquire it.
    public func refresh() {
        recoveryTarget = nil
        guard !sleeping else { return }
        if ProcessInfo.processInfo.systemUptime > wakeDeadline { wakeUID = nil }
        errorCode = nil
        do {
            let device = try backend.defaultInput()
            if let device, device.uid != wakeUID { wakeUID = nil }
            var revoked = false
            if let original = owned, original != device {
                owned = nil; state = .deviceChanged; revoked = true
            }
            guard let device else { isInputMuted = false; state = .noInput; return }
            guard try backend.canMute(device) else { owned = nil; isInputMuted = false; state = .unsupported; return }
            isInputMuted = try backend.readMute(device)
            if isInputMuted { recoveryTarget = device } else { wakeUID = nil }
            if isInputMuted, !device.uid.isEmpty, wakeUID == device.uid {
                owned = device; state = .mutedByApp; return
            }
            if owned != nil, !isInputMuted {
                owned = nil; state = .ownershipLost
            } else if owned == nil, !revoked {
                state = isInputMuted ? .alreadyMuted : .ready
            }
        } catch {
            // Unknown state must not retain a restoration entitlement.
            owned = nil; isInputMuted = false; state = .failed
            errorCode = (error as NSError).code
        }
    }

    /// Used only on idle -> recording, for either audio or text mode. Failure
    /// never invokes the capture closure; stop and cancel bypass this admission.
    @discardableResult public func startRecording(_ start: () throws -> Void) rethrows -> Bool {
        guard !sleeping else { return false }
        let hadOwnership = owned != nil
        refresh()
        if hadOwnership && owned == nil { return false }
        if owned != nil {
            guard toggle() == .restored else { refreshReadbackOnly(); return false }
        }
        guard !isInputMuted, state != .failed, state != .noInput,
              state != .deviceChanged, state != .ownershipLost else { return false }
        try start()
        return true
    }

    public var menuStatus: String {
        switch state {
        case .mutedByApp: return "Muted by app (device property verified)"
        case .alreadyMuted: return "Already muted — not owned by app"
        case .restored: return "Unmuted (restored)"
        case .ready: return "Unmuted"
        case .unsupported: return "Mute unsupported on this device"
        case .noInput: return "No input device"
        case .deviceChanged: return "Device changed — restore abandoned"
        case .ownershipLost: return "External change — restore abandoned"
        case .failed: return isInputMuted ? "Muted — last operation failed" : "Mute state unverified — see diagnostics"
        }
    }

    /// A HAL route/device-list notification invalidates authority even if an
    /// away-and-back route has already returned to the original UID.
    public func inputRouteDidChange() {
        if owned != nil { owned = nil; state = .deviceChanged }
    }

    private func refreshReadbackOnly() {
        do {
            let current = try backend.defaultInput()
            if let original = owned, original != current { owned = nil; state = .deviceChanged }
            guard let device = current else {
                owned = nil; isInputMuted = false
                if state != .deviceChanged { state = .noInput }
                return
            }
            guard try backend.canMute(device) else {
                owned = nil; isInputMuted = false
                if state != .deviceChanged { state = .unsupported }
                return
            }
            isInputMuted = try backend.readMute(device)
            if owned != nil, !isInputMuted { owned = nil; state = .ownershipLost }
            if state == .restored, isInputMuted { state = .ownershipLost }
            if state == .alreadyMuted, !isInputMuted { state = .ownershipLost }
        } catch {
            owned = nil; isInputMuted = false; state = .failed
            errorCode = (error as NSError).code
        }
    }

    @discardableResult public func toggle() -> MicrophoneMuteState {
        errorCode = nil
        guard !sleeping else { return state }
        if wakeUID != nil {
            refresh()
            guard owned != nil else { return state }
            wakeUID = nil
        }
        do { state = try performToggle() }
        catch { owned = nil; state = .failed; errorCode = (error as NSError).code }
        refreshReadbackOnly()
        return state
    }

    private func performToggle() throws -> MicrophoneMuteState {
        let current = try backend.defaultInput()
        if let original = owned, original != current { owned = nil; return .deviceChanged }
        guard let device = current else { owned = nil; return .noInput }
        guard try backend.canMute(device) else { owned = nil; return .unsupported }
        if owned != nil {
            guard try backend.readMute(device) else { owned = nil; return .ownershipLost }
            try backend.writeMute(false, to: device)
            guard try !backend.readMute(device) else { owned = nil; return .failed }
            owned = nil
            return .restored
        }
        guard try !backend.readMute(device) else { return .alreadyMuted }
        try backend.writeMute(true, to: device)
        guard try backend.readMute(device) else { return .failed }
        owned = device
        return .mutedByApp
    }
}
