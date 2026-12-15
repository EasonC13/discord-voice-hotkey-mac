import AppKit
import DiscordVoiceHotkeyCore

// Package-level transport acceptance hook. Never opens the microphone, prints
// a transcript, logs provider errors, or changes stored settings.
if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--speech-smoke" {
    let server = CommandLine.arguments[2]
    let audio = URL(fileURLWithPath: CommandLine.arguments[3])
    Task.detached {
        do {
            let text = try await SpeechHTTPClient().transcribe(audio: audio, server: server)
            guard text == "Synthetic fixture transcript." else { exit(2) }
            print("Packaged speech HTTP smoke passed")
            exit(0)
        } catch { exit(1) }
    }
    dispatchMain()
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.run()
