"""Read-only static scan of original UI test value-import closure."""
from pathlib import Path
import hashlib
import json
import re

ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / 'wf/workflows/dispatch/handoffs/godot-ui/source-audit.json'
EDGE = re.compile(r'^\s*(?:import|export)\s+(?!type\b)[^;]*?\sfrom\s*["\']([^"\']+)["\']', re.MULTILINE)
RISK = re.compile(r'/tmp|\b(?:writeFile(?:Sync)?|mkdtemp(?:Sync)?|mkdir(?:Sync)?|execFile(?:Sync)?|createServer)\b|node:child_process|GOLDEN_UPDATE|UPDATE_GOLDEN|\.listen\(')


def main():
    queue = sorted((ROOT / 'src/ui-adapter').rglob('*.test.ts'))
    seen = set()
    rows = []
    while queue:
        path = queue.pop()
        if path in seen or not path.is_file():
            continue
        seen.add(path)
        text = path.read_text(encoding='utf-8')
        hits = [dict(line=index+1, text=line.strip()) for index, line in enumerate(text.splitlines()) if RISK.search(line)]
        for edge in EDGE.findall(text):
            if edge.startswith('.') and edge.endswith('.ts'):
                queue.append((path.parent / edge).resolve())
        rows.append(dict(id=path.relative_to(ROOT).as_posix(),
                         sha256=hashlib.sha256(path.read_bytes()).hexdigest(), findings=hits))
    import sys
    sys.path.insert(0, str(ROOT / 'wf/tools'))
    from tabledb import load
    if not OUT.exists():
        OUT.write_text(json.dumps(dict(contract='wf-table/1', source='REPORT.md', extracted='2026-12-08',
                                     columns=['id', 'sha256', 'findings'], rows=[])), encoding='utf-8')
    table = load(str(OUT))
    table.rows[:] = sorted(rows, key=lambda row: row['id'])
    table.save()
    print(json.dumps(dict(scanned=len(rows), flagged=[row for row in rows if row['findings']]), ensure_ascii=False))


if __name__ == '__main__':
    main()
