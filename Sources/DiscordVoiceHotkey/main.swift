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

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--diagnostics-smoke" {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.accessory)
    do {
        try DiagnosticsWindow.smoke(exportURL: URL(fileURLWithPath: CommandLine.arguments[2]))
        print("Native diagnostics UI/copy/export smoke passed")
        exit(0)
    } catch { exit(3) }
}

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--quiet-smoke" {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.accessory)
    do {
        try AppDelegate.quietSmoke(logURL: URL(fileURLWithPath: CommandLine.arguments[2]))
        print("Packaged quiet launch/error/focus smoke passed")
        exit(0)
    } catch { exit(4) }
}

// Read-only CLI: does not create AppKit UI, open the mic or change the clipboard.
if CommandLine.arguments.count == 2, CommandLine.arguments[1] == "--diagnostics" {
    print(Diagnostics.shared.text)
    exit(0)
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.run()
