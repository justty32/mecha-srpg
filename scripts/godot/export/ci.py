"""Pinned CI pipeline, or offline native import/tests for an isolated repo project."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import urllib.request
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
from native import Runner, ROOT, LINUX_NAME, ARCHIVE_SHA, fixed_godot


def acquire_editor():
    tools = ROOT / '.godot-tools'
    if tools.resolve() != tools:
        raise ValueError('Redirected CI tool directory')
    tools.mkdir(exist_ok=True)
    archive = tools / (LINUX_NAME + '.zip')
    exe = tools / LINUX_NAME
    record = tools / 'editor-verified.json'
    if any(path.resolve() != path for path in (archive, exe, record)):
        raise ValueError('Redirected CI editor artifact')
    url = 'https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable/' + LINUX_NAME + '.zip'
    with urllib.request.urlopen(url, timeout=90) as response:
        data = response.read(77860425)
    if len(data) != 77860424 or hashlib.sha256(data).hexdigest() != ARCHIVE_SHA:
        raise ValueError('Pinned editor archive mismatch')
    archive.write_bytes(data)
    with zipfile.ZipFile(archive) as bundle:
        editor = bundle.read(LINUX_NAME)
    exe.write_bytes(editor)
    exe.chmod(0o700)
    record.write_text(json.dumps(dict(archive_sha256=ARCHIVE_SHA,
                                     exe_sha256=hashlib.sha256(editor).hexdigest())), encoding='utf-8')
    return fixed_godot(exe)


def emit(marker, ok, runner=None, error=None):
    result = dict(ok=ok, completed=runner.completed if runner else [],
                  profile=runner.profile if runner else None,
                  stageCount=len(runner.stages) if runner else 0,
                  project=str(runner.project) if runner else None,
                  runtime=str(runner.runtime) if runner else None)
    if error:
        result['error'] = str(error)
    print(marker + ' ' + json.dumps(result, ensure_ascii=True), flush=True)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--project', type=Path)
    parser.add_argument('--godot', type=Path)
    parser.add_argument('--profile', choices=('release', 'full'), default='release')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--test-only', action='store_true')
    mode.add_argument('--import-only', action='store_true')
    args = parser.parse_args(argv)
    local = args.test_only or args.import_only
    if local and (args.project is None or args.godot is None):
        parser.error('Offline mode requires explicit --project and --godot')
    if not local and (args.project is not None or args.godot is not None):
        parser.error('Explicit local paths require --test-only or --import-only')
    runner = None
    marker = 'NATIVE_IMPORT_RESULT' if args.import_only else 'NATIVE_TESTS_RESULT'
    emitted = False
    try:
        if local:
            # This branch has no acquisition or export call, including on failure.
            runner = Runner(args.project, args.godot, profile=args.profile)
            if args.import_only:
                runner.import_project()
            else:
                runner.run_stages()
            emit(marker, True, runner)
            return 0
        if os.name == 'nt':
            raise RuntimeError('Default acquisition is Linux CI only; use an offline mode locally')
        os.nice(19)
        runner = Runner(ROOT, profile=args.profile)
        runner.run_stages('boundary')
        runner.godot = acquire_editor()
        runner.import_project()
        runner.run_stages('native')
        emit(marker, True, runner)
        emitted = True
        subprocess.run([sys.executable, '-IB', 'scripts/godot/export/templates.py'], check=True, cwd=ROOT)
        subprocess.run([sys.executable, '-IB', 'scripts/godot/export.py', '--godot', str(runner.godot),
                        '--target', 'web', '--skip-import'], check=True, cwd=ROOT)
        return 0
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        if not emitted:
            emit(marker, False, runner, error)
        else:
            print('Native export failed: ' + str(error), file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
