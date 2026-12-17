import Foundation
import XCTest
@testable import DiscordVoiceHotkeyCore

final class RecordingSessionMachineTests: XCTestCase {
    func testOwnedMuteRestoresThenStartsRealSharedMachineForBothShortcuts() throws {
        for mode in [RecordingDelivery.audio, .text] {
            let device = MicrophoneMuteTests.Device()
            let mute = MicrophoneMuteController(backend: device)
            let runtime = MockRuntime()
            let machine = RecordingSessionMachine(runtime: runtime)
            _ = mute.toggle()
            XCTAssertTrue(try mute.startRecording { try machine.toggle(delivery: mode) })
            XCTAssertTrue(machine.isRecording)
            XCTAssertEqual(runtime.events, ["capture", "start"])
            XCTAssertEqual(device.writes, [true, false])
            machine.cancel()
            XCTAssertFalse(machine.isRecording)
            XCTAssertEqual(device.writes, [true, false], "Cancel must not change microphone mute")
        }
    }

    func testFailedOwnedUnmuteLeavesSharedMachineIdleWithoutCapture() throws {
        let device = MicrophoneMuteTests.Device()
        let mute = MicrophoneMuteController(backend: device)
        let runtime = MockRuntime()
        let machine = RecordingSessionMachine(runtime: runtime)
        _ = mute.toggle(); device.failWrite = true
        XCTAssertFalse(try mute.startRecording { try machine.toggle(delivery: .text) })
        XCTAssertFalse(machine.isRecording)
        XCTAssertTrue(runtime.events.isEmpty)
    }

    func testStopShortcutChoosesDeliveryRatherThanStartShortcut() throws {
        for startMode in [RecordingDelivery.audio, .text] {
            for stopMode in [RecordingDelivery.audio, .text] {
                let runtime = MockRuntime()
                var texts: [URL] = []
                let machine = RecordingSessionMachine(runtime: runtime, transcribe: { texts.append($0) })
                let start = Date(timeIntervalSince1970: 100)
                try machine.toggle(delivery: startMode, now: start)
                XCTAssertTrue(machine.isRecording)
                try machine.toggle(delivery: stopMode, now: start.addingTimeInterval(2))
                XCTAssertFalse(machine.isRecording)
                XCTAssertEqual(texts.count, stopMode == .text ? 1 : 0)
                XCTAssertEqual(runtime.events.contains("paste:voice.m4a"), stopMode == .audio)
                if stopMode == .text { XCTAssertFalse(runtime.events.contains("activate:42")) }
                try machine.toggle(now: start.addingTimeInterval(3))
                XCTAssertTrue(machine.isRecording)
            }
        }
    }

    func testExplicitCancelDiscardsAndStaysIdleUntilExplicitRestart() throws {
        let runtime = MockRuntime()
        let machine = RecordingSessionMachine(runtime: runtime)
        let start = Date(timeIntervalSince1970: 100)
        machine.cancel()
        XCTAssertEqual(runtime.events, [])
        try machine.toggle(now: start)
        machine.cancel()
        XCTAssertFalse(machine.isRecording)
        XCTAssertEqual(runtime.events, ["capture", "start", "stop:true", "restoreNow:clipboard-1"])
        machine.cancel()
        XCTAssertEqual(runtime.events.count, 4)
        try machine.toggle(now: start.addingTimeInterval(60))
        XCTAssertTrue(machine.isRecording)
        try machine.toggle(now: start.addingTimeInterval(62))
        XCTAssertFalse(machine.isRecording)
        XCTAssertEqual(Array(runtime.events.suffix(4)), ["stop:false", "activate:42", "paste:voice.m4a", "restoreLater:clipboard-1"])
    }

