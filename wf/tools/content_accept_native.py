"""Native content-batch acceptance; preserves gate/evaluator contracts and logs."""
import argparse
import datetime
import json
from pathlib import Path
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
import content_accept_eval as evaluate
import content_accept_runtime as runtime
import content_gate

ROOT = runtime.ROOT
DEFAULT_CHECKS = ('check', 'lore', 'typecheck', 'test', 'probe', 'playtest', 'readlist')


class Acceptance:
    def __init__(self, worktree, manifest_path, output, commands):
        self.worktree, self.manifest_path = runtime.local(worktree), runtime.local(manifest_path)
        self.manifest = evaluate.load(self.manifest_path)
        self.output, self.commands = runtime.local(output), commands
        self.steps, self.extra = {}, {}
        self.native_project = None
        self.import_ok = None
        self.world_ok = None

    def step(self, name, ok):
        self.steps[name] = 'skip' if ok == 'skip' else 'ok' if ok is True else 'fail'
        print('==', name + ':', self.steps[name])

    def snapshot(self):
        if self.native_project is None:
            self.native_project = runtime.native_snapshot(self.worktree, self.output / 'native-project')
        return self.native_project

    def gate(self):
        violations, approved, ignored = content_gate.check(self.worktree, self.manifest, self.manifest['base'])
        result = {'batch': self.manifest['id'], 'mode': self.manifest.get('mode'),
                  'base': self.manifest['base'], 'approved': approved, 'ignored': ignored,
                  'violations': [{'path': p, 'code': c, 'message': m} for p, c, m in violations]}
        runtime.write_json(self.output / 'gate.json', result)
        self.extra.update(approved=approved, gateViolations=result['violations'])
        self.step('gate', not violations)
        return result

    def check(self):
        base = runtime.base_snapshot(self.manifest['base'])
        ok = True
        for label, project in (('check-base', base), ('check', self.worktree)):
            parts = []
            for suffix, verb in (('content', 'check-content'), ('world', 'check-world')):
                name = label + '-' + suffix
                passed = self.commands.tool(name, verb, project / 'content/base')
                if label == 'check' and suffix == 'world':
                    self.world_ok = passed
                ok = passed and ok
                text = (self.output / (name + '.txt')).read_text(encoding='utf-8')
                # Same validator, same display root: differing snapshot paths are not new warnings.
                parts.append(text.replace('\\', '/').replace((project / 'content/base').as_posix(), 'content/base'))
            (self.output / (label + '.txt')).write_text('\n'.join(parts), encoding='utf-8')
        warnings = evaluate.check_warn(self.output / 'check-base.txt', self.output / 'check.txt')
        (self.output / 'check-new-warnings.txt').write_text('\n'.join(warnings), encoding='utf-8')
        self.extra['newWarnings'] = warnings
        self.step('check', ok)

    def ops(self):
        if self.world_ok is None:
            self.world_ok = self.commands.tool('ops-check', 'check-world', self.worktree / 'content/base')
        self.step('ops', self.world_ok)

    def tests(self):
        source_before = runtime.golden_hashes(self.worktree)
        project = self.snapshot()
        copy_before = runtime.golden_hashes(project)
        if self.import_ok is None:
            self.import_ok = self.commands.native('test-import', project, '--import-only')
        passed = self.import_ok and self.commands.native('test', project, '--test-only')
        self.step('test', passed)
        unchanged = (source_before == runtime.golden_hashes(self.worktree)
                     and copy_before == runtime.golden_hashes(project))
        status = subprocess.run(['git', '-C', str(self.worktree), 'status', '--porcelain', '--',
                                 *runtime.GOLDENS], capture_output=True, text=True)
        unchanged = unchanged and status.returncode == 0 and not status.stdout.strip()
        runtime.write_json(self.output / 'golden.json', {'unchanged': unchanged,
                           'source_before': source_before, 'snapshot_before': copy_before,
                           'git_exit': status.returncode, 'git_status': status.stdout})
        self.step('golden', unchanged)

    def typecheck(self):
        self.import_ok = self.commands.native('typecheck', self.snapshot(), '--import-only')
        self.step('typecheck', self.import_ok)

    def probe(self, gate):
        ids = evaluate.probe_ids(gate)
        if not ids:
            self.step('probe', 'skip')
            return
        spec = self.manifest.get('probe', {})
        count, refs = spec.get('n', 5), spec.get('reference', [])
        if isinstance(count, bool) or not isinstance(count, int) or count < 1:
            raise ValueError('probe.n must be a positive integer')
        if not isinstance(refs, list) or not all(isinstance(item, str) for item in refs):
            raise ValueError('probe.reference must be an array of ids')
        output, reference = self.output / 'probe.json', self.output / 'probe-ref.json'
        common = ['--n', str(count), '--jobs', '1', '--content', str(self.worktree / 'content/base')]
        ok = self.commands.tool('probe', 'probe', *ids, *common, '--json', output, timeout=3600)
        if refs:
            ok = self.commands.tool('probe-ref', 'probe', *refs, *common, '--json', reference, timeout=3600) and ok
        if ok and output.is_file() and (not refs or reference.is_file()):
            value = evaluate.load(output)
            expected_ids = {item.split(':', 1)[-1] for item in ids}
            present = {row.get('id', '').split(':', 1)[-1] for row in value.get('results', [])}
            if not expected_ids.issubset(present):
                ok = False
            else:
                verdict = evaluate.eval_probe(value, self.manifest, evaluate.load(reference) if refs else None)
                runtime.write_json(self.output / 'probe-verdict.json', verdict)
                self.extra['probe-verdict'] = verdict
                ok = verdict['ok']
        else:
            ok = False
        self.step('probe', ok)

    def run(self):
        checks = self.manifest.get('checks', list(DEFAULT_CHECKS))
        if not isinstance(checks, list) or any(item not in DEFAULT_CHECKS for item in checks):
            raise ValueError('Unknown or invalid manifest.checks')
        gate = self.gate()
        if self.steps['gate'] != 'ok':
            return
        tasks = []
        if 'check' in checks:
            tasks.append(('check', self.check))
        if 'lore' in checks:
            tasks.append(('lore', lambda: self.step('lore', self.commands.tool('lore', 'check-lore', self.worktree / 'content/lore'))))
        if any(path.startswith('content/base/world/') for path in gate['approved']):
            tasks.append(('ops', self.ops))
        if 'typecheck' in checks:
            tasks.append(('typecheck', self.typecheck))
        if 'test' in checks:
            tasks.append(('test', self.tests))
        if 'probe' in checks:
            tasks.append(('probe', lambda: self.probe(gate)))
        for name in ('playtest', 'readlist'):
            if name in checks:
                tasks.append((name, lambda name=name: self.evaluate(name)))
        for name, task in tasks:
            try:
                task()
            except (ValueError, OSError, KeyError, TypeError, subprocess.SubprocessError) as error:
                self.step(name, False)
                self.extra.setdefault('errors', {})[name] = str(error)

    def evaluate(self, name):
        spec = self.manifest.get('playtest' if name == 'playtest' else 'report', {})
        if spec.get('file'):
            source = runtime.local(spec['file'])
            if name == 'playtest' and source.is_file():
                for row in evaluate.load(source).get('rows', []):
                    if row.get('log'):
                        runtime.local(source.parent / row['log'])
        fn = evaluate.eval_playtest if name == 'playtest' else evaluate.eval_readlist
        value = fn(self.manifest, ROOT)
        runtime.write_json(self.output / (name + '.json'), value)
        self.extra[name] = value
        self.step(name, value['ok'])

    def verdict(self, round_number):
        return {'batch': self.manifest['id'], 'round': round_number,
                'at': datetime.datetime.now().isoformat(timespec='seconds'),
                'ok': bool(self.steps) and all(value in ('ok', 'skip') for value in self.steps.values()),
                'steps': self.steps, **self.extra,
                'artifacts': self.output.relative_to(ROOT).as_posix(),
                'typecheckMeaning': 'Godot headless import/parse; not TypeScript typechecking'}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('worktree')
    parser.add_argument('manifest')
    parser.add_argument('--record', action='store_true')
    parser.add_argument('--godot', default=str(ROOT / 'Godot_v4.7.2-stable_win64_console.exe'))
    args = parser.parse_args(argv)
    try:
        worktree, manifest_path = runtime.local(args.worktree), runtime.local(args.manifest)
        manifest = evaluate.load(manifest_path)
        parent = runtime.local(manifest.get('reportDir', 'wf/workflows/dispatch/handoffs/_batches/' + manifest['id'])) / 'accept'
        parent.mkdir(parents=True, exist_ok=True)
        output = runtime.local(parent / 'runs' / str(time.time_ns()))
        output.mkdir(parents=True)
        rounds = [int(p.stem.split('-')[-1]) for p in parent.glob('verdict-*.json') if p.stem.split('-')[-1].isdigit()]
        round_number = max(rounds, default=0) + 1
        commands = runtime.Commands(output, args.godot)
        acceptance = Acceptance(worktree, manifest_path, output, commands)
        try:
            acceptance.run()
        except (ValueError, OSError, KeyError, TypeError, subprocess.SubprocessError) as error:
            acceptance.step('gate', False)
            acceptance.extra['error'] = str(error)
        verdict = acceptance.verdict(round_number)
        target = parent / ('verdict-' + str(round_number) + '.json')
        with target.open('x', encoding='utf-8') as file:
            json.dump(verdict, file, ensure_ascii=False, indent=1)
            file.write('\n')
        runtime.write_json(parent / 'verdict.json', verdict)
        if args.record:
            evaluate.record(manifest_path, target)
        print(('ACCEPT' if verdict['ok'] else 'REJECT') + ' batch=' + str(manifest['id'])
              + ' round=' + str(round_number) + ' verdict=' + str(target))
        return 0 if verdict['ok'] else 1
    except (ValueError, OSError, KeyError, TypeError) as error:
        parser.error(str(error))


if __name__ == '__main__':
    sys.exit(main())
