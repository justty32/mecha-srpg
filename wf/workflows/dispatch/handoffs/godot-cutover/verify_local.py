"""Validate only the cutover owner's explicitly authorized files (no engine)."""
import ast
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[5]
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT / 'wf/tools'))
from tabledb import Table, load
from tabledb_links import broken
from check_anchors import markdown_anchors, without_code_spans, LINK_RE, FENCE_RE

FILES = ('README.md', 'PROJECT.md', 'SPEC.md', 'AGENTS.md',
         'wf/tools/content_accept.sh', 'wf/tools/content_accept_native.py',
         'wf/tools/content_accept_runtime.py', 'wf/tools/test_content_accept_native.py',
         'wf/workflows/common/conventions.md', 'wf/workflows/dev-env.md',
         'wf/workflows/dev-env/godot.md', 'wf/workflows/testing.md',
         'wf/workflows/testing-checks.json', 'wf/workflows/planning/specs/core/README.md',
         'wf/workflows/planning/specs/core/architecture.md',
         'wf/workflows/planning/specs/core/constraints.json',
         'wf/workflows/content/README.md', 'wf/workflows/content/batch.md',
         'wf/workflows/content/playtest.md', 'wf/workflows/content/acceptance-playtest.md')


def main():
    paths = [ROOT / name for name in FILES] + sorted(p for p in HERE.iterdir() if p.is_file())
    errors, rows = [], []
    for path in paths:
        raw = path.read_bytes()
        name = path.relative_to(ROOT).as_posix()
        rows.append({'file': name, 'bytes': len(raw), 'sha256': hashlib.sha256(raw).hexdigest()})
        if len(raw) >= 1_000_000:
            errors.append(name + ': file >= 1 MB')
        if path.suffix == '.py':
            ast.parse(raw.decode('utf-8'), filename=name)
            if len(raw.splitlines()) > 300:
                errors.append(name + ': code exceeds 300 lines')
        if path.suffix == '.json':
            value = json.loads(raw)
            if isinstance(value, dict) and value.get('contract') == 'wf-table/1':
                errors.extend(name + ': ' + str(row) for row in broken(load(str(path))))
        if path.suffix != '.md':
            continue
        if 'wf/workflows/' in name and len(raw) > 8192:
            errors.append(name + ': workflow markdown exceeds 8192 bytes')
        fence = None
        for line_number, line in enumerate(raw.decode('utf-8').splitlines(), 1):
            match = FENCE_RE.match(line)
            if match:
                fence = None if fence else match.group(1)
                continue
            if fence:
                continue
            for match in LINK_RE.finditer(without_code_spans(line)):
                target = match.group(1).split(' "')[0]
                if re.match(r'^[a-zA-Z][a-zA-Z+.-]*:', target):
                    continue
                relative, _, fragment = target.partition('#')
                resolved = (path.parent / relative).resolve() if relative else path
                if not resolved.exists():
                    errors.append(f'{name}:{line_number}: missing {target}')
                elif fragment and resolved.suffix == '.md' and fragment not in markdown_anchors(resolved):
                    errors.append(f'{name}:{line_number}: missing anchor {target}')
    if len(paths) > 40 or sum(row['bytes'] for row in rows) > 2_000_000:
        errors.append('Owner scope exceeds 40 files / 2 MB')
    result = {'files': len(paths), 'bytes': sum(row['bytes'] for row in rows),
              'errors': errors, 'full_wf_lint_run': False, 'engine_run': False}
    table = Table(str(HERE / 'scope-files.json'), ['file', 'bytes', 'sha256'], meta={
        'contract': 'wf-table/1', 'source': 'REPORT.md', 'extracted': '2026-12-08',
        'note': 'Capacity includes this table; its own hash is omitted to avoid a self-referential digest.'})
    for row in rows:
        if row['file'] != (HERE / 'scope-files.json').relative_to(ROOT).as_posix():
            table.add(row)
    table.save()
    print(json.dumps(result, ensure_ascii=False))
    return int(bool(errors))


if __name__ == '__main__':
    sys.exit(main())
