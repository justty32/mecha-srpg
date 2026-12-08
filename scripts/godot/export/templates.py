"""Fetch the five authorized release members with bounded HTTP ranges; no installation."""
import hashlib
import json
from pathlib import Path
import struct
import urllib.request
from urllib.parse import urlparse
import zlib

ROOT = Path(__file__).resolve().parents[3]
DEST = ROOT / '.godot-tools/export-templates'
URL = 'https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz'
SIZE = 1281349702
ARCHIVE_SHA = 'f298490b8d44d934be425a5a65a51bf15f422428b229a06a6e11d9ffea248011'
# Official central-directory fields: offset, compressed, uncompressed, crc32, method.
MEMBERS = {
    'version.txt': (986151218, 13, 13, 1150721213, 0),
    'web_nothreads_release.zip': (1053533745, 10221796, 10245903, 2036152553, 8),
    'web_release.zip': (1063755634, 10264243, 10290815, 401988564, 8),
    'windows_release_x86_64_console.exe': (1243379155, 76459, 188928, 3009174634, 8),
    'windows_release_x86_64.exe': (1243455716, 37890306, 109268480, 518542888, 8),
}


def fetch(start, length):
    request = urllib.request.Request(URL, headers={
        'Range': f'bytes={start}-{start + length - 1}',
        'User-Agent': 'mecha-srpg-bounded-export/1', 'Accept-Encoding': 'identity'})
    with urllib.request.urlopen(request, timeout=90) as response:
        if urlparse(response.url).hostname not in ('github.com', 'release-assets.githubusercontent.com'):
            raise ValueError('Unexpected template response host')
        expected = f'bytes {start}-{start + length - 1}/{SIZE}'
        if response.status != 206 or response.headers.get('Content-Range') != expected:
            raise ValueError('Server did not honor bounded Range; refusing body')
        if response.headers.get('Content-Length') not in (None, str(length)):
            raise ValueError('Unexpected response length')
        body = response.read(length + 1)
        if len(body) != length:
            raise ValueError('Truncated or oversized Range')
        return body


def valid(data, size, crc):
    return len(data) == size and zlib.crc32(data) == crc


def main():
    if DEST.resolve() != DEST:
        raise ValueError('Refusing redirected template directory')
    DEST.mkdir(parents=True, exist_ok=True)
    records = []
    for name, (offset, compressed, size, crc, method) in MEMBERS.items():
        target = DEST / name
        data = target.read_bytes() if target.exists() else b''
        if not valid(data, size, crc):
            header = fetch(offset, 30)
            fields = struct.unpack('<4s5H3I2H', header)
            if fields[0] != b'PK\x03\x04' or fields[3] != method:
                raise ValueError('Invalid ZIP local header')
            if fields[6:9] != (crc, compressed, size):
                raise ValueError('Local/central ZIP metadata mismatch')
            name_length, extra_length = fields[9:11]
            prefix = fetch(offset + 30, name_length + extra_length)
            if prefix[:name_length].decode('utf-8') != 'templates/' + name:
                raise ValueError('ZIP member mismatch')
            raw = fetch(offset + 30 + len(prefix), compressed)
            data = zlib.decompress(raw, -15) if method == 8 else raw
            if not valid(data, size, crc):
                raise ValueError('Member length/CRC mismatch')
            target.write_bytes(data)
        records.append(dict(name=name, size=size, crc32=crc,
                            local_sha256=hashlib.sha256(data).hexdigest()))
        print('VERIFIED', name, size, flush=True)
    if (DEST / 'version.txt').read_text().strip() != '4.7.2.stable':
        raise ValueError('Unexpected template version')
    evidence = dict(source=URL, published_archive_sha256=ARCHIVE_SHA,
                    full_archive_digest_verified=False, members=records)
    (DEST / 'evidence.json').write_text(json.dumps(evidence, indent=2), encoding='utf-8')


if __name__ == '__main__':
    main()
