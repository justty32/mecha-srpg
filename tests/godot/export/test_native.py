"""Offline CLI routing, physical-project guards and no-acquisition regressions."""
from contextlib import redirect_stdout, redirect_stderr
import importlib.util
import io
import json
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'scripts/godot/export'))
from native import physical_project, fixed_godot, Runner
SPEC = importlib.util.spec_from_file_location('native_ci_cli', ROOT / 'scripts/godot/export/ci.py')
CI = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CI)


class FakeRunner:
    def __init__(self, project, godot, profile='release'):
        self.profile = profile
        self.stages = [{'stage': 'fake-native-stage'}]
        self.project = Path(project)
        self.runtime = ROOT / '.godot-tools/native-api-test'
        self.completed = []

    def run_stages(self):
        self.completed.append('fake-native-stage')

    def import_project(self):
        pass


class NativeTests(unittest.TestCase):
    def test_offline_modes_never_acquire_or_export_and_emit_one_marker(self):
        for mode, marker in (('--test-only', 'NATIVE_TESTS_RESULT'), ('--import-only', 'NATIVE_IMPORT_RESULT')):
            output = io.StringIO()
            with patch.object(CI, 'Runner', FakeRunner), patch.object(CI, 'acquire_editor', side_effect=AssertionError('download forbidden')) as acquire:
                with patch.object(CI.urllib.request, 'urlopen', side_effect=AssertionError('network forbidden')):
                    with patch.object(CI.subprocess, 'run', side_effect=AssertionError('export forbidden')):
                        with redirect_stdout(output):
                            code = CI.main([mode, '--project', str(ROOT), '--godot', 'unused-by-fake'])
            self.assertEqual(code, 0)
            acquire.assert_not_called()
            lines = [line for line in output.getvalue().splitlines() if line.startswith(marker + ' ')]
            self.assertEqual(len(lines), 1)
            self.assertTrue(json.loads(lines[0].split(' ', 1)[1])['ok'])

    def test_bad_local_arguments_fail_without_acquisition(self):
        with patch.object(CI, 'acquire_editor', side_effect=AssertionError('download forbidden')) as acquire:
            with redirect_stderr(io.StringIO()):
                with self.assertRaises(SystemExit) as error:
                    CI.main(['--test-only'])
            self.assertEqual(error.exception.code, 2)
            with redirect_stdout(io.StringIO()):
                code = CI.main(['--test-only', '--project', str(ROOT.parent), '--godot', sys.executable])
            self.assertEqual(code, 1)
            acquire.assert_not_called()

    def test_physical_project_and_engine_boundaries(self):
        project = ROOT / '.godot-tools/native-api-guards/project'
        project.mkdir(parents=True, exist_ok=True)
        (project / 'project.godot').write_text('config_version=5\n', encoding='utf-8')
        self.assertEqual(physical_project(project), project)
        with self.assertRaises(ValueError):
            physical_project(ROOT.parent)
        with self.assertRaises(ValueError):
            fixed_godot(sys.executable)

    def test_profiles_select_without_skipping_stage_failures(self):
        release = Runner(ROOT, profile='release')
        full = Runner(ROOT, profile='full')
        self.assertLess(len(release.stages), len(full.stages))
        self.assertNotIn('ops-services', [s['stage'] for s in release.stages])
        self.assertIn('ops-services', [s['stage'] for s in full.stages])
        full.stages = [next(s for s in full.stages if s['stage'] == 'ops-services')]
        full.godot = Path('mock-engine-never-launched')
        with patch.object(full.release, 'run', side_effect=RuntimeError('missing fixture')):
            with self.assertRaisesRegex(RuntimeError, 'missing fixture'):
                full.run_stages()
        self.assertEqual(full.completed, [])


if __name__ == '__main__':
    unittest.main()
