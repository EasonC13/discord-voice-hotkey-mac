# Discord Voice Hotkey for macOS

**English** | [繁體中文](README.zh-TW.md)

[![Build macOS DMG](https://github.com/EasonC13/discord-voice-hotkey-mac/actions/workflows/build-dmg.yml/badge.svg)](https://github.com/EasonC13/discord-voice-hotkey-mac/actions/workflows/build-dmg.yml)

A native macOS menu bar app for recording and pasting audio attachments into Discord or any other app that accepts pasted files.

## Download

Download the latest DMG from [GitHub Releases](https://github.com/EasonC13/discord-voice-hotkey-mac/releases/latest).

## Install

1. Open `Discord-Voice-Hotkey-*.dmg`.
2. Drag **Discord Voice Hotkey.app** into the **Applications** shortcut.
3. Open the app from Applications.
   - Releases are ad-hoc signed but not Apple-notarized. On first launch, you may need to right-click the app and choose **Open**.
4. Open the menu bar menu and choose **Enable Microphone…** and **Enable Accessibility…** to grant permissions. Launch never requests them automatically. Microphone first-use authorization is a macOS-owned prompt; return to the input and start recording after granting access.

No Homebrew, Hammerspoon, FFmpeg, or background terminal process is required.

## Use

1. Keep the app running from the microphone icon in the macOS menu bar.
2. Put the cursor in a Discord message box.
3. Press `Control + R` once to start recording.
4. Press it again to stop, paste the audio attachment, and send it automatically 0.2 seconds later.

Automatic sending is enabled by default. Turn **Send Automatically After Paste (0.2s)** off from the menu bar if you only want to stage the attachment. For safety, the app skips Enter if focus moved away from the original target app during the 0.2-second interval.

The app records through AVFoundation, then uses macOS's built-in `afconvert` and a local Ogg muxer to send **Opus audio in an `.ogg` container**. This gives Discord and Hermes-compatible agents an unambiguous `audio/ogg` attachment without requiring Homebrew or FFmpeg. If macOS cannot complete the conversion, the original `.m4a` recording is preserved and sent instead of losing the message.

### Default input mute (v2.6)

- **Command+M** globally toggles the **current default input device's CoreAudio input-main mute**, if that device exposes a writable mute property. This deliberately replaces the foreground app's usual **Minimize** shortcut while this app is running and registration succeeds. Held presses toggle once.
- **Recent recordings:** the last **10** finished recordings stay **in memory only** (cleared on quit). If ⌃R pasted into the wrong window, focus the right input and press **⌃⌘R** to paste the latest recording again (never presses Enter). Menu bar → **Recent Recordings** copies any of the 10 to the clipboard. Recordings cancelled with ⌃E are kept too (labelled "cancelled"). Each entry shows its time and length in seconds.
- After this app mutes an initially unmuted input, a second Command+M restores it. The menu-bar icon becomes a **red slashed microphone** while the supported input reports muted, including if you mute during an active recording. Recording otherwise uses orange. Idle follows the system appearance.
- While idle and **muted by this app**, **Ctrl+R / Ctrl+T** (or the custom audio shortcut) restores the same input first, verifies readback, then starts recording **with that one press**. Failed or unsafe restoration leaves recording idle and records diagnostics. Stop mode selection and **Ctrl+E** cancellation remain unchanged; cancel does not implicitly change device mute.
- After sleep, the same app-muted input can be restored by ⌘M or when starting a recording (⌃R / ⌃T). Wake itself never unmutes. If already stuck or after relaunch, verify your default microphone, then choose **Unmute Current Input** in the menu bar. This explicit action can also clear a pre-existing mute, but never switches devices. It is shown only for a supported, muted default input.
- This is **not a system-wide microphone kill switch**: apps explicitly using a different input are unaffected, and driver behavior matters. Device-property readback is not a physical acoustic-silence test. Unsupported/read-only/channel-only mute, Bluetooth (conservatively refused because of historical input/output mute coupling), missing input and errors are shown only in the menu/diagnostics. There is **no volume-zero workaround, dummy input, driver installation or automatic device switch**.
- Menu status is English; failures never open popups, tooltips or focus changes. Command+M is also reserved against new custom audio shortcuts. A previously saved Command+M collision remains saved but disables both conflicting registrations until **Change Shortcut…** resolves it; the menu and metadata diagnostics explain this without a warning popup.

Read real device support without starting AppKit or recording audio:

```bash
"/Applications/Discord Voice Hotkey.app/Contents/MacOS/DiscordVoiceHotkey" --microphone-status
```

See [native acceptance and remaining hardware checks](docs/v2.6.0-microphone-mute-acceptance.md). This release does not claim to repair the user's previously unsupported text-paste target.

### Cancel recording

Press `Control + E` (letter E) (or choose **Cancel Recording** in the menu) to stop and discard only the current recording, at any duration. Nothing is pasted or sent and the app stays idle. Press `Control + R` explicitly to start a fresh recording; press it again to finish normally. Ctrl+E while idle does nothing, including leaving the clipboard untouched. Held keys do not repeat actions.

Ctrl+E, Ctrl+T and Command+M are reserved: choosing them as an audio shortcut is rejected. If an older saved audio shortcut conflicts, the app records the conflict in local diagnostics (without a popup) and leaves recording hotkeys disabled until you choose a different audio shortcut; it does not overwrite your saved setting or silently steal the binding. Other custom audio shortcuts are unchanged. Ctrl+1 is no longer reserved or registered as a cancellation shortcut.

### Custom shortcut

Open the menu bar icon and choose **Change Shortcut…**, then press any combination containing at least one modifier key. The shortcut is applied immediately and saved across app restarts. Updating the app does not overwrite a shortcut you previously customized.

### Clipboard behavior

Recording can start again immediately while a previous clipboard restore is pending. The app snapshots the clipboard immediately before pasting audio, then restores it approximately 1.5 seconds after the latest paste. Consecutive pastes share the original pre-burst clipboard, never a temporary audio attachment. If you copy something new during recording or the restore window, your newer clipboard takes priority. Cancelling a new recording does not prematurely restore a previous paste.

Recordings shorter than 0.5 seconds are cancelled. Temporary audio-attachment recordings are removed after 30 minutes; transcription recovery audio follows the explicit Copy/Discard policy below.

## Using it with Hermes Agent

This app records and sends the audio file. [Hermes Agent](https://github.com/NousResearch/hermes-agent) can then automatically transcribe Discord voice attachments and treat the transcript as a normal message.

For the maintainer's tested low-latency workflow—fast provisional STT, background `large-v3` verification, silent agreement, material-only correction, side-effect safety, and the reusable Hermes skill—see **[Optimizing Hermes Agent voice control](docs/hermes-agent-dual-pass-stt.md)**.

### Selected transcription route

The maintainer's current route is the private subscription-backed service described below, with **no local/GPU or paid API fallback**. The older dual-pass/local-Whisper documents are historical integrations, not the app's current provider or automatic fallback.

### Transcribe and paste text (v2.5)

- While idle, **Ctrl+R or Ctrl+T starts the same recording**. The starting shortcut does not choose a mode.
- While recording, **Ctrl+R** (or your saved custom audio shortcut) stops and delivers the audio attachment as before. **Ctrl+T** stops and requests transcription, then pastes **text only, without Enter**. **Ctrl+E** discards the active recording.
- Choose **Transcription Server URL…** to change the server. Default: `http://100.81.16.55:18778`. The Mac must be connected to Tailscale as the endpoint owner's account. No API key or subscription credential belongs in the app. A custom audio shortcut that conflicts with Ctrl+E or Ctrl+T is rejected without overwriting saved settings.
- Network recognition runs asynchronously after the microphone is released. You can immediately start another recording. This revokes automatic paste authority for older results, but retains their text for explicit Copy.
- Text delivery supports ordinary accessible text inputs, not only Discord. It requires the original app, window, focused input, text and selection to remain unchanged, with supported Accessibility change notifications. Unsupported AX targets, secure fields, focus changes (including away-and-back), navigation/layout changes, or uncertain delivery require **Recover Transcript / Retry Audio… → Copy Text**. It never activates an old window, overwrites the clipboard merely because focus changed, or auto-sends text.
- Recovery audio is stored privately in `~/Library/Application Support/DiscordVoiceHotkey/SpeechRecovery/` until **Copy Text** or **Discard Audio and Transcript**. Failed requests can be retried manually, including after relaunch. Retry results always require Copy. Text stays in memory only; after quitting, retry the retained audio. Successful automatic pastes also retain explicit Copy recovery, because a posted keyboard event does not prove that the target consumed it.
- There are no transcript/request logs and no automatic retries. The server forwards audio to an undocumented ChatGPT subscription transcription backend; audio is **not local-only**. Availability, retention, model identity and subscription accounting are not guaranteed. No prompts or conversation context are sent.

See [Private speech endpoint](docs/private-speech-endpoint.md) for the wire contract, owner-only identity check and deployment boundaries. This default private service is not available to arbitrary users of this public app; other operators must deploy their own authorized server and change the URL.

## Private HTTP repair (v2.5.3)

Fixes native URLSession error **-1022 (App Transport Security requires a secure connection)**
for the existing private Tailscale server. The default URL is unchanged; no server
setting change is needed. Only literal `100.64.0.0/10` HTTP receives an ATS exception,
not public HTTP, local hostnames or arbitrary loads. HTTPS certificate validation
and redirect refusal remain unchanged. Input-lease diagnostics now identify which
safe prerequisite failed without recording input contents. An unsupported target
still requires explicit **Copy Text**; this release does not claim the user's Mac
paste target was repaired. [Evidence and limitations](docs/v2.5.3-transport-acceptance.md).

## Quiet operation and diagnostics (v2.5.2)

There are **no hover tooltips, first-launch help windows, automatic error alerts,
notifications or focus activation** during launch, recording, cancellation or
transcription. Failure never opens a modal dialog. The mic icon still changes
while recording. Status and permission information appears only inside the menu
you open; **Show / Copy / Export Diagnostics**, settings and recovery windows are
explicit menu actions. Recording requires already-granted mic permission; an
ungranted hotkey attempt fails quietly rather than opening a permission prompt.
Audio delivery never brings an old app forward: if its original target is no
longer frontmost, paste/send is skipped. Ctrl+R audio auto-send, Ctrl+T text-only
(no Enter), Ctrl+E cancellation and clipboard safeguards otherwise remain intact.

Diagnostics retain the latest **256 metadata-only events** across relaunches,
with closed stage/outcome names and numeric codes, not speech, credentials,
URLs, AX values or clipboard contents. Nothing is uploaded automatically.
The exact persistent file is:

```text
~/Library/Application Support/DiscordVoiceHotkey/Diagnostics/events.json
```

Read it without opening any window:

```bash
"/Applications/Discord Voice Hotkey.app/Contents/MacOS/DiscordVoiceHotkey" --diagnostics
# Or inspect the bounded JSON file directly:
cat "$HOME/Library/Application Support/DiscordVoiceHotkey/Diagnostics/events.json"
```

Use **Copy Diagnostics** if disk persistence fails; in-memory evidence remains.
A startup `hotkeyAudio failed code=1` records a reserved saved binding: choose
**Change Shortcut…**. Recording/stop/recovery failures are also recorded without
blocking the next attempt. **Recover Transcript / Retry Audio…** remains the
explicit route for retained transcription audio and text.

macOS-owned security dialogs cannot be suppressed by this app: Gatekeeper on
first open, microphone authorization requested from the permission menu,
Accessibility in System Settings, and potentially Local Network access when
using a private endpoint. The app neither bypasses permissions nor promises to
hide OS privacy UI. Physical Ctrl+T start/stop and actual target text insertion
still require verification on the user's Mac; CI does not prove them.

## Permissions

- **Microphone**: records audio through AVFoundation.
- **Accessibility**: sends `Command + V` to the app that was active when recording began.

The menu bar menu shows the current status of both permissions and links directly to the relevant System Settings pages.

## System requirements

- macOS 13 Ventura or newer
- Apple Silicon or Intel Mac supported by the GitHub macOS universal build environment

## Build locally

```bash
swift test
scripts/build-dmg.sh dev
scripts/smoke-test-app.sh
```

The build script:

- compiles the release Swift executable
- creates a real `.app` bundle
- performs ad-hoc code signing and strict signature verification
- builds and verifies the DMG with `hdiutil`
- generates a portable SHA-256 file

## Architecture

- **AppKit** menu bar application
- **Carbon** global hotkey registration
- **AVFoundation** native recording, converted with built-in `afconvert` to Opus
- **Local Ogg muxer** wraps Opus packets without FFmpeg or network services
- **NSPasteboard** clipboard snapshot, file paste, and restoration
- **Core Graphics** synthetic `Command + V` after Accessibility authorization
- **Swift Package Manager** build and XCTest suite

## License

MIT
