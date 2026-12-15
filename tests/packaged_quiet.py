#!/usr/bin/env python3
"""Run real AppKit launch/error routing in the installed universal bundle.
No mic, network or permission requests. A modal regression times out/fails CI.
"""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

with tempfile.TemporaryDirectory() as directory:
    log = Path(directory) / 'quiet-events.json'
    result = subprocess.run([sys.argv[1], '--quiet-smoke', str(log)],
                            capture_output=True, text=True, timeout=15)
    assert result.returncode == 0, (result.returncode, result.stdout, result.stderr)
    assert 'Packaged quiet launch/error/focus smoke passed' in result.stdout
    events = json.loads(log.read_text())
    assert any(e['stage'] == 'hotkeyAudio' and e['outcome'] == 'failed' and e['code'] == 1 for e in events)
    for stage in ['recording', 'stopAudio', 'stopText', 'hotkeyText', 'hotkeyCancel', 'network', 'recovery']:
        assert any(e['stage'] == stage and e['outcome'] == 'failed' for e in events), stage
    assert log.stat().st_mode & 0o777 == 0o600
    assert len(events) <= 256
    assert all(set(event) <= {'date', 'stage', 'outcome', 'code'} for event in events)
    # Read-only CLI must exit without a window, mic, clipboard or event loop.
    cli = subprocess.run([sys.argv[1], '--diagnostics'], capture_output=True, text=True, timeout=5)
    assert cli.returncode == 0, cli.stderr
print('Packaged quiet UX and read-only diagnostics CLI passed')
