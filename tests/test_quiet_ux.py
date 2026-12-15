#!/usr/bin/env python3
"""Enforce the automatic UI boundary; explicit menu UI remains available."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]

def body(source, name):
    match = re.search(r'func ' + re.escape(name) + r'\([^\n]*\)[^{]*\{', source)
    assert match, name
    start = match.end()
    depth = 1
    for i in range(start, len(source)):
        depth += (source[i] == '{') - (source[i] == '}')
        if depth == 0:
            return source[start:i]
    raise AssertionError(name)

def test_quiet_ux():
    app = (ROOT / 'Sources/DiscordVoiceHotkey/AppDelegate.swift').read_text()
    runtime = (ROOT / 'Sources/DiscordVoiceHotkey/MacRecordingRuntime.swift').read_text()
    speech = (ROOT / 'Sources/DiscordVoiceHotkey/SpeechJobs.swift').read_text()
    assert 'button.toolTip = nil' in app, 'Hover must never show recording hints'
    assert 'showFirstLaunchHelp' not in app, 'No first-launch window'
    assert 'showError' not in app, 'Runtime errors must be metadata-only'
    assert 'requestInitialPermissions' not in app + runtime, 'Startup must not request permissions'
    forbidden = ('NSAlert', 'runModal', '.activate(', 'showWindow', 'makeKeyAndOrderFront', 'NSSound', 'requestAccess', 'WithOptions')
    for name in ('applicationDidFinishLaunching', 'toggle', 'cancelRecording', 'registerTextHotKey', 'registerCancelHotKey', 'registerHotKey', 'transcribe', 'recordFailure', 'updateStatusAppearance'):
        method = body(app, name)
        for token in forbidden:
            assert token not in method, (name, token)
    for name in ('activateApplication', 'pasteAudioFile'):
        method = body(runtime, name)
        for token in forbidden:
            assert token not in method, (name, token)
    assert 'frontmostApplication?.processIdentifier == pasteTargetApplicationPID' in body(runtime, 'pasteAudioFile'), 'Audio must not paste into a changed target'
    assert 'requestAccess' in body(runtime, 'openMicrophoneSettings'), 'Permission request must be explicit'
    assert 'NSAlert' not in body(speech, 'start'), 'Async speech failures cannot open UI'
    assert 'log.record(stage, .failed, code: code)' in body(app, 'recordFailure')
    main = (ROOT / 'Sources/DiscordVoiceHotkey/main.swift').read_text()
    assert '--quiet-smoke' in main, 'Packaged native silent failure acceptance is required'

if __name__ == '__main__':
    test_quiet_ux()
    print('Quiet UX source boundary passed')
