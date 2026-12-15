#!/usr/bin/env python3
"""Private tailnet speech ingress. No OAuth, transcript or request logging.

Run on the Tailscale host, not in the credential-owning container. Identity is
resolved by the host daemon, never trusted from HTTP headers. Configuration is
operator-owned and must not be included in a desktop artifact.
"""
import argparse
import ipaddress
import json
import os
from pathlib import Path
import signal
import socket
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

LIMIT = 25 * 1024 * 1024


def authorized(identity, owner):
    return (isinstance(identity, dict)
            and isinstance(identity.get('UserProfile'), dict)
            and isinstance(identity.get('Node'), dict)
            and identity['UserProfile'].get('LoginName') == owner
            and not identity['Node'].get('Tags'))


def whois(address):
    try:
        value = ipaddress.ip_address(address)
        if value.version != 4 or value not in ipaddress.ip_network('100.64.0.0/10'):
            return {}
        result = subprocess.run(['tailscale', 'whois', '--json', address],
                                capture_output=True, timeout=5, check=True)
        return json.loads(result.stdout)
    except Exception:
        return {}


def recognize(audio, suffix, config):
    # This directory is the host-side private bind mount of the owning container.
    with tempfile.TemporaryDirectory(prefix='speech-', dir=config['host_intake']) as directory:
        source = Path(directory) / ('audio' + suffix)
        source.write_bytes(audio)
        source.chmod(0o600)
        target = Path(config['container_intake']) / Path(directory).name / source.name
        output = target.with_suffix('.txt')
        command = ['docker', 'exec', '--user', 'clawd', config['container'],
                   config['python'], config['helper'], '--input', str(target),
                   '--output', str(output), '--credential-label', config['credential_label'], '--timeout', '45']
        # The helper has its own hard HTTP budget. Outer timeout does not interrupt
        # token rotation inside docker: docker exec client death alone is not a
        # kill guarantee. Owner-side helper normally finishes within that budget.
        result = subprocess.run(command, capture_output=True, timeout=120)
        if result.returncode != 0:
            raise RuntimeError('recognition unavailable')
        text = source.with_suffix('.txt').read_text(encoding='utf-8').strip()
        if not text or len(text.encode('utf-8')) > 2 * 1024 * 1024:
            raise RuntimeError('invalid transcript')
        return text


class Server(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(self, address, config, identity=whois, transcriber=recognize):
        self.config, self.identity, self.transcriber = config, identity, transcriber
        self.admission = threading.BoundedSemaphore(1)
        self.connections = threading.BoundedSemaphore(8)
        super().__init__(address, Handler)

    def process_request(self, request, client_address):
        if not self.connections.acquire(blocking=False):
            request.close()
            return
        try:
            super().process_request(request, client_address)
        except Exception:
            self.connections.release()
            raise

    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self.connections.release()

    def handle_error(self, request, client_address):
        pass  # No request paths, bodies, tokens or upstream exceptions in logs.


class Handler(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.0'

    def setup(self):
        super().setup()
        self.connection.settimeout(10)

    def log_message(self, *args):
        pass

    def respond(self, status, value):
        data = json.dumps(value, ensure_ascii=False).encode('utf-8')
        self.send_response(status)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Content-Length', str(len(data)))
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        self.wfile.write(data)

    def admitted_owner(self):
        return authorized(self.server.identity(self.client_address[0]), self.server.config['owner'])

    def do_GET(self):
        if not self.admitted_owner():
            return self.respond(403, {'error': 'tailnet_owner_required'})
        if self.path != '/health':
            return self.respond(404, {'error': 'not_found'})
        self.respond(200, {'status': 'ready', 'provider': 'codex_subscription', 'fallback': False})

    def do_POST(self):
        if not self.admitted_owner():
            return self.respond(403, {'error': 'tailnet_owner_required'})
        if self.path != '/v1/audio/transcriptions':
            return self.respond(404, {'error': 'not_found'})
        if self.headers.get('Transfer-Encoding') or len(self.headers.get_all('Content-Length', [])) != 1:
            return self.respond(400, {'error': 'invalid_length'})
        try:
            size = int(self.headers['Content-Length'])
        except (ValueError, TypeError):
            return self.respond(400, {'error': 'invalid_length'})
        if not 0 < size <= LIMIT:
            return self.respond(413, {'error': 'audio_size_limit'})
        suffix = {'audio/mp4': '.m4a', 'audio/ogg': '.ogg', 'audio/wav': '.wav',
                  'audio/mpeg': '.mp3'}.get(self.headers.get('Content-Type'))
        if suffix is None:
            return self.respond(415, {'error': 'unsupported_audio'})
        if not self.server.admission.acquire(blocking=False):
            return self.respond(429, {'error': 'busy_retry_manually'})
        try:
            deadline, data = time.monotonic() + 20, bytearray()
            while len(data) < size:
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise TimeoutError()
                self.connection.settimeout(min(remaining, 10))
                chunk = self.rfile.read1(min(65536, size - len(data)))
                if not chunk:
                    raise ValueError()
                data.extend(chunk)
            text = self.server.transcriber(bytes(data), suffix, self.server.config)
            self.respond(200, {'text': text, 'provider': 'codex_subscription', 'fallback': False})
        except (TimeoutError, socket.timeout):
            self.respond(408, {'error': 'request_timeout'})
        except Exception:
            self.respond(503, {'error': 'recognition_unavailable_audio_retained_on_client'})
        finally:
            self.server.admission.release()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--config', required=True, type=Path)
    args = parser.parse_args()
    config = json.loads(args.config.read_text())
    ip = ipaddress.ip_address(config['bind'])
    if ip.version != 4 or ip not in ipaddress.ip_network('100.64.0.0/10'):
        raise SystemExit('Only an explicit tailnet IPv4 bind is permitted')
    os.umask(0o077)
    Path(config['host_intake']).mkdir(mode=0o700, parents=True, exist_ok=True)
    Server((str(ip), config['port']), config).serve_forever()


if __name__ == '__main__':
    main()