    func testCancelAtAnyDurationDeletesFileAndPreservesPendingClipboard() throws {
        for elapsed in [0.0, 0.2, 2.0, 3600.0] {
            for userCopied in [false, true] {
                let runtime = ClipboardRuntime()
                let machine = RecordingSessionMachine(runtime: runtime)
                let start = Date(timeIntervalSince1970: 100)
                try machine.toggle(now: start)
                try machine.toggle(now: start.addingTimeInterval(1))
                try machine.toggle(now: Date().addingTimeInterval(-elapsed))
                if userCopied { runtime.value = "user-copy"; runtime.count += 1 }
                machine.cancel()
                XCTAssertFalse(machine.isRecording, "duration \(elapsed)")
                XCTAssertFalse(FileManager.default.fileExists(atPath: runtime.file.path))
                XCTAssertEqual(runtime.pastes, 1)
                XCTAssertEqual(runtime.activations, 1)
                XCTAssertEqual(runtime.value, userCopied ? "user-copy" : "audio")
                runtime.restoreClipboardNow(token: "1")
                XCTAssertEqual(runtime.value, userCopied ? "user-copy" : "original")
                machine.cancel()
                XCTAssertEqual(runtime.value, userCopied ? "user-copy" : "original")
            }
        }
    }

    func testFirstToggleCapturesContextAndStartsRecording() throws {
        let runtime = MockRuntime()
        let machine = RecordingSessionMachine(runtime: runtime)
        let now = Date(timeIntervalSince1970: 100)

        try machine.toggle(now: now)

        XCTAssertTrue(machine.isRecording)
        XCTAssertEqual(runtime.events, ["capture", "start"])
    }

    func testSecondTogglePastesFinishedAudioAndSchedulesClipboardRestore() throws {
        let runtime = MockRuntime()
        let machine = RecordingSessionMachine(runtime: runtime)
        let started = Date(timeIntervalSince1970: 100)

        try machine.toggle(now: started)
        try machine.toggle(now: started.addingTimeInterval(2))

        XCTAssertFalse(machine.isRecording)
        XCTAssertEqual(runtime.events, [
            "capture",
            "start",
            "stop:false",
            "activate:42",
            "paste:voice.m4a",
            "restoreLater:clipboard-1",
        ])
    }

    func testRecordingShorterThanHalfSecondCancelsWithoutPasting() throws {
        let runtime = MockRuntime()
        let machine = RecordingSessionMachine(runtime: runtime)
        let started = Date(timeIntervalSince1970: 100)

        try machine.toggle(now: started)
        try machine.toggle(now: started.addingTimeInterval(0.2))

        XCTAssertFalse(machine.isRecording)
        XCTAssertEqual(runtime.events, [
            "capture",
            "start",
            "stop:true",
            "restoreNow:clipboard-1",
        ])
    }

    func testMissingOutputThrowsAndRestoresClipboardWithoutPasting() throws {
        let runtime = MockRuntime()
        runtime.outputURL = nil
        let machine = RecordingSessionMachine(runtime: runtime)
        let started = Date(timeIntervalSince1970: 100)

        try machine.toggle(now: started)
        XCTAssertThrowsError(try machine.toggle(now: started.addingTimeInterval(2))) { error in
            XCTAssertEqual(error as? RecordingSessionError, .noUsableAudio)
        }

        XCTAssertFalse(machine.isRecording)
        XCTAssertEqual(runtime.events, [
            "capture",
            "start",
            "stop:false",
            "restoreNow:clipboard-1",
        ])
    }

    func testNewRecordingStartsBeforeClipboardRestorationCompletes() throws {
        let runtime = MockRuntime()
        let machine = RecordingSessionMachine(runtime: runtime)
        let started = Date(timeIntervalSince1970: 100)

        try machine.toggle(now: started)
        try machine.toggle(now: started.addingTimeInterval(2))
        try machine.toggle(now: started.addingTimeInterval(2.01))
        XCTAssertTrue(machine.isRecording)
        runtime.completeRestore()
        XCTAssertTrue(machine.isRecording)
        try machine.toggle(now: started.addingTimeInterval(3))
        try machine.toggle(now: started.addingTimeInterval(3.01))
        XCTAssertTrue(machine.isRecording)
        XCTAssertEqual(Array(runtime.events.suffix(2)), ["capture", "start"])
    }

