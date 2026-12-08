"""Offline/loopback tests for CDP framing and the bare isolation test server."""
import functools
import base64
import hashlib
from http.client import HTTPConnection
import json
from pathlib import Path
import struct
import socket
import sys
import threading
import time
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'scripts/godot/export'))
from cdp import Client
from web_smoke import BareServer, ThreadingHTTPServer, readiness, read_port
from ready import valid_ready, has_release_ready
from observer import Observer, console_failure


class FakeSocket:
    def __init__(self, data):
        self.data = data
        self.sent = b''

    def recv(self, size):
        result, self.data = self.data[:size], self.data[size:]
        return result

    def sendall(self, data):
        self.sent += data


def frame(value, opcode=1):
    payload = json.dumps(value).encode() if not isinstance(value, bytes) else value
    size = len(payload)
    prefix = bytes((0x80 | opcode, size)) if size < 126 else bytes((0x80 | opcode, 126)) + struct.pack('!H', size)
    return prefix + payload


def client(data):
    result = Client.__new__(Client)
    result.socket = FakeSocket(data)
    result.buffer = b''
    result.deadline = time.monotonic() + 2
    result.counter = 0
    result.events = []
    result.responses = {}
    result.event_handler = None
    return result


class BrowserTests(unittest.TestCase):
    def test_real_handshake_waits_for_delayed_response_and_closes_on_deadline(self):
        for reply in (True, False):
            with self.subTest(reply=reply), socket.socket() as server:
                server.bind(('127.0.0.1', 0))
                server.listen(1)
                server.settimeout(4)
                closed = threading.Event()
                errors = []
                def serve():
                    try:
                        with server.accept()[0] as peer:
                            peer.settimeout(4)
                            request = b''
                            while b'\r\n\r\n' not in request:
                                request += peer.recv(4096)
                            if reply:
                                key = next(line.split(b': ', 1)[1] for line in request.split(b'\r\n')
                                           if line.startswith(b'Sec-WebSocket-Key:'))
                                time.sleep(1.2)
                                accept = base64.b64encode(hashlib.sha1(key + b'258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest())
                                peer.sendall(b'HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\n'
                                             b'Connection: Upgrade\r\nSec-WebSocket-Accept: ' + accept + b'\r\n\r\n')
                            if peer.recv(1) == b'':
                                closed.set()
                    except BaseException as error:
                        errors.append(error)
                thread = threading.Thread(target=serve, daemon=True)
                thread.start()
                url = 'ws://127.0.0.1:' + str(server.getsockname()[1]) + '/devtools/browser/test'
                began = time.monotonic()
                if reply:
                    connected = Client(url, began + 4)
                    self.assertGreaterEqual(time.monotonic() - began, 1.1)
                    connected.close()
                else:
                    with self.assertRaisesRegex(TimeoutError, 'handshake deadline'):
                        Client(url, began + 0.25)
                    self.assertLess(time.monotonic() - began, 1.5)
                thread.join(timeout=4)
                self.assertFalse(thread.is_alive())
                self.assertEqual(errors, [])
                self.assertTrue(closed.is_set())

    def test_port_file_write_lock_is_bounded_and_bad_port_rejected(self):
        port = Mock()
        port.read_text.side_effect = [PermissionError('write locked'), '', '12345\n/devtools/browser/owned\n']
        process = Mock()
        process.poll.return_value = None
        with patch('web_smoke.time.sleep', return_value=None):
            self.assertEqual(read_port(port, time.monotonic() + 2, process)[0], '12345')
        with self.assertRaises(TimeoutError):
            read_port(port, time.monotonic() - 1, process)
        port.read_text.side_effect = ['0\n/devtools/browser/owned\n']
        with self.assertRaises(ValueError):
            read_port(port, time.monotonic() + 2, process)

    def test_nested_worker_subscription_preserves_outer_response(self):
        attached = dict(method='Target.attachedToTarget', params={})
        cdp = client(frame(attached) + frame(dict(id=1, result=dict(outer=True)))
                     + frame(dict(id=2, result=dict(enabled=True))))
        enabled = []
        cdp.event_handler = lambda event: enabled.append(cdp.call('Runtime.enable'))
        self.assertEqual(cdp.call('Target.getTargets'), dict(outer=True))
        self.assertEqual(enabled, [dict(enabled=True)])

    def test_observer_rejects_foreign_and_stale_sessions_and_error_text(self):
        class Commands:
            def call(self, *args, **kwargs): return {}
        observer = Observer(Commands(), 'page', 'http://127.0.0.1:5/mecha-srpg/')
        def attach(session, target, kind, url, parent=None):
            observer.event(dict(method='Target.attachedToTarget', sessionId=parent,
                                params=dict(sessionId=session, targetInfo=dict(targetId=target, type=kind, url=url))))
        attach('p', 'page', 'page', 'http://127.0.0.1:5/mecha-srpg/index.html')
        attach('w', 'worker', 'worker', 'http://127.0.0.1:5/mecha-srpg/index.js', 'p')
        attach('foreign', 'other', 'worker', 'https://foreign.invalid/', 'p')
        event = dict(method='Runtime.consoleAPICalled', sessionId='w',
                     params=dict(type='log', args=[dict(value='\x1b[31mERROR: engine failed\x1b[0m')]))
        self.assertTrue(observer.owned(event, True))
        self.assertTrue(console_failure(event))
        prefixed = dict(event, params=dict(type='warning', args=[dict(value='Godot ERROR: fatal')]))
        self.assertTrue(console_failure(prefixed))
        self.assertTrue(console_failure(dict(event, params=dict(type='log', args=[dict(value='SCRIPT ERROR: bad call')]))))
        self.assertFalse(observer.owned(dict(event, sessionId='foreign'), True))
        attach('p2', 'page', 'page', 'http://127.0.0.1:5/mecha-srpg/index.html')
        self.assertFalse(observer.owned(dict(event, sessionId='p'), True))
        observer.event(dict(method='Target.detachedFromTarget', params=dict(sessionId='w')))
        self.assertFalse(observer.owned(event, True))

    def test_cdp_response_events_and_masked_client_frame(self):
        event = dict(method='Runtime.consoleAPICalled', params=dict(type='log', args=[]))
        cdp = client(frame(event) + frame(dict(id=1, result=dict(ok=True))))
        self.assertEqual(cdp.call('Browser.getVersion'), dict(ok=True))
        self.assertEqual(cdp.events, [event])
        sent = cdp.socket.sent
        self.assertEqual(sent[0], 0x81)
        self.assertTrue(sent[1] & 128)
        size = sent[1] & 127
        mask = sent[2:6]
        payload = bytes(value ^ mask[index % 4] for index, value in enumerate(sent[6:6 + size]))
        self.assertEqual(json.loads(payload)['method'], 'Browser.getVersion')

    def test_cdp_rejects_truncation_mask_and_oversize(self):
        with self.assertRaises(ConnectionError):
            client(b'\x81\x03x')._receive()
        with self.assertRaises(ValueError):
            client(b'\x81\x80')._receive()
        with self.assertRaises(ValueError):
            client(b'\x81\x7f' + struct.pack('!Q', 8_000_001))._receive()
        self.assertEqual(client(frame(b'ping', 9) + frame(dict(id=1)))._receive(), dict(id=1))

    def test_ready_marker_is_real_structured_evidence(self):
        self.assertIsNone(readiness([dict(method='Runtime.consoleAPICalled', params=dict(args=[dict(value='booted')]))]))
        expected = dict(sessionBuilt=True, jobCompleted=True, accepted=True,
                        commandCount=1, beforeHash='before', afterHash='after')
        event = dict(method='Runtime.consoleAPICalled', params=dict(args=[dict(value='RELEASE_READY ' + json.dumps(expected))]))
        self.assertEqual(readiness([event]), expected)
        self.assertTrue(valid_ready(expected))
        self.assertFalse(valid_ready(dict(expected, accepted='false')))
        self.assertFalse(valid_ready(dict(expected, commandCount=0)))
        self.assertFalse(valid_ready(dict(expected, afterHash='before')))
        self.assertFalse(has_release_ready('engine booted without diagnostic'))
        event['params']['args'][0]['value'] = 'RELEASE_READY invalid'
        with self.assertRaises(ValueError):
            readiness([event])

    def test_server_has_no_isolation_headers_and_cannot_proxy(self):
        directory = ROOT / '.godot-tools/export-build/browser-server-test'
        directory.mkdir(parents=True, exist_ok=True)
        (directory / 'index.html').write_text('<!doctype html><title>bare</title>', encoding='utf-8')
        server = ThreadingHTTPServer(('127.0.0.1', 0), functools.partial(BareServer, directory=str(directory)))
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            for method, path, expected in (('GET', '/mecha-srpg/index.html', 200),
                                           ('GET', '/index.html', 404),
                                           ('GET', 'http://external.invalid/file', 403),
                                           ('CONNECT', 'external.invalid:443', 403)):
                connection = HTTPConnection('127.0.0.1', server.server_port, timeout=2)
                connection.request(method, path)
                response = connection.getresponse()
                self.assertEqual(response.status, expected)
                headers = dict((key.lower(), value) for key, value in response.getheaders())
                self.assertNotIn('cross-origin-opener-policy', headers)
                self.assertNotIn('cross-origin-embedder-policy', headers)
                response.read()
                connection.close()
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=2)


if __name__ == '__main__':
    unittest.main()
