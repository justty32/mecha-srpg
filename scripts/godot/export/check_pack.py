"""Inspect unencrypted Godot PCK directory, bytes, and production inclusion."""
import argparse
import hashlib
import json
from pathlib import Path
import struct

ROOT = Path(__file__).resolve().parents[3]
# Normal v3/v4 directory layout: official Godot 4.7.2 reader; reject sparse/encrypted packs.
SOURCE = 'https://github.com/godotengine/godot/blob/4.7.2-stable/core/io/file_access_pack.cpp'
FORBIDDEN = ('src/', 'node_modules/', 'wf/', 'art/', 'test/', 'tests/', 'e2e/',
             'scripts/', 'game/tools/', 'game/mcp/', 'addons/godot_mcp/',
             '.godot-tools/', '.agents/', '.github/')


def inspect(path):
    entries = {}
    with path.open('rb') as stream:
        def unpack(fmt):
            size = struct.calcsize(fmt)
            raw = stream.read(size)
            if len(raw) != size:
                raise ValueError('Truncated pack')
            return struct.unpack(fmt, raw)
        magic, version, major, minor, patch, flags = unpack('<6I')
        if magic != 0x43504447 or version not in (2, 3, 4) or flags & 5:
            raise ValueError('Unsupported or encrypted pack')
        base, = unpack('<Q')
        if version in (3, 4):
            directory, = unpack('<Q')
            stream.seek(directory)
        else:
            stream.seek(64, 1)
        count, = unpack('<I')
        if count > 20000:
            raise ValueError('Unreasonable pack directory')
        for _ in range(count):
            length, = unpack('<I')
            if length > 4096:
                raise ValueError('Unreasonable pack path')
            name = stream.read(length).rstrip(b'\0').decode('utf-8').removeprefix('res://')
            offset, size = unpack('<QQ')
            md5 = stream.read(16)
            file_flags, = unpack('<I')
            if name in entries or '..' in name.split('/') or file_flags:
                raise ValueError('Unsafe, duplicate or encrypted file')
            entries[name] = (base + offset, size, md5)
        for name, (offset, size, md5) in entries.items():
            if name.startswith(FORBIDDEN) or name.endswith(('.ts', '.py')):
                raise ValueError('Forbidden production file: ' + name)
            stream.seek(offset)
            data = stream.read(size)
            if len(data) != size or hashlib.md5(data).digest() != md5:
                raise ValueError('Pack integrity mismatch: ' + name)
        required = [p for folder in ('content/base', 'content/lore', 'schemas')
                    for p in (ROOT / folder).rglob('*.json')]
        required += [p for p in (ROOT / 'assets').rglob('*')
                     if p.suffix in ('.json', '.txt', '.css')]
        required += [p for p in (ROOT / 'game').rglob('*')
                     if p.suffix in ('.json', '.txt', '.css') and
                     not p.relative_to(ROOT).as_posix().startswith(('game/tools/', 'game/mcp/'))]
        for source in required:
            name = source.relative_to(ROOT).as_posix()
            if name not in entries or entries[name][2] != hashlib.md5(source.read_bytes()).digest():
                raise ValueError('Missing or altered production data: ' + name)
        fonts = list((ROOT / 'assets/ui/fonts').glob('*.woff2'))
        for source in fonts:
            name = source.relative_to(ROOT).as_posix()
            if name not in entries and name + '.import' not in entries:
                raise ValueError('Missing font resource/remap: ' + name)
        if not any(name.startswith('scenes/main.tscn') for name in entries):
            raise ValueError('Missing main scene')
        return dict(pack=path.name, format=version, godot=[major, minor, patch],
                    count=len(entries), production_data=len(required), fonts=len(fonts),
                    entries=sorted(entries), source=SOURCE)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('pack', type=Path)
    args = parser.parse_args()
    result = inspect(args.pack)
    report = ROOT / '.godot-tools/export-build' / (args.pack.parent.name + '-pack-manifest.json')
    report.parent.mkdir(parents=True, exist_ok=True)
    report.write_text(json.dumps(result, indent=2), encoding='utf-8')
    print('PACK VERIFIED', result['count'], 'files;', result['production_data'], 'data;', result['fonts'], 'fonts')