    func testPasteFailureDeletesOutputBeforeRestoringClipboard() throws {
        let runtime = MockRuntime()
        runtime.pasteError = MockFailure.paste
        let machine = RecordingSessionMachine(runtime: runtime)
        let started = Date(timeIntervalSince1970: 100)

        try machine.toggle(now: started)
        XCTAssertThrowsError(try machine.toggle(now: started.addingTimeInterval(2)))

        XCTAssertEqual(runtime.events, [
            "capture",
            "start",
            "stop:false",
            "activate:42",
            "paste:voice.m4a",
            "delete:voice.m4a",
            "restoreNow:clipboard-1",
        ])
    }

    func testShutdownClearsActiveAndCachedRecordings() throws {
        let runtime = MockRuntime()
        let machine = RecordingSessionMachine(runtime: runtime)

        try machine.toggle(now: Date(timeIntervalSince1970: 100))
        machine.shutdown()

        XCTAssertFalse(machine.isRecording)
        XCTAssertEqual(runtime.events, ["capture", "start", "shutdown"])
    }
}

private enum MockFailure: Error {
    case paste
}

private final class MockRuntime: RecordingSessionRuntime {
    var events: [String] = []
    var outputURL: URL? = URL(fileURLWithPath: "/tmp/voice.m4a")
    var pasteError: Error?
    var restoreCompletion: (() -> Void)?

    func captureContext(at date: Date) -> RecordingContext {
        events.append("capture")
        return RecordingContext(
            clipboardToken: "clipboard-1",
            frontmostApplicationPID: 42,
            startedAt: date
        )
    }

    func startRecording() throws {
        events.append("start")
    }

    func stopRecording(cancel: Bool) -> URL? {
        events.append("stop:\(cancel)")
        return cancel ? nil : outputURL
    }

    func activateApplication(pid: Int32?) {
        events.append("activate:\(pid.map(String.init) ?? "nil")")
    }

    func pasteAudioFile(_ url: URL) throws {
        events.append("paste:\(url.lastPathComponent)")
        if let pasteError { throw pasteError }
    }

    func deleteRecording(at url: URL) {
        events.append("delete:\(url.lastPathComponent)")
    }

    func shutdownRecordingStorage() {
        events.append("shutdown")
    }

    func restoreClipboardNow(token: String) {
        events.append("restoreNow:\(token)")
    }

    func restoreClipboardLater(token: String) {
        events.append("restoreLater:\(token)")
    }

    func restoreClipboardLater(token: String, completion: @escaping () -> Void) {
        events.append("restoreLater:\(token)")
        restoreCompletion = completion
    }

    func completeRestore() {
        let completion = restoreCompletion
        restoreCompletion = nil
        completion?()
    }
}

private final class ClipboardRuntime: RecordingSessionRuntime {
    var value = "original"
    var count = 1
    var clipboard = ClipboardTransaction<String>()
    var token = 0
    var pastes = 0
    var activations = 0
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    deinit { try? FileManager.default.removeItem(at: file) }
    func captureContext(at date: Date) -> RecordingContext {
        token += 1
        return RecordingContext(clipboardToken: String(token), frontmostApplicationPID: 42, startedAt: date)
    }
    func startRecording() throws { try Data("audio".utf8).write(to: file) }
    func stopRecording(cancel: Bool) -> URL? {
        if cancel { try? FileManager.default.removeItem(at: file); return nil }
        return file
    }
    func activateApplication(pid: Int32?) { activations += 1 }
    func pasteAudioFile(_ url: URL) throws {
        pastes += 1
        clipboard.preparePaste(snapshot: value, changeCount: count)
        count += 1
        value = "audio"
        clipboard.didWrite(token: String(token), changeCount: count)
    }
    func deleteRecording(at url: URL) { try? FileManager.default.removeItem(at: url) }
    func shutdownRecordingStorage() {}
    func restoreClipboardNow(token: String) {
        if let snapshot = clipboard.restore(token: token, changeCount: count) {
            value = snapshot; count += 1
        }
    }
    func restoreClipboardLater(token: String, completion: @escaping () -> Void) {}
}
