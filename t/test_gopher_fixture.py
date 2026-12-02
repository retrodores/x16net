"""Check the shared fixture against the original wire test vectors."""
import json
from pathlib import Path
import socket
import subprocess
import tempfile
import unittest
from gopher_diag_fixture import COMPARE, NO_DOT, PAYLOAD, SHORT, digest

ROOT = Path(__file__).resolve().parents[1]


class FixtureTest(unittest.TestCase):
    def test_perl_wire_contract(self):
        vectors = dict(COMPARE)
        vectors.update({
            b'/fast': PAYLOAD, b'/slow': PAYLOAD, b'/short': SHORT,
            b'/nodot': NO_DOT, b'/cut': PAYLOAD[:4476],
            b'/x16net-fixture': b'iX16NET GOPHER FIXTURE 1\t\tinvalid\t0\r\n.\r\n',
            b'/unknown': b'',
        })
        for route in (b'fast', b'close', b'gap', b'gap-close'):
            vectors[b'/timing-' + route] = PAYLOAD
        self.assertEqual((len(PAYLOAD), digest(PAYLOAD)), (4867, 33302))
        with tempfile.TemporaryDirectory() as folder, subprocess.Popen(
            ['perl', str(ROOT / 'tools/gopher_diag_fixture.pl'), '--bind', '127.0.0.1', '--port', '0'],
            cwd=folder, text=True, stdout=subprocess.PIPE
        ) as server:
            try:
                port = int(server.stdout.readline().split(':')[1].split('.')[0])
                vectors[b'/lab'] = (
                    f'1Replay the short response\t/cut\t127.0.0.1\t{port}\r\n'
                    f'1Open the full response\t/timing-fast\t127.0.0.1\t{port}\r\n.\r\n'
                ).encode('ascii')
                for route, expected in vectors.items():
                    with self.subTest(route=route), socket.create_connection(('127.0.0.1', port), timeout=5) as peer:
                        peer.sendall(route + b'\r\n')
                        with peer.makefile('rb') as reply:
                            self.assertEqual(reply.read(), expected)
            finally:
                server.terminate()

    def test_reference_counts_and_case_order(self):
        contract = json.loads((ROOT / 'diagnostics/gopher/fixture.json').read_text())
        for name, body in contract['bodies'].items():
            if name != 'lab':
                data = body['ascii'].encode('ascii')
                self.assertEqual((len(data), digest(data)), (body['bytes'], body['checksum']))
        source = (ROOT / 'examples/gopher_diag.p8').read_text()
        order = [contract['timing_selectors'][case-45] for case in contract['timing_cases']]
        self.assertIn(', '.join('"' + route + '"' for route in order), source)


if __name__ == '__main__':
    unittest.main()
