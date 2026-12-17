import AppKit
import DiscordVoiceHotkeyCore

// Read-only HAL discovery, before AppKit initialization. Does not capture audio,
// modify mute, request permissions, or print device identities.
if CommandLine.arguments.count == 2, CommandLine.arguments[1] == "--microphone-status" {
    let controller = MicrophoneMuteController(backend: CoreAudioMicrophoneBackend())
    controller.refresh()
    print("microphone state=\(controller.state.rawValue) inputMuted=\(controller.isInputMuted)")
    print("Scope: default input device only; property readback is not an acoustic-silence test.")
    if let code = controller.errorCode { print("code=\(code)") }
    exit(0)
}

// Package-level transport acceptance hook. Never opens the microphone, prints
// a transcript, logs provider errors, or changes stored settings.
if CommandLine.arguments.count == 4, ["--speech-smoke", "--speech-probe"].contains(CommandLine.arguments[1]) {
    let server = CommandLine.arguments[2]
    let audio = URL(fileURLWithPath: CommandLine.arguments[3])
    let fixtureMode = CommandLine.arguments[1] == "--speech-smoke"
    let started = Date()
    Task.detached {
        do {
            let text = try await SpeechHTTPClient().transcribe(audio: audio, server: server)
            guard !fixtureMode || text == "Synthetic fixture transcript." else { exit(2) }
            print("Packaged speech HTTP smoke passed")
            exit(0)
        } catch {
            // Only closed labels/numeric codes, never an error description or transcript.
            for event in Diagnostics.shared.events where event.stage == .network && event.date >= started {
                print("network \(event.outcome.rawValue)" + (event.code.map { " code=\($0)" } ?? ""))
            }
            exit(1)
        }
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

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--mute-ui-smoke" {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.accessory)
    do {
        try AppDelegate.muteSmoke(logURL: URL(fileURLWithPath: CommandLine.arguments[2]))
        print("Packaged mute icon/readback/focus smoke passed")
        exit(0)
    } catch { exit(5) }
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
