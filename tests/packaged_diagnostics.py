#!/usr/bin/env python3
"""Packaged native UI smoke, only synthetic metadata; no mic or network."""
import pathlib
import subprocess
import sys
import tempfile

with tempfile.TemporaryDirectory() as directory:
    output = pathlib.Path(directory) / "diagnostics.txt"
    run = subprocess.run([sys.argv[1], "--diagnostics-smoke", str(output)],
                         capture_output=True, text=True, timeout=20)
    assert run.returncode == 0, run.stderr
    assert "Native diagnostics UI/copy/export smoke passed" in run.stdout
    text = output.read_text()
    assert "Voice Hotkey 2.5.3" in text
    assert "httpResponse code=503" in text
    assert "No transcript, audio, credentials" in text
    assert output.stat().st_mode & 0o777 == 0o600
print("Packaged diagnostics smoke passed")
