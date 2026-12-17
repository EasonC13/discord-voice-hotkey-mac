import Foundation

public enum DiagnosticStage: String, Codable {
    case app, hotkeyAudio, hotkeyText, hotkeyCancel, recording, stopAudio, stopText
    case target, network, result, paste, recovery, diagnostics, hotkeyMute, microphoneMute
}
public enum DiagnosticOutcome: String, Codable {
    case started, requested, stopped, cancelled, finalized, accepted, released, physicalRelease
    case inputMuted, inputRestored, inputAlreadyMuted, inputMuteUnsupported, inputUnavailable
    case inputDeviceChanged, inputOwnershipLost, recordingBlocked, shortcutConflict
    case repeatSuppressed, registered, failed, submitted, httpResponse, transportError
    case available, dispatchedUnverified, insertionObserved, insertionUnverified
    case noTargetLease, targetChangedOrUnsupported, staleRecording, clipboardWriteFailed
    case eventCreationFailed, accessibilityDenied, retained, copied, exported, discarded
    case invalidServer, invalidAudio, invalidResponse, unavailable
    case targetApplicationUnavailable, targetWindowUnavailable, targetInputUnavailable
    case targetRoleUnsupported, targetSecureInput, targetWindowMismatch, targetValueUnavailable
    case targetSelectionUnavailable, targetObserverUnavailable, targetFocusObservationUnsupported
    case targetValueObservationUnsupported, targetSelectionObservationUnsupported
    case targetWindowObservationUnsupported, targetWebObservationUnsupported
}
public struct DiagnosticEvent: Codable {
    public let date: Date
    public let stage: DiagnosticStage
    public let outcome: DiagnosticOutcome
    public let code: Int?
}

/// Closed labels and numeric codes only. Never accept raw error descriptions,
/// transcripts, URLs, paths, headers, input values, audio or clipboard contents.
public final class Diagnostics: @unchecked Sendable {
    public static let shared = Diagnostics(file: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("DiscordVoiceHotkey/Diagnostics/events.json"))
    private let file: URL
    private let capacity: Int
    private let lock = NSLock()
    private var stored: [DiagnosticEvent] = []
    private var failed = false
    public var events: [DiagnosticEvent] { lock.lock(); defer { lock.unlock() }; return stored }
    public var persistenceFailed: Bool { lock.lock(); defer { lock.unlock() }; return failed }

    public init(file: URL, capacity: Int = 256) {
        self.file = file
        self.capacity = max(1, min(capacity, 256))
        // Bound reads as well as retained writes; reject corrupt/untrusted logs.
        if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 131072,
           let data = try? Data(contentsOf: file),
           let events = try? JSONDecoder().decode([DiagnosticEvent].self, from: data) {
            stored = Array(events.suffix(self.capacity))
        }
    }
    public func record(_ stage: DiagnosticStage, _ outcome: DiagnosticOutcome, code: Int? = nil) {
        lock.lock(); defer { lock.unlock() }
        stored.append(DiagnosticEvent(date: Date(), stage: stage, outcome: outcome, code: code))
        stored = Array(stored.suffix(capacity))
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            let data = try JSONEncoder().encode(stored)
            try data.write(to: file, options: [.atomic])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            failed = false
        } catch { failed = true }
    }
    public var text: String {
        let formatter = ISO8601DateFormatter()
        return events.map { event in
            "\(formatter.string(from: event.date)) \(event.stage.rawValue) \(event.outcome.rawValue)" + (event.code.map { " code=\($0)" } ?? "")
        }.joined(separator: "\n")
    }
}
