#!/usr/bin/env python3
"""Installed bundle: read-only real HAL discovery + injected native icon test."""
import subprocess
import sys
import tempfile
from pathlib import Path
binary = sys.argv[1]
cli = subprocess.run([binary, '--microphone-status'], capture_output=True, text=True, timeout=10)
assert cli.returncode == 0, cli.stderr
assert cli.stdout.startswith('microphone state='), cli.stdout
assert 'property readback is not an acoustic-silence test' in cli.stdout
print('Real HAL discovery (no audio capture): ' + cli.stdout.strip())
with tempfile.TemporaryDirectory() as directory:
    result = subprocess.run([binary, '--mute-ui-smoke', str(Path(directory) / 'mute-events.json')],
                            capture_output=True, text=True, timeout=15)
    assert result.returncode == 0, (result.returncode, result.stdout, result.stderr)
    assert 'Packaged mute icon/readback/focus smoke passed' in result.stdout
print('Packaged mute icon/readback/quiet smoke passed; physical microphone silence unverified')
