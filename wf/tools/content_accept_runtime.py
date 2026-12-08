"""Repository-local snapshots and fail-closed native content acceptance commands."""
import hashlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile

ROOT = Path(__file__).resolve().parents[2]
NATIVE_DIRS = ('game', 'scenes', 'assets', 'content', 'schemas', 'tests/godot',
               'scripts/godot', 'addons', 'wf/tools', 'wf/workflows/content')
NATIVE_FILES = ('project.godot', 'export_presets.cfg', '.gitignore')
GOLDENS = ('tests/godot/fixtures/golden',
           'tests/godot/oracles/ops/integration/sim/goldens.json',
           'test/golden', 'src/ops/sim/fixtures')
ERROR = re.compile(r'SCRIPT ERROR|^ERROR:', re.MULTILINE)
ANSI = re.compile(r'\x1b\[[0-?]*[ -/]*[@-~]')


def local(value, root=ROOT):
    root = root.resolve()
    lexical = Path(value)
    if not lexical.is_absolute():
        lexical = root / lexical
    path = lexical.resolve()
    if not path.is_relative_to(root):
        raise ValueError('Path must remain inside repository: ' + str(value))
    for item in (lexical, *lexical.parents):
        if item == root.parent:
            break
        if item.is_symlink() or (hasattr(item, 'is_junction') and item.is_junction()):
            raise ValueError('Redirected path refused: ' + str(item))
    return path


def write_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')


def extract_content(data, destination):
    destination = local(destination)
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:') as archive:
        for item in archive:
            name = Path(item.name)
            if name.is_absolute() or '..' in name.parts or name.parts[0] not in ('content', 'schemas'):
                raise ValueError('Unsafe archive member: ' + item.name)
            target = local(destination / name)
            if not target.is_relative_to(destination):
                raise ValueError('Archive member escapes snapshot')
            if item.isdir():
                target.mkdir(parents=True, exist_ok=True)
            elif item.isfile():
                payload = archive.extractfile(item).read()
                if target.exists() and target.read_bytes() != payload:
                    raise ValueError('Existing BASE snapshot differs: ' + item.name)
                target.parent.mkdir(parents=True, exist_ok=True)
                if not target.exists():
                    target.write_bytes(payload)
            else:
                raise ValueError('Archive links/devices are forbidden: ' + item.name)
    return destination


def base_snapshot(base):
    commit = subprocess.check_output(['git', '-C', str(ROOT), 'rev-parse', '--verify',
                                     '--end-of-options', str(base) + '^{commit}']).decode().strip()
    if not re.fullmatch('[0-9a-f]{40,64}', commit):
        raise ValueError('Invalid BASE commit')
    raw = subprocess.check_output(['git', '-C', str(ROOT), 'archive', '--format=tar',
                                   commit, '--', 'content', 'schemas'])
    destination = local(ROOT / '.godot-tools/content-accept/bases' / commit)
    extract_content(raw, destination)
    return destination


def native_snapshot(worktree, destination):
    worktree, destination = local(worktree), local(destination)
    if not (worktree / 'project.godot').is_file() or not (worktree / 'game/ui/shell.gd').is_file():
        raise ValueError('Batch worktree must be based on the native Godot migration')
    if destination.exists():
        raise ValueError('Native snapshot must be a new directory')
    paths = [worktree / name for name in NATIVE_FILES if (worktree / name).is_file()]
    for name in NATIVE_DIRS:
        folder = worktree / name
        if folder.exists():
            local(folder)
            for current, dirs, files in os.walk(folder, followlinks=False):
                for child in dirs:
                    local(Path(current) / child)
                dirs[:] = [d for d in dirs if d not in ('.godot', '.godot-tools', '__pycache__')]
                paths.extend(Path(current) / file for file in files)
    rows = []
    for source in sorted(paths):
        local(source)
        relative = source.relative_to(worktree)
        target = local(destination / relative)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
        data = target.read_bytes()
        rows.append({'file': relative.as_posix(), 'bytes': len(data),
                     'sha256': hashlib.sha256(data).hexdigest()})
    write_json(destination.parent / 'native-snapshot.json', rows)
    return destination


def golden_hashes(project):
    result = {}
    for name in GOLDENS:
        source = project / name
        paths = sorted(source.rglob('*')) if source.is_dir() else [source]
        for path in paths:
            if path.is_file():
                local(path)
                result[path.relative_to(project).as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
    return result


def marker_ok(text, marker):
    matches = [line[len(marker) + 1:] for line in text.splitlines() if line.startswith(marker + ' ')]
    if len(matches) != 1:
        return False
    try:
        value = json.loads(matches[0])
    except json.JSONDecodeError:
        return False
    return isinstance(value, dict) and value.get('ok') is True


class Commands:
    def __init__(self, output, godot):
        self.output, self.godot = local(output), local(godot)
        if os.name != 'nt' and self.godot.suffix.lower() == '.exe':
            raise ValueError('Linux/WSL requires a repository-local Linux Godot via --godot; use PowerShell Python for Windows Godot')

    def run(self, name, argv, marker=None, summary=None):
        path = self.output / (name + '.txt')
        with path.open('w', encoding='utf-8') as log:
            result = subprocess.run(argv, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)
        text = ANSI.sub('', path.read_text(encoding='utf-8', errors='replace'))
        ok = result.returncode == 0 and not ERROR.search(text)
        if marker:
            ok = ok and marker_ok(text, marker)
        if summary:
            ok = ok and bool(re.search(summary, text, re.MULTILINE))
        write_json(self.output / (name + '-process.json'), {
            'command': argv, 'actual_exit': result.returncode, 'effective_ok': bool(ok),
            'marker': marker, 'summary': summary})
        return bool(ok)

    def tool(self, name, verb, *arguments, project=ROOT, timeout=180):
        summary = r'^OK 0 errors(?:,|$)' if verb in ('check-content', 'check-world') else None
        if verb == 'check-lore':
            summary = r'^errors=0 warnings=\d+\s*$'
        return self.run(name, [sys.executable, '-IB', str(ROOT / 'scripts/godot/game-tools.py'),
                              '--godot', str(self.godot), '--project', str(project),
                              '--timeout', str(timeout), '--', verb, *map(str, arguments)], summary=summary)

    def native(self, name, project, mode):
        marker = 'NATIVE_IMPORT_RESULT' if mode == '--import-only' else 'NATIVE_TESTS_RESULT'
        return self.run(name, [sys.executable, '-IB', str(ROOT / 'scripts/godot/export/ci.py'),
                              '--godot', str(self.godot), '--project', str(project), mode], marker=marker)
