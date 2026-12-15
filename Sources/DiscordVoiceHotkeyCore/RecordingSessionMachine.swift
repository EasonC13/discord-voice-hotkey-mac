import Foundation

public enum RecordingSessionError: LocalizedError, Equatable {
    case noUsableAudio
    case transcriptionUnavailable

    public var errorDescription: String? {
        switch self {
        case .noUsableAudio:
            return "No usable audio was recorded."
        case .transcriptionUnavailable:
            return "Transcription is unavailable. Audio was not sent or pasted."
        }
    }
}

public struct RecordingContext: Equatable {
    public let clipboardToken: String
    public let frontmostApplicationPID: Int32?
    public let startedAt: Date

    public init(
        clipboardToken: String,
        frontmostApplicationPID: Int32?,
        startedAt: Date
    ) {
        self.clipboardToken = clipboardToken
        self.frontmostApplicationPID = frontmostApplicationPID
        self.startedAt = startedAt
    }
}

public protocol RecordingSessionRuntime: AnyObject {
    func captureContext(at date: Date) -> RecordingContext
    func startRecording() throws
    func stopRecording(cancel: Bool) -> URL?
    func activateApplication(pid: Int32?)
    func pasteAudioFile(_ url: URL) throws
    func deleteRecording(at url: URL)
    func shutdownRecordingStorage()
    func restoreClipboardNow(token: String)
    func restoreClipboardLater(token: String, completion: @escaping () -> Void)
}

public enum RecordingDelivery: Equatable { case audio, text }

public final class RecordingSessionMachine {
    private let transcribe: ((URL) -> Void)?
    private let runtime: RecordingSessionRuntime
    private var context: RecordingContext?

    public var isRecording: Bool { context != nil }

    public init(runtime: RecordingSessionRuntime, transcribe: ((URL) -> Void)? = nil) {
        self.runtime = runtime
        self.transcribe = transcribe
    }

    /// Discard only the active recording; never start one or touch an older paste.
    public func cancel() {
        guard let activeContext = context else { return }
        context = nil
        _ = runtime.stopRecording(cancel: true)
        runtime.restoreClipboardNow(token: activeContext.clipboardToken)
    }

    public func shutdown() {
        context = nil
        runtime.shutdownRecordingStorage()
    }

    public func toggle(delivery: RecordingDelivery = .audio, now: Date = Date()) throws {
        guard let activeContext = context else {
            let newContext = runtime.captureContext(at: now)
            do {
                try runtime.startRecording()
                context = newContext
            } catch {
                runtime.restoreClipboardNow(token: newContext.clipboardToken)
                throw error
            }
            return
        }

        context = nil
        let shouldCancel = now.timeIntervalSince(activeContext.startedAt) < 0.5
        let outputURL = runtime.stopRecording(cancel: shouldCancel)

        guard !shouldCancel else {
            runtime.restoreClipboardNow(token: activeContext.clipboardToken)
            return
        }

        guard let outputURL else {
            runtime.restoreClipboardNow(token: activeContext.clipboardToken)
            throw RecordingSessionError.noUsableAudio
        }

        if delivery == .text {
            guard let transcribe else { throw RecordingSessionError.transcriptionUnavailable }
            // Mic and session admission are already released. Never activate a
            // possibly stale application for a delayed network result.
            transcribe(outputURL)
            return
        }
        runtime.activateApplication(pid: activeContext.frontmostApplicationPID)
        do {
            try runtime.pasteAudioFile(outputURL)
            runtime.restoreClipboardLater(token: activeContext.clipboardToken) {}
        } catch {
            runtime.deleteRecording(at: outputURL)
            runtime.restoreClipboardNow(token: activeContext.clipboardToken)
            throw error
        }
    }
}
