"""Release boundary regressions, including rejection paths without network."""
import importlib.util
from pathlib import Path
import unittest
from unittest.mock import patch
import zlib
import struct
import json

ROOT = Path(__file__).resolve().parents[3]


def module(name):
    spec = importlib.util.spec_from_file_location(name, ROOT / 'scripts/godot/export' / (name + '.py'))
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


class Response:
    url = 'https://release-assets.githubusercontent.com/example'
    status = 206
    headers = {'Content-Range': 'bytes 10-12/1281349702', 'Content-Length': '3'}
    body = b'abc'

    def __enter__(self):
        return self

    def __exit__(self, *args):
        pass

    def read(self, limit):
        return self.body[:limit]


class ReleaseTests(unittest.TestCase):
    def test_ci_exit_zero_without_result_is_rejected(self):
        spec = importlib.util.spec_from_file_location('export_result_boundary', ROOT / 'scripts/godot/export.py')
        wrapper = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(wrapper)
        class Process:
            pid = 0
            returncode = 0
            def wait(self, timeout):
                return 0
        def producer(text):
            def spawn(*args, **kwargs):
                kwargs['stdout'].write(text)
                return Process()
            return spawn
        with patch.object(wrapper.subprocess, 'Popen', side_effect=producer('RESULT 1 passed, 0 failed\n')):
            wrapper.run(Path('not-launched'), [], 'unit-result-positive', require_result=True)
        with patch.object(wrapper.subprocess, 'Popen', side_effect=producer('Godot banner only\n')):
            with self.assertRaises(RuntimeError):
                wrapper.run(Path('not-launched'), [], 'unit-result-negative', require_result=True)

    def test_colored_engine_errors_cannot_pass(self):
        spec = importlib.util.spec_from_file_location('export_wrapper', ROOT / 'scripts/godot/export.py')
        wrapper = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(wrapper)
        self.assertFalse(wrapper.has_engine_error('Godot Engine\n[ DONE ]\n'))
        self.assertTrue(wrapper.has_engine_error('\x1b[31mERROR: missing font\x1b[0m\n'))
        self.assertTrue(wrapper.has_engine_error('SCRIPT ERROR: parse failed\n'))
        self.assertTrue(wrapper.has_engine_error('WARNING: ObjectDB instances leaked at exit\n'))
        self.assertFalse(wrapper.has_engine_error('WARNING: harmless notice\n'))

    def test_ci_keeps_required_native_coverage(self):
        manifest = json.loads((ROOT / 'scripts/godot/export/native-stages.json').read_text(encoding='utf-8'))
        rows = manifest['rows']
        self.assertGreaterEqual(len(rows), 59)
        self.assertTrue(all('full' in row['profiles'] for row in rows))
        self.assertEqual(len({row['stage'] for row in rows}), len(rows))
        for row in rows:
            script = row['command'][2] if row['kind'] == 'python' else row['script'].removeprefix('res://')
            self.assertTrue((ROOT / script).is_file())
            tokens = row['arguments'] + row['command']
            self.assertNotIn('--native-only', tokens)
            self.assertNotIn('--allow-partial-oracle', tokens)

    def test_range_positive_and_refuse_whole_archive(self):
        templates = module('templates')
        response = Response()
        with patch.object(templates.urllib.request, 'urlopen', return_value=response):
            self.assertEqual(templates.fetch(10, 3), b'abc')
            response.status = 200
            with self.assertRaises(ValueError):
                templates.fetch(10, 3)

    def test_range_truncation_and_wrong_offset(self):
        templates = module('templates')
        response = Response()
        response.body = b'ab'
        with patch.object(templates.urllib.request, 'urlopen', return_value=response):
            with self.assertRaises(ValueError):
                templates.fetch(10, 3)
            response.body = b'abc'
            with self.assertRaises(ValueError):
                templates.fetch(11, 3)

    def test_crc_positive_and_corruption(self):
        templates = module('templates')
        crc = zlib.crc32(b'abc')
        self.assertTrue(templates.valid(b'abc', 3, crc))
        self.assertFalse(templates.valid(b'abd', 3, crc))
        self.assertFalse(templates.valid(b'abc', 4, crc))

    def test_presets_are_reproducible_and_bounded_threaded_web(self):
        generated = module('presets').generate()
        self.assertEqual((ROOT / 'export_presets.cfg').read_text(encoding='utf-8'), generated)
        self.assertIn('variant/thread_support=true', generated)
        self.assertIn('threads/emscripten_pool_size=8', generated)
        self.assertIn('threads/godot_pool_size=2', generated)
        self.assertIn('progressive_web_app/ensure_cross_origin_isolation_headers=true', generated)
        self.assertIn('res://scenes/main.tscn', generated)
        self.assertIn('assets/ui/wiki-kinds.json', generated)
        self.assertIn('assets/ui/battle-keymap.json', generated)
        selected = generated.split('export_files=PackedStringArray(', 1)[1].split(')', 1)[0]
        self.assertNotIn('res://tests/', selected)
        self.assertNotIn('res://src/', selected)

    def test_pack_accepts_production_and_rejects_legacy(self):
        checker = module('check_pack')
        root = ROOT / '.godot-tools/export-build/pack-tests'
        root.mkdir(parents=True, exist_ok=True)
        for folder in ('content/base', 'content/lore', 'schemas', 'assets/ui/fonts'):
            (root / folder).mkdir(parents=True, exist_ok=True)
        def pack(names, version=4):
            import hashlib
            body = b'x' * len(names)
            header = struct.pack('<6IQQ', 0x43504447, version, 4, 7, 2, 2, 104, 104 + len(body))
            directory = struct.pack('<I', len(names))
            for offset, name in enumerate(names):
                encoded = name.encode()
                directory += struct.pack('<I', len(encoded)) + encoded
                directory += struct.pack('<QQ', offset, 1) + hashlib.md5(b'x').digest() + struct.pack('<I', 0)
            path = root / 'fixture.pck'
            path.write_bytes(header + bytes(64) + body + directory)
            return path
        with patch.object(checker, 'ROOT', root):
            self.assertEqual(checker.inspect(pack(['scenes/main.tscn']))['count'], 1)
            self.assertEqual(checker.inspect(pack(['scenes/main.tscn'], 3))['count'], 1)
            path = pack(['scenes/main.tscn'])
            original = path.read_bytes()
            bad_version = bytearray(original)
            struct.pack_into('<I', bad_version, 4, 99)
            path.write_bytes(bad_version)
            with self.assertRaisesRegex(ValueError, 'Unsupported'):
                checker.inspect(path)
            path.write_bytes(original[:20])
            with self.assertRaisesRegex(ValueError, 'Truncated'):
                checker.inspect(path)
            bad_payload = bytearray(original)
            bad_payload[104] ^= 1
            path.write_bytes(bad_payload)
            with self.assertRaisesRegex(ValueError, 'integrity mismatch'):
                checker.inspect(path)
            with self.assertRaisesRegex(ValueError, 'Forbidden'):
                checker.inspect(pack(['scenes/main.tscn', 'src/main.ts']))
            with self.assertRaisesRegex(ValueError, 'Forbidden'):
                checker.inspect(pack(['scenes/main.tscn', 'addons/godot_mcp/plugin.cfg']))


if __name__ == '__main__':
    unittest.main()
