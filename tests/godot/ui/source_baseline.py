"""Run unchanged original UI tests once, on a battle-scheduled native Node slot."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / '.godot-tools/ui-source'


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--timeout', type=int, default=900)
    parser.add_argument('--file', action='append', default=[])
    parser.add_argument('--start', type=int, default=0)
    parser.add_argument('--stop', type=int)
    args = parser.parse_args()
    files = [ROOT / value for value in args.file] if args.file else sorted((ROOT / 'src/ui-adapter').rglob('*.test.ts'))
    files = files[args.start:args.stop]
    if not files:
        parser.error('Empty source test selection')
    for path in files:
        if not path.resolve().is_relative_to((ROOT / 'src/ui-adapter').resolve()) or not path.name.endswith('.test.ts'):
            parser.error('Only original src/ui-adapter tests are permitted')
    OUT.mkdir(parents=True, exist_ok=True)
    node = shutil.which('node')
    if node is None:
        raise RuntimeError('Existing native Node is unavailable')
    env = dict(os.environ, APPDATA=str(OUT), LOCALAPPDATA=str(OUT), TEMP=str(OUT), TMP=str(OUT),
               TMPDIR=str(OUT), XDG_CACHE_HOME=str(OUT), NODE_COMPILE_CACHE=str(OUT / 'node-cache'))
    flags = subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS
    version = subprocess.check_output([node, '--version'], cwd=ROOT, env=env,
                                      creationflags=flags, text=True).strip()
    if int(version.lstrip('v').split('.')[0]) < 24:
        raise RuntimeError('Original TypeScript baseline needs existing Node 24+')
    sources = {str(path.relative_to(ROOT)): hashlib.sha256(path.read_bytes()).hexdigest() for path in files}
    command = [node, '--test', '--test-concurrency=1', '--test-reporter=tap', *[str(path.relative_to(ROOT)) for path in files]]
    stamp = time.strftime('%Y%m%d-%H%M%S')
    log_path = OUT / (stamp + '.log')
    started = time.monotonic()
    timed_out = False
    with log_path.open('w', encoding='utf-8') as log:
        with subprocess.Popen(command, cwd=ROOT, env=env, stdout=log,
                              stderr=subprocess.STDOUT, creationflags=flags) as process:
            print(json.dumps(dict(stage='source-start', wrapper_pid=os.getpid(), node_pid=process.pid,
                                  files=[str(path.relative_to(ROOT)) for path in files],
                                  log=str(log_path.relative_to(ROOT))), ensure_ascii=False), flush=True)
            try:
                code = process.wait(timeout=args.timeout)
            except subprocess.TimeoutExpired:
                timed_out = True
                subprocess.run(['taskkill.exe', '/PID', str(process.pid), '/T', '/F'],
                               creationflags=subprocess.CREATE_NO_WINDOW, check=False,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                process.wait()
                code = 124
            pid = process.pid
    output = log_path.read_text(encoding='utf-8', errors='replace')
    summary = dict(re.findall(r'^# (tests|pass|fail|cancelled|skipped) (\d+)\s*$', output, re.MULTILINE))
    changed = [str(path.relative_to(ROOT)) for path in files
               if hashlib.sha256(path.read_bytes()).hexdigest() != sources[str(path.relative_to(ROOT))]]
    evidence = dict(command=command, node_version=version, pid=pid, exit=code, timed_out=timed_out,
                    elapsed_seconds=time.monotonic()-started, summary=summary,
                    source_sha256=sources, changed_sources=changed, log=str(log_path.relative_to(ROOT)))
    log_path.with_suffix('.json').write_text(json.dumps(evidence, ensure_ascii=False, indent=2), encoding='utf-8')
    print(json.dumps(evidence | {'source_sha256': f'{len(sources)} unchanged test files'}, ensure_ascii=False))
    return code or int(bool(changed))


if __name__ == '__main__':
    sys.exit(main())
