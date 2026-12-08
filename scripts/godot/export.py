"""Run bounded release exports with repo-local runtime and strict log checking."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / '.godot-tools/export-build'
sys.path.insert(0, str(ROOT / 'scripts/godot/export'))
from ready import has_release_ready
from scanner import engine_failures, output_failures


def has_engine_error(output):
    return bool(engine_failures(output))


def smoke(require_ready=False):
    arguments = ['--', '--release-smoke'] if require_ready else ['--quit-after', '3']
    run(BUILD / 'windows/mecha-srpg.exe', arguments, 'windows-ready' if require_ready else 'windows-smoke',
        120 if require_ready else 60, project=BUILD / 'windows', path_override=False,
        validator=has_release_ready if require_ready else None)


def verify(target):
    directory = BUILD / target
    pack = directory / ('mecha-srpg.pck' if target == 'windows' else 'index.pck')
    subprocess.run([sys.executable, '-IB', str(ROOT / 'scripts/godot/export/check_pack.py'),
                    str(pack)], cwd=ROOT, check=True)
    for source, name in (
        ('game/core/collation/LICENSE-ICU.txt', 'LICENSE-ICU.txt'),
        ('assets/ui/fonts/OFL.txt', 'OFL-NotoSansTC.txt'),
        ('assets/ui/fonts/OFL-JP.txt', 'OFL-NotoSansJP.txt')):
        shutil.copyfile(ROOT / source, directory / name)


def run(exe, arguments, label, timeout=240, project=ROOT, path_override=True,
        validator=None, require_result=False):
    runtime = BUILD / 'runtime'
    runtime.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    for key in ('APPDATA', 'LOCALAPPDATA', 'TMP', 'TEMP', 'TMPDIR',
                'XDG_DATA_HOME', 'XDG_CACHE_HOME', 'XDG_CONFIG_HOME'):
        env[key] = str(runtime)
    env['MECHA_GODOT_RUNTIME'] = runtime.as_posix()
    command = [str(exe), '--headless']
    if path_override:
        command += ['--path', str(project)]
    command += ['--audio-driver', 'Dummy', *arguments]
    flags = (subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS) if os.name == 'nt' else 0
    log_path = BUILD / (label + '.log')
    started = time.monotonic()
    with log_path.open('w', encoding='utf-8') as log:
        process = subprocess.Popen(command, env=env, cwd=project, stdout=log,
                                   stderr=subprocess.STDOUT, creationflags=flags)
        print('START', label, 'PID', process.pid, 'TIMEOUT', timeout, flush=True)
        try:
            code = process.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            if os.name == 'nt':
                subprocess.run(['taskkill.exe', '/PID', str(process.pid), '/T', '/F'],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                               creationflags=subprocess.CREATE_NO_WINDOW, check=False)
            else:
                process.kill()
            process.wait()
            code = 124
    output = log_path.read_text(encoding='utf-8', errors='replace')
    print(''.join(output.splitlines(keepends=True)[-35:]), end='')
    failures = output_failures(output) if require_result else engine_failures(output)
    if validator and not validator(output):
        failures.append('missing-or-invalid-release-ready')
    if failures:
        code = code or 1
    evidence = dict(command=command, pid=process.pid, engine_exit=process.returncode, effective_exit=code, failures=failures,
                    elapsed_seconds=time.monotonic() - started,
                    mcp_runtime_present='MECHA_GODOT_MCP_RUNTIME' in env)
    log_path.with_suffix('.json').write_text(json.dumps(evidence, indent=2), encoding='utf-8')
    print('TERMINAL', label, 'EXIT', code, 'LOG', log_path.relative_to(ROOT), flush=True)
    if code:
        raise RuntimeError(f'{label} failed ({code}); see {log_path}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--godot', default=str(ROOT / 'Godot_v4.7.2-stable_win64_console.exe'))
    parser.add_argument('--target', choices=('windows', 'web', 'all'), default='all')
    parser.add_argument('--import-only', action='store_true')
    parser.add_argument('--skip-import', action='store_true')
    parser.add_argument('--no-smoke', action='store_true')
    parser.add_argument('--smoke-only', action='store_true')
    parser.add_argument('--verify-only', action='store_true')
    parser.add_argument('--require-ready', action='store_true')
    args = parser.parse_args()
    if args.require_ready and (args.no_smoke or args.verify_only or args.target == 'web'):
        parser.error('--require-ready requires a Windows entrypoint smoke')
    exe = Path(args.godot).resolve()
    if BUILD.resolve() != BUILD:
        raise ValueError('Refusing redirected release directory')
    BUILD.mkdir(parents=True, exist_ok=True)
    if args.verify_only:
        for target in ('windows', 'web'):
            if args.target in (target, 'all'):
                verify(target)
        return
    if args.smoke_only:
        if args.target == 'web' or args.import_only or args.no_smoke:
            parser.error('--smoke-only is a Windows stage and cannot combine with import/no-smoke')
        smoke(args.require_ready)
        return
    if not args.skip_import:
        run(exe, ['--editor', '--import'], 'import')
    if args.import_only:
        return
    for target, preset, filename in (
        ('windows', 'Windows Release', 'mecha-srpg.exe'), ('web', 'Web Release', 'index.html')):
        if args.target not in (target, 'all'):
            continue
        directory = BUILD / target
        directory.mkdir(parents=True, exist_ok=True)
        run(exe, ['--export-release', preset, str(directory / filename)], target + '-export')
        if not (directory / filename).is_file():
            raise RuntimeError('Export output missing')
        verify(target)
    if args.target in ('windows', 'all') and not args.no_smoke:
        smoke(args.require_ready)


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    main()
