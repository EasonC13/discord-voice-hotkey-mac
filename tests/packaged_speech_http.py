"""Exercise the HTTP adapter inside the actual installed DMG executable.

No provider credentials, live user audio, or external service is involved. A
runner-local tailnet-range alias permits the exact production URL validation.
"""
import json
import pathlib
import subprocess
import sys
import tempfile
import threading
import wave
from http.server import BaseHTTPRequestHandler, HTTPServer

binary = sys.argv[1]
# Do this BEFORE installing any loopback alias. macOS exempts loopback routes
# from ATS, even with a 100.* alias: the old fixture masked the shipped -1022.
# Exercise the real production POST in the signed app against its actual URL.
# A hosted runner need not join the owner's private tailnet; an explicit native
# reachability error proves ATS admission, NOT successful recognition.
with tempfile.TemporaryDirectory() as directory:
    fixture = pathlib.Path(directory) / 'synthetic.wav'
    with wave.open(str(fixture), 'wb') as audio:
        audio.setnchannels(1); audio.setsampwidth(2); audio.setframerate(16000)
        audio.writeframes(b'\0\0' * 1600)
    result = subprocess.run([binary, '--speech-probe', 'http://100.81.16.55:18778', str(fixture)],
                            capture_output=True, text=True, timeout=165)
    print('Real non-loopback tailnet URLSession probe:', result.returncode, result.stdout.strip(), flush=True)
    assert 'code=-1022' not in result.stdout, 'ATS blocked the actual private URL'
    if result.returncode:
        assert result.returncode == 1, (result.returncode, result.stderr)
        assert any('network transportError code=%d' % code in result.stdout
                   for code in [-1001, -1003, -1004, -1005, -1006, -1009, -1018]) or \
               'network httpResponse code=' in result.stdout, (result.stdout, result.stderr)
        print('ATS admission PASS; real backend recognition NOT established on this runner', flush=True)
    else:
        print('Real backend returned a nonempty transcript to the packaged client', flush=True)
address = '100.64.0.254'
subprocess.run(['sudo', 'ifconfig', 'lo0', 'alias', address, '255.255.255.255'], check=True)
received = []
mode = 'ok'
class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def do_POST(self):
        received.append((self.path, self.headers.get('Content-Type'),
                         self.rfile.read(int(self.headers['Content-Length']))))
        status = 302 if mode == 'redirect' else 503 if mode == 'error' else 200
        self.send_response(status)
        self.send_header('Content-Type', 'application/json')
        if mode == 'redirect': self.send_header('Location', 'http://127.0.0.1:9/forbidden')
        self.end_headers()
        self.wfile.write(json.dumps({'text': '' if mode == 'empty' else 'Synthetic fixture transcript.'}).encode())
server = HTTPServer((address, 0), Handler)
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()
try:
    with tempfile.TemporaryDirectory() as directory:
        fixture = pathlib.Path(directory) / 'synthetic.wav'
        with wave.open(str(fixture), 'wb') as audio:
            audio.setnchannels(1); audio.setsampwidth(2); audio.setframerate(16000)
            audio.writeframes(b'\0\0' * 1600)
        url = 'http://%s:%d' % (address, server.server_port)
        for server_url in ['http://example.com', 'http://100.63.255.255', 'http://100.128.0.0',
                           'http://100.81.16.55.evil.invalid', 'http://0100.81.16.55',
                           'http://100.81.16.55:18778/?token=secret', 'https://user:secret@example.com']:
            result = subprocess.run([binary, '--speech-smoke', server_url, str(fixture)],
                                    capture_output=True, text=True, timeout=10)
            assert result.returncode == 1, result.returncode
            assert 'transportError' not in result.stdout and 'httpResponse' not in result.stdout, result.stdout
        print('Packaged production endpoint rejects public HTTP, malformed literals and URL credentials PASS')
        for mode in ['ok', 'error', 'empty', 'redirect']:
            result = subprocess.run([binary, '--speech-smoke', url, str(fixture)],
                                    capture_output=True, text=True, timeout=30)
            assert (result.returncode == 0) == (mode == 'ok'), (mode, result.returncode, result.stderr)
            if mode == 'redirect':
                assert 'network httpResponse code=302' in result.stdout, result.stdout
            assert fixture.exists()
        assert len(received) == 4
        assert all(path == '/v1/audio/transcriptions' and content == 'audio/wav' and body == fixture.read_bytes()
                   for path, content, body in received)
        print('Packaged native HTTP: success, HTTP failure, empty transcript, redirect refusal, exact audio bytes PASS')
finally:
    server.shutdown(); server.server_close(); thread.join()
    subprocess.run(['sudo', 'ifconfig', 'lo0', '-alias', address], check=True)
