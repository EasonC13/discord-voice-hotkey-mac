#!/usr/bin/env python3
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CORE = ROOT / "Sources/DiscordVoiceHotkeyCore/DefaultShortcut.swift"
HOTKEY = ROOT / "Sources/DiscordVoiceHotkey/HotKey.swift"


def test_control_r_is_the_default_shortcut() -> None:
    assert CORE.exists(), "Default shortcut policy is missing"
    core = CORE.read_text(encoding="utf-8")
    hotkey = HOTKEY.read_text(encoding="utf-8")

    assert "static let keyCode: UInt32 = 15" in core
    assert "static let carbonModifiers: UInt32 = 1 << 12" in core
    assert 'static let displayName = "⌃R"' in core
    assert "keyCode: DefaultShortcut.keyCode" in hotkey
    assert "carbonModifiers: DefaultShortcut.carbonModifiers" in hotkey
    assert "displayName: DefaultShortcut.displayName" in hotkey


if __name__ == "__main__":
    from test_quiet_ux import test_quiet_ux
    test_quiet_ux()
    test_control_r_is_the_default_shortcut()
    hotkey = HOTKEY.read_text(encoding="utf-8")
    app = (ROOT / "Sources/DiscordVoiceHotkey/AppDelegate.swift").read_text(encoding="utf-8")
    assert "GetEventParameter" in hotkey, "Multiple hotkeys must route by unique Carbon ID"
    assert "kEventHotKeyReleased" in hotkey, "Held presses must reset only on release"
    assert "HotKeyPressGate" in hotkey
    assert "CancelShortcut.matches" in app, "Reject reserved Ctrl+E explicitly"
    assert "cancelHotKey = try GlobalHotKey" in app
    assert "self?.cancelRecording()" in app
    assert "machine.cancel()" in app
