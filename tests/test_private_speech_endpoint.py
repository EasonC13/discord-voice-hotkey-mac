import importlib.util
import pathlib
import unittest

PATH = pathlib.Path(__file__).parents[1] / 'deploy/private_speech_endpoint.py'

class EndpointTests(unittest.TestCase):
    def test_only_exact_owner_and_not_tagged_nodes_are_authorized(self):
        self.assertTrue(PATH.exists(), 'private endpoint is missing')
        spec = importlib.util.spec_from_file_location('endpoint', PATH)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        owner = 'owner@example.test'
        self.assertTrue(module.authorized({'UserProfile': {'LoginName': owner}, 'Node': {}}, owner))
        self.assertFalse(module.authorized({'UserProfile': {'LoginName': 'shared@example.test'}, 'Node': {}}, owner))
        self.assertFalse(module.authorized({'UserProfile': {'LoginName': owner}, 'Node': {'Tags': ['tag:server']}}, owner))
        self.assertFalse(module.authorized({}, owner))

class HTTPTests(unittest.TestCase):
    def test_ingress_denies_unknown_owner_and_has_real_wire_contract(self):
        import threading
        import urllib.request
        import urllib.error
        spec = importlib.util.spec_from_file_location('endpoint', PATH)
        assert spec and spec.loader
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        identity = {'UserProfile': {'LoginName': 'owner@example.test'}, 'Node': {}}
        calls = []
        def recognize(data, suffix, config):
            calls.append((data, suffix))
            return 'Synthetic speech.'
        server = module.Server(('127.0.0.1', 0), {'owner': 'owner@example.test'},
                               identity=lambda ip: identity, transcriber=recognize)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            url = 'http://127.0.0.1:%d/v1/audio/transcriptions' % server.server_port
            request = urllib.request.Request(url, data=b'fixture', headers={'Content-Type': 'audio/wav'})
            with urllib.request.urlopen(request) as response:
                import json
                self.assertEqual(json.load(response)['text'], 'Synthetic speech.')
            self.assertEqual(calls, [(b'fixture', '.wav')])
            identity.clear()
            with self.assertRaises(urllib.error.HTTPError) as error:
                urllib.request.urlopen(request)
            self.assertEqual(error.exception.code, 403)
            error.exception.close()
            self.assertEqual(len(calls), 1)
            identity.update({'UserProfile': {'LoginName': 'owner@example.test'}, 'Node': {}})
            for body, content, expected in [(b'', 'audio/wav', 413), (b'x', 'text/plain', 415)]:
                bad = urllib.request.Request(url, data=body, headers={'Content-Type': content})
                with self.assertRaises(urllib.error.HTTPError) as error:
                    urllib.request.urlopen(bad)
                self.assertEqual(error.exception.code, expected)
                error.exception.close()
            self.assertTrue(server.admission.acquire(False))
            try:
                with self.assertRaises(urllib.error.HTTPError) as error:
                    urllib.request.urlopen(request)
                self.assertEqual(error.exception.code, 429)
                error.exception.close()
            finally:
                server.admission.release()
            self.assertEqual(len(calls), 1)
        finally:
            server.shutdown()
            server.server_close()
            thread.join()

if __name__ == '__main__': unittest.main()
