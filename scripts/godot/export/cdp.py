"""Small standard-library CDP WebSocket client for an owned loopback browser."""
import base64
import hashlib
import json
import os
import socket
import struct
import time
from urllib.parse import urlsplit


class Client:
    def __init__(self, url, deadline):
        parsed = urlsplit(url)
        if parsed.scheme != 'ws' or parsed.hostname != '127.0.0.1':
            raise ValueError('CDP must use owned loopback endpoint')
        self.socket = socket.create_connection(('127.0.0.1', parsed.port), timeout=5)
        self.socket.settimeout(1)
        self.buffer = b''
        self.deadline = deadline
        self.counter = 0
        self.events = []
        self.responses = {}
        self.event_handler = None
        try:
            key = base64.b64encode(os.urandom(16)).decode()
            request = (f'GET {parsed.path} HTTP/1.1\r\nHost: 127.0.0.1:{parsed.port}\r\n'
                       f'Upgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {key}\r\n'
                       'Sec-WebSocket-Version: 13\r\n\r\n')
            self.socket.sendall(request.encode())
            while b'\r\n\r\n' not in self.buffer:
                if time.monotonic() >= self.deadline:
                    raise TimeoutError('CDP handshake deadline')
                self.socket.settimeout(min(1, max(0.001, self.deadline - time.monotonic())))
                try:
                    chunk = self.socket.recv(4096)
                except socket.timeout:
                    continue
                if not chunk:
                    raise ConnectionError('CDP handshake closed')
                self.buffer += chunk
                if len(self.buffer) > 16384:
                    raise ValueError('Oversized CDP handshake')
            headers, self.buffer = self.buffer.split(b'\r\n\r\n', 1)
            accept = base64.b64encode(hashlib.sha1((key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').encode()).digest())
            if not headers.startswith(b'HTTP/1.1 101') or accept not in headers:
                raise ValueError('Invalid CDP WebSocket handshake')
            self.socket.settimeout(1)
        except BaseException:
            self.socket.close()
            raise

    def _read(self, length):
        while len(self.buffer) < length:
            if time.monotonic() >= self.deadline:
                raise TimeoutError('CDP deadline')
            try:
                chunk = self.socket.recv(max(4096, length - len(self.buffer)))
            except socket.timeout:
                continue
            if not chunk:
                raise ConnectionError('CDP closed')
            self.buffer += chunk
        result, self.buffer = self.buffer[:length], self.buffer[length:]
        return result

    def _send(self, payload, opcode=1):
        mask = os.urandom(4)
        size = len(payload)
        header = bytes((0x80 | opcode, 0x80 | size)) if size < 126 else (
            bytes((0x80 | opcode, 0xfe)) + struct.pack('!H', size) if size < 65536 else
            bytes((0x80 | opcode, 0xff)) + struct.pack('!Q', size))
        masked = bytes(value ^ mask[index % 4] for index, value in enumerate(payload))
        self.socket.sendall(header + mask + masked)

    def _receive(self):
        chunks = []
        while True:
            first, second = self._read(2)
            opcode = first & 15
            size = second & 127
            if size == 126:
                size, = struct.unpack('!H', self._read(2))
            elif size == 127:
                size, = struct.unpack('!Q', self._read(8))
            if size > 8_000_000 or second & 128:
                raise ValueError('Unexpected CDP frame')
            data = self._read(size)
            if opcode == 8:
                raise ConnectionError('CDP close frame')
            if opcode == 9:
                self._send(data, 10)
                continue
            if opcode == 10:
                continue
            chunks.append(data)
            if first & 128:
                return json.loads(b''.join(chunks))

    def call(self, method, params=None, session=None):
        self.counter += 1
        request = dict(id=self.counter, method=method, params=params or {})
        if session:
            request['sessionId'] = session
        self._send(json.dumps(request).encode())
        while True:
            if request['id'] in self.responses:
                message = self.responses.pop(request['id'])
                if 'error' in message:
                    raise RuntimeError(str(message['error']))
                return message.get('result', {})
            message = self._receive()
            if 'id' in message:
                self.responses[message['id']] = message
                continue
            if 'method' in message and len(self.events) < 2000:
                self.events.append(message)
                if self.event_handler:
                    self.event_handler(message)

    def close(self):
        self.socket.close()
