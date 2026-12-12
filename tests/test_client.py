import json
import tempfile
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from threading import Thread

from atlas_inbox.review.client import AtlasClient, ReviewError


class ClientTests(unittest.TestCase):
    def test_foreign_endpoint_is_rejected_before_token_is_read(self):
        for endpoint in [
            'https://example.org/mcp',
            'http://127.0.0.1.evil/mcp',
            'http://localhost@evil/mcp',
            'file:///tmp/mcp',
            'http://localhost/mcp?token=__NON_CREDENTIAL_FIXTURE_A__',
        ]:
            with self.subTest(endpoint=endpoint), self.assertRaises(ReviewError):
                AtlasClient(endpoint)

    def test_real_http_envelope_auth_errors_redirects_and_text_ack(self):
        state = {'mode': 'read', 'calls': 0}
        secret = '__NON_CREDENTIAL_FIXTURE_B__'

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                state['calls'] += 1
                state['authorized'] = self.headers.get('Authorization') == 'Bearer ' + secret
                payload = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
                state['tool'] = payload['params']['name']
                if state['mode'] == 'error':
                    self.send_response(500)
                    self.end_headers()
                    self.wfile.write(secret.encode())
                    return
                if state['mode'] == 'redirect':
                    self.send_response(307)
                    self.send_header('Location', 'http://example.org/steal')
                    self.end_headers()
                    return
                self.send_response(200)
                self.end_headers()
                text = (
                    json.dumps({'name': 'Test', 'path': '/test'})
                    if state['mode'] == 'read'
                    else 'Tags added.'
                )
                self.wfile.write(
                    json.dumps(
                        {'jsonrpc': '2.0', 'id': 1, 'result': {'content': [{'type': 'text', 'text': text}]}}
                    ).encode()
                )

        with tempfile.TemporaryDirectory() as directory:
            token = Path(directory) / 'token'
            token.write_text(secret)
            server = HTTPServer(('127.0.0.1', 0), Handler)
            thread = Thread(target=server.serve_forever, daemon=True)
            thread.start()
            self.addCleanup(server.server_close)
            self.addCleanup(server.shutdown)
            client = AtlasClient('http://127.0.0.1:%s/mcp' % server.server_port, token)
            self.assertEqual(client.call('library_info')['path'], '/test')
            self.assertTrue(state['authorized'])
            state['mode'] = 'write'
            self.assertEqual(
                client.call('add_tags', {'item_ids': ['test'], 'tags': ['ui']}), {'acknowledged': True}
            )
            for mode in ['error', 'redirect']:
                state['mode'] = mode
                with self.assertRaises(ReviewError) as caught:
                    client.call('library_info')
                self.assertNotIn(secret, str(caught.exception))
            self.assertEqual(state['calls'], 4)


if __name__ == '__main__':
    unittest.main()
