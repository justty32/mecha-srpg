"""One offline native stage runner shared by CI and content acceptance."""
import hashlib
import importlib.util
import json
import os
import re
from pathlib import Path
import signal
import subprocess
import sys
import time

from scanner import engine_failures

ROOT = Path(__file__).resolve().parents[3]
LINUX_NAME = 'Godot_v4.7.2-stable_linux.x86_64'
ARCHIVE_SHA = 'cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4'


def physical_project(value):
    original = Path(value).absolute()
    project = original.resolve(strict=True)
    if project != original or not project.is_relative_to(ROOT) or not (project / 'project.godot').is_file():
        raise ValueError('Project must be a physical native project inside this repository')
    if (project / 'project.godot').resolve() != project / 'project.godot':
        raise ValueError('Redirected project configuration')
    for name in ('game', 'scenes', 'assets', 'content', 'schemas', 'tests/godot', 'scripts/godot', 'addons'):
        base = project / name
        pending = [base] if base.exists() else []
        while pending:
            directory = pending.pop()
            if directory.is_symlink() or directory.resolve() != directory:
                raise ValueError('Redirected native project directory')
            with os.scandir(directory) as entries:
                for item in entries:
                    if item.is_symlink() or getattr(item.stat(follow_symlinks=False), 'st_file_attributes', 0) & 0x400:
                        raise ValueError('Native project symlink/reparse points are not supported')
                    if item.is_dir(follow_symlinks=False):
                        pending.append(Path(item.path))
    return project


def fixed_godot(value):
    original = Path(value).absolute()
    exe = original.resolve(strict=True)
    windows = ROOT / 'Godot_v4.7.2-stable_win64_console.exe'
    linux = ROOT / '.godot-tools' / LINUX_NAME
    if original != exe or exe not in (windows, linux) or not exe.is_file():
        raise ValueError('Use the designated Windows console or pinned CI Godot executable')
    if exe == linux:
        record = json.loads((ROOT / '.godot-tools/editor-verified.json').read_text())
        if (record.get('archive_sha256') != ARCHIVE_SHA
                or record.get('exe_sha256') != hashlib.sha256(exe.read_bytes()).hexdigest()):
            raise ValueError('CI executable verification is missing or no longer matches')
    return exe


class Runner:
    def __init__(self, project, godot=None, profile='release'):
        if profile not in ('release', 'full'):
            raise ValueError('Unknown native test profile')
        self.profile = profile
        self.project = physical_project(project)
        self.godot = fixed_godot(godot) if godot is not None else None
        self.runtime = self.project / '.godot-tools/native-checks' / (time.strftime('%Y%m%d-%H%M%S') + '-' + str(time.time_ns() % 1_000_000_000))
        if self.runtime.resolve() != self.runtime:
            raise ValueError('Redirected native check runtime')
        self.runtime.mkdir(parents=True, exist_ok=True)
        spec = importlib.util.spec_from_file_location('native_release_adapter', ROOT / 'scripts/godot/export.py')
        self.release = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.release)
        self.release.BUILD = self.runtime
        manifest = self.project / 'scripts/godot/export/native-stages.json'
        document = json.loads(manifest.read_text(encoding='utf-8'))
        all_stages = document['rows']
        self.stages = [stage for stage in all_stages if profile in stage.get('profiles', [])]
        if (document.get('contract') != 'wf-table/1' or not self.stages
                or len({stage['stage'] for stage in self.stages}) != len(self.stages)
                or not {'boundary', 'native'}.issubset({stage['phase'] for stage in self.stages})):
            raise ValueError('Native stage manifest must be complete, nonempty and unique')
        if any(not re.fullmatch(r'[A-Za-z0-9_-]+', stage['stage']) for stage in self.stages):
            raise ValueError('Unsafe native stage log name')
        if not self.stages:
            raise ValueError('Native profile must select at least one stage')
        self.completed = []

    def import_project(self):
        if self.godot is None:
            raise ValueError('A verified local Godot executable is required')
        self.release.run(self.godot, ['--editor', '--import'], 'native-import', 180, project=self.project)

    def _script(self, relative):
        if Path(relative).is_absolute() or '..' in Path(relative).parts:
            raise ValueError('Native stage paths must stay relative to the project')
        path = self.project / relative
        if not path.is_file() or not path.resolve().is_relative_to(self.project):
            raise ValueError('Stage script is absent or outside the project: ' + relative)
        return path

    def _python(self, stage):
        command = stage['command']
        if len(command) < 3 or command[1] != '-IB' or not command[2].startswith('tests/godot/'):
            raise ValueError('Only repository native Python test supervisors are permitted')
        self._script(command[2])
        env = dict(os.environ, MECHA_GODOT_EXE=str(self.godot or ''), MECHA_GODOT_RUNTIME=self.runtime.as_posix())
        for key in ('APPDATA', 'LOCALAPPDATA', 'TMP', 'TEMP', 'TMPDIR', 'XDG_DATA_HOME', 'XDG_CACHE_HOME', 'XDG_CONFIG_HOME'):
            env[key] = str(self.runtime)
        log_path = self.runtime / (stage['stage'] + '.log')
        flags = subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS if os.name == 'nt' else 0
        with log_path.open('w', encoding='utf-8') as log:
            process = subprocess.Popen([sys.executable, *command[1:]], cwd=self.project, env=env,
                                       stdout=log, stderr=subprocess.STDOUT, creationflags=flags,
                                       start_new_session=os.name != 'nt')
            try:
                code = process.wait(timeout=stage['timeout_seconds'])
            except subprocess.TimeoutExpired:
                if os.name == 'nt':
                    subprocess.run(['taskkill.exe', '/PID', str(process.pid), '/T', '/F'], check=False,
                                   creationflags=subprocess.CREATE_NO_WINDOW, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                else:
                    os.killpg(process.pid, signal.SIGKILL)
                process.wait()
                code = 124
        output = log_path.read_text(encoding='utf-8', errors='replace')
        print(''.join(output.splitlines(keepends=True)[-20:]), end='')
        if code or engine_failures(output):
            raise RuntimeError(stage['stage'] + ' failed; ' + str(log_path))

    def run_stages(self, phase=None):
        for stage in self.stages:
            if phase and stage['phase'] != phase:
                continue
            if any(token in stage['arguments'] + stage['command'] for token in ('--native-only', '--allow-partial-oracle')):
                raise ValueError('Partial native coverage is forbidden')
            print('NATIVE_STAGE', stage['stage'], flush=True)
            if stage['kind'] == 'python':
                self._python(stage)
            elif stage['kind'] == 'godot' and self.godot is not None:
                script = stage['script']
                if not script.startswith('res://tests/godot/') or '..' in script:
                    raise ValueError('Only native test scripts may run')
                self._script(script.removeprefix('res://'))
                args = ['--script', script]
                if stage['arguments']:
                    args += ['--', *stage['arguments']]
                self.release.run(self.godot, args, stage['stage'], stage['timeout_seconds'],
                                 project=self.project, require_result=True)
            else:
                raise ValueError('Native stage has no local verified engine or unsupported kind')
            self.completed.append(stage['stage'])
