#!/usr/bin/env python3
"""Source/installed plist boundary; runtime admission is tested separately."""
import pathlib
import plistlib
import sys

root = pathlib.Path(__file__).resolve().parents[1]
path = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else root / 'Resources/Info.plist'
ats = plistlib.loads(path.read_bytes())['NSAppTransportSecurity']
assert ats == {'NSExceptionDomains': {
    '100.64.0.0/10': {'NSExceptionAllowsInsecureHTTPLoads': True}
}}, 'Only the literal tailnet IPv4 range may opt out of HTTP ATS; no global/local/TLS exceptions'
print('Narrow tailnet-only ATS plist policy PASS')
