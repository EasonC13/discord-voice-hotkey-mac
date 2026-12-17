#!/usr/bin/env python3
from pathlib import Path
r = Path(__file__).resolve().parents[1]
app = (r / 'Sources/DiscordVoiceHotkey/AppDelegate.swift').read_text()
main = (r / 'Sources/DiscordVoiceHotkey/main.swift').read_text()
hotkey = (r / 'Sources/DiscordVoiceHotkey/HotKey.swift').read_text()
assert 'muteHotKey = try GlobalHotKey' in app, 'Missing global Cmd+M route'
assert 'MicrophoneMuteShortcut.matches' in app, 'Missing explicit custom shortcut collision policy'
assert 'muteController.startRecording' in app, 'Audio/text start must share verified unmute admission'
assert 'isInputMuted: muteController.isInputMuted' in app, 'Icon must reflect actual mute readback'
assert 'button.toolTip = nil' in app
assert '--microphone-status' in main, 'Read-only CLI must discover real HAL support'
assert hotkey.count('GetEventParameter') >= 1
print('Microphone mute wiring/quiet contract passed')
