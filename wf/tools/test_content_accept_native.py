"""Bounded positive/negative orchestration tests; never starts Godot or Node."""
import io
import importlib.util
import json
from contextlib import redirect_stdout
from pathlib import Path
import subprocess
import sys
import tarfile
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import content_accept_native as accept
import content_accept_runtime as runtime


class FakeCommands:
    def __init__(self, output, fail=None, empty_probe=False):
        self.output, self.fail, self.empty_probe, self.calls = output, fail, empty_probe, []

    def tool(self, name, verb, *args, **kwargs):
        self.calls.append(name)
        pack = str(args[0]).replace('\\', '/')
        (self.output / (name + '.txt')).write_text('WARNING ' + pack + '/same.json same\nOK 0 errors, 1 warnings\n', encoding='utf-8')
        if verb == 'probe' and name != self.fail:
            path = Path(args[args.index('--json') + 1])
            row = {'id': args[0], 'bands': [], 'pairings': [{'name': 'same', 'n': 5,
                   'winRate': 0.5, 'lossRate': 0.5, 'drawRate': 0, 'averageRounds': 3}]}
            runtime.write_json(path, {'results': [] if self.empty_probe else [row]})
        return name != self.fail

    def native(self, name, project, mode):
        self.calls.append(name)
        return name != self.fail


class AcceptTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder = runtime.local(runtime.ROOT / '.godot-tools/content-accept/unit' / str(time.time_ns()))
        cls.folder.mkdir(parents=True)

    def setUp(self):
        self.home = self.folder / self._testMethodName
        self.home.mkdir()
        self.wt, self.out = self.home / 'wt', self.home / 'out'
        self.wt.mkdir(); self.out.mkdir()
        self.manifest = self.home / 'manifest.json'
        self.base = self.home / 'base'
        self.base.mkdir()

    def subject(self, checks, fail=None, empty_probe=False):
        runtime.write_json(self.manifest, {'id': 'unit', 'base': 'frozen', 'mode': 'add', 'checks': checks})
        commands = FakeCommands(self.out, fail, empty_probe)
        return accept.Acceptance(self.wt, self.manifest, self.out, commands)

    def run_subject(self, subject, approved=None, violations=None):
        with patch.object(accept.content_gate, 'check', return_value=(violations or [], approved or [], [])), \
             patch.object(runtime, 'base_snapshot', return_value=self.base):
            subject.run()
        return subject.verdict(1)

    def test_gate_rejection_runs_nothing(self):
        subject = self.subject(['check', 'lore', 'test'])
        result = self.run_subject(subject, violations=[('x', 'PATH', 'not allowed')])
        self.assertFalse(result['ok']); self.assertEqual(subject.commands.calls, [])

    def test_empty_selected_checks_still_runs_gate(self):
        result = self.run_subject(self.subject([]))
        self.assertTrue(result['ok']); self.assertEqual(result['steps'], {'gate': 'ok'})

    def test_invalid_check_rejected(self):
        with self.assertRaises(ValueError): self.subject(['unknown']).run()

    def test_check_normalizes_roots_and_keeps_all_logs(self):
        result = self.run_subject(self.subject(['check']))
        self.assertTrue(result['ok']); self.assertEqual(result['newWarnings'], [])
        self.assertTrue((self.out / 'check-base-content.txt').is_file())
        self.assertTrue((self.out / 'check-world.txt').is_file())

    def test_base_failed_cannot_hide_behind_target_success(self):
        result = self.run_subject(self.subject(['check'], fail='check-base-content'))
        self.assertFalse(result['ok']); self.assertEqual(result['steps']['check'], 'fail')

    def test_world_changed_always_checks_ops(self):
        subject = self.subject([])
        result = self.run_subject(subject, ['content/base/world/events/new.json'])
        self.assertTrue(result['ok']); self.assertEqual(subject.commands.calls, ['ops-check'])

    def test_auto_ops_reuses_same_current_validator_result(self):
        subject = self.subject(['check'])
        result = self.run_subject(subject, ['content/base/world/events/new.json'])
        self.assertTrue(result['ok']); self.assertNotIn('ops-check', subject.commands.calls)
        self.assertEqual(result['steps']['ops'], 'ok')

    def test_readlist_cannot_escape_repo(self):
        subject = self.subject(['readlist'])
        subject.manifest['report'] = {'file': str(runtime.ROOT.parent / 'outside.md')}
        self.assertFalse(self.run_subject(subject)['ok'])

    def test_probe_requires_actual_result(self):
        subject = self.subject(['probe'], empty_probe=True)
        result = self.run_subject(subject, ['content/base/frames/new.json'])
        self.assertFalse(result['ok'])

    def test_probe_positive_and_empty_id_skip(self):
        subject = self.subject(['probe'])
        self.assertTrue(self.run_subject(subject, ['content/base/frames/new.json'])['ok'])
        subject = self.subject(['probe'])
        result = self.run_subject(subject)
        self.assertEqual(result['steps']['probe'], 'skip')

    def test_probe_nonzero_rejects_even_with_old_output(self):
        runtime.write_json(self.out / 'probe.json', {'results': [{'id': 'frame/new'}]})
        result = self.run_subject(self.subject(['probe'], fail='probe'), ['content/base/frames/new.json'])
        self.assertFalse(result['ok'])

    def test_source_golden_mutation_is_failure(self):
        subject = self.subject(['test'])
        fake_status = subprocess.CompletedProcess([], 0, '', '')
        with patch.object(subject, 'snapshot', return_value=self.wt), \
             patch.object(runtime, 'golden_hashes', side_effect=[{'a': 'old'}, {}, {'a': 'changed'}]), \
             patch.object(accept.subprocess, 'run', return_value=fake_status):
            subject.tests()
        self.assertEqual(subject.steps['golden'], 'fail')

    def test_tests_prepare_import_and_do_not_repeat_it(self):
        subject = self.subject(['test'])
        status = subprocess.CompletedProcess([], 0, '', '')
        with patch.object(subject, 'snapshot', return_value=self.wt), \
             patch.object(runtime, 'golden_hashes', return_value={}), \
             patch.object(accept.subprocess, 'run', return_value=status):
            subject.tests()
            self.assertEqual(subject.commands.calls, ['test-import', 'test'])
            subject.commands.calls.clear()
            subject.tests()
            self.assertEqual(subject.commands.calls, ['test'])

    def test_failed_import_prevents_suite(self):
        subject = self.subject(['test'], fail='test-import')
        status = subprocess.CompletedProcess([], 0, '', '')
        with patch.object(subject, 'snapshot', return_value=self.wt), \
             patch.object(runtime, 'golden_hashes', return_value={}), \
             patch.object(accept.subprocess, 'run', return_value=status):
            subject.tests()
        self.assertEqual(subject.steps['test'], 'fail')
        self.assertEqual(subject.commands.calls, ['test-import'])

    def test_marker_requires_one_true_object(self):
        self.assertTrue(runtime.marker_ok('X {"ok":true,"stages":1}', 'X'))
        for value in ('', 'X {}', 'X {"ok":false}', 'X true', 'X bad', 'X {"ok":true}\nX {"ok":true}'):
            self.assertFalse(runtime.marker_ok(value, 'X'))

    def test_real_offline_cli_contract_matches_wrapper(self):
        path = runtime.ROOT / 'scripts/godot/export/ci.py'
        spec = importlib.util.spec_from_file_location('cutover_native_ci_contract', path)
        ci = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(ci)
        calls = []
        class FakeRunner:
            fail = False
            def __init__(self, project, godot, profile="release"):
                self.project, self.runtime = Path(project), Path(project) / '.godot-tools/native-checks/unit'
                self.completed = []
                self.profile, self.stages = profile, ["unit-contract"]
            def import_project(self):
                calls.append('import')
            def run_stages(self):
                calls.append('tests')
                if self.fail:
                    raise RuntimeError('deliberate stage rejection')
                self.completed = ['unit-contract']
        def invoke(argv, **kwargs):
            with redirect_stdout(kwargs['stdout']):
                code = ci.main(argv[3:])
            return subprocess.CompletedProcess(argv, code)
        runner = runtime.Commands(self.out, runtime.ROOT / 'fake-godot')
        with patch.object(ci, 'Runner', FakeRunner), \
             patch.object(ci, 'acquire_editor', side_effect=AssertionError('offline must not download')), \
             patch.object(runtime.subprocess, 'run', side_effect=invoke):
            self.assertTrue(runner.native('actual-import-api', self.wt, '--import-only'))
            self.assertTrue(runner.native('actual-test-api', self.wt, '--test-only'))
            FakeRunner.fail = True
            self.assertFalse(runner.native('actual-test-failure-api', self.wt, '--test-only'))
        self.assertEqual(calls, ['import', 'tests', 'tests'])

    def test_nonzero_and_engine_errors_fail_despite_marker(self):
        runner = runtime.Commands(self.out, runtime.ROOT / 'fake-godot')
        def run(argv, **kwargs):
            kwargs['stdout'].write('NATIVE_TESTS_RESULT {"ok":true}\n')
            return subprocess.CompletedProcess(argv, 1)
        with patch.object(runtime.subprocess, 'run', side_effect=run):
            self.assertFalse(runner.run('exit', ['fake'], marker='NATIVE_TESTS_RESULT'))
        def error(argv, **kwargs):
            kwargs['stdout'].write('\x1b[31mERROR: parse\x1b[0m\nNATIVE_TESTS_RESULT {"ok":true}\n')
            return subprocess.CompletedProcess(argv, 0)
        with patch.object(runtime.subprocess, 'run', side_effect=error):
            self.assertFalse(runner.run('error', ['fake'], marker='NATIVE_TESTS_RESULT'))
        def success(argv, **kwargs):
            kwargs['stdout'].write('NATIVE_TESTS_RESULT {"ok":true}\n')
            return subprocess.CompletedProcess(argv, 0)
        with patch.object(runtime.subprocess, 'run', side_effect=success):
            self.assertTrue(runner.run('success', ['fake'], marker='NATIVE_TESTS_RESULT'))

    def test_repo_escape_rejected(self):
        with self.assertRaises(ValueError): runtime.local(runtime.ROOT.parent / 'escape')

    def archive(self, name, kind=tarfile.REGTYPE):
        data = io.BytesIO()
        with tarfile.open(fileobj=data, mode='w') as archive:
            info = tarfile.TarInfo(name); info.type = kind
            payload = b'{}' if kind == tarfile.REGTYPE else b''
            info.size = len(payload); info.linkname = 'content/escape'
            archive.addfile(info, io.BytesIO(payload))
        return data.getvalue()

    def test_archive_positive_and_reuse(self):
        data = self.archive('content/base/test.json')
        runtime.extract_content(data, self.home / 'base-copy')
        runtime.extract_content(data, self.home / 'base-copy')
        self.assertEqual((self.home / 'base-copy/content/base/test.json').read_bytes(), b'{}')

    def test_archive_traversal_and_links_rejected(self):
        for name, kind in [('content/../../escape', tarfile.REGTYPE), ('src/no.ts', tarfile.REGTYPE),
                           ('/content/absolute', tarfile.REGTYPE), ('content/link', tarfile.SYMTYPE)]:
            with self.assertRaises(ValueError): runtime.extract_content(self.archive(name, kind), self.home / 'reject')

    def test_snapshot_excludes_legacy_and_records_exact_files(self):
        for name in ('project.godot', 'game/ui/shell.gd', 'src/old.ts', 'test/old.json',
                     'wf/workflows/content/numeric-bands.json', 'wf/unrelated.md'):
            path = self.wt / name; path.parent.mkdir(parents=True, exist_ok=True); path.write_text('test')
        copy = runtime.native_snapshot(self.wt, self.home / 'native')
        self.assertTrue((copy / 'game/ui/shell.gd').is_file())
        for name in ('src', 'test', 'wf/unrelated.md'): self.assertFalse((copy / name).exists())
        self.assertTrue((self.home / 'native-snapshot.json').is_file())


if __name__ == '__main__':
    unittest.main()
