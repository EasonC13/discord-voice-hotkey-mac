import AppKit
import DiscordVoiceHotkeyCore

/// Audio recovery is private and durable. Transcripts stay in memory only; no
/// console logging, automatic retries, automatic Copy, or automatic Enter.
final class SpeechJobs {
    struct Recovery {
        let id: UUID
        let audio: URL
        var text: String?
        var running = false
    }
    private(set) var recoveries: [Recovery] = []
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var stopped = false
    var onChange: (() -> Void)?
    private(set) var status = "Ready"
    private let runtime: MacRecordingRuntime
    private let directory: URL
    var pendingCount: Int { tasks.count }
    var availableCount: Int { recoveries.filter { !$0.running }.count }

    init(runtime: MacRecordingRuntime) {
        self.runtime = runtime
        directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DiscordVoiceHotkey/SpeechRecovery", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        if let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            recoveries = files.filter { ["m4a", "ogg", "wav", "mp3"].contains($0.pathExtension) }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .map { Recovery(id: UUID(), audio: $0) }
        }
    }

    func submit(_ source: URL, server: String, lease: TranscriptInputLease?, mayDeliver: @escaping () -> Bool) throws {
        let destination = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(source.pathExtension)
        // Move out of recording cache before any asynchronous work or shutdown.
        try FileManager.default.moveItem(at: source, to: destination)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
        let id = UUID()
        recoveries.append(Recovery(id: id, audio: destination))
        start(id, server: server, lease: lease, mayDeliver: mayDeliver)
    }

    private func start(_ id: UUID, server: String, lease: TranscriptInputLease?, mayDeliver: @escaping () -> Bool) {
        guard !stopped, let index = recoveries.firstIndex(where: { $0.id == id }), !recoveries[index].running else { return }
        recoveries[index].running = true
        let audio = recoveries[index].audio
        status = "Transcribing — audio retained on this Mac"
        Diagnostics.shared.record(.network, .submitted)
        tasks[id] = Task { @MainActor [self] in
            defer { tasks[id] = nil; onChange?() }
            do {
                let text = try await SpeechHTTPClient().transcribe(audio: audio, server: server)
                guard !stopped, !Task.isCancelled,
                      let index = recoveries.firstIndex(where: { $0.id == id }) else { return }
                recoveries[index].text = text
                recoveries[index].running = false
                Diagnostics.shared.record(.result, .available)
                if !mayDeliver() {
                    Diagnostics.shared.record(.paste, .staleRecording)
                    status = "Text ready — paste skipped (new recording or explicit retry). Use Recover / Copy Text."
                } else if let lease {
                    if runtime.pasteTranscript(text, lease: lease, token: id.uuidString) {
                        status = "Text ready — paste dispatched, insertion not verified. Recover / Copy Text is available."
                    } else {
                        status = "Text ready — paste rejected (target, permission or clipboard changed). Use Recover / Copy Text."
                    }
                } else {
                    Diagnostics.shared.record(.paste, .noTargetLease)
                    status = "Text ready — no verified text input. Use Recover / Copy Text."
                }
                onChange?()
            } catch {
                if let index = recoveries.firstIndex(where: { $0.id == id }) { recoveries[index].running = false }
                let outcome: DiagnosticOutcome
                switch error as? SpeechError {
                case .invalidServer?: outcome = .invalidServer
                case .invalidAudio?: outcome = .invalidAudio
                case .invalidResponse?: outcome = .invalidResponse
                default: outcome = .unavailable
                }
                Diagnostics.shared.record(.network, outcome)
                Diagnostics.shared.record(.recovery, .retained)
                status = "Transcription failed (\(outcome.rawValue)) — audio retained. Open Diagnostics or Recover / Retry Audio."
            }
        }
        onChange?()
    }

    func presentRecovery(server: String) {
        guard let recovery = recoveries.first(where: { !$0.running }) else { return }
        let alert = NSAlert()
        alert.messageText = recovery.text == nil ? "Transcription unavailable — audio retained" : "Transcript available — Copy if needed"
        alert.informativeText = recovery.text ?? "Check Tailscale and the server URL, then retry. Audio stays on this Mac until you discard it. No fallback was used."
        if recovery.text != nil { alert.addButton(withTitle: "Copy Text") }
        else { alert.addButton(withTitle: "Retry Transcription") }
        alert.addButton(withTitle: "Keep")
        alert.addButton(withTitle: "Discard Audio and Transcript")
        alert.addButton(withTitle: "Show Audio in Finder")
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if let text = recovery.text {
                let clipboard = NSPasteboard.general
                clipboard.clearContents()
                guard clipboard.setString(text, forType: .string) else { return }
                Diagnostics.shared.record(.recovery, .copied)
                discard(recovery)
            } else {
                // Retry never inherits paste authority from an old target.
                start(recovery.id, server: server, lease: nil, mayDeliver: { false })
            }
        case .alertThirdButtonReturn:
            discard(recovery)
        case NSApplication.ModalResponse(rawValue: NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + 3):
            NSWorkspace.shared.activateFileViewerSelecting([recovery.audio])
        default: break
        }
    }

    private func discard(_ recovery: Recovery) {
        do {
            try FileManager.default.removeItem(at: recovery.audio)
            recoveries.removeAll { $0.id == recovery.id }
        } catch {
            Diagnostics.shared.record(.recovery, .failed)
            status = "Could not discard recovery audio — retained on this Mac."
        }
        onChange?()
    }

    func shutdown() {
        stopped = true
        for task in tasks.values { task.cancel() }
        // Audio remains in Application Support for explicit retry after relaunch.
    }
}
