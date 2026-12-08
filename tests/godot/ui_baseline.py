"""原UI唯讀清單；以tabledb保存來源案例與原生對應，不執行Node。"""
from pathlib import Path
import hashlib
import json
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'wf/tools'))
from tabledb import load

DEST = ROOT / 'wf/workflows/dispatch/handoffs/godot-ui/coverage.json'


def collect():
    rows = []
    files = sorted((ROOT / 'src/ui-adapter').rglob('*.test.ts'))
    for path in files:
        text = path.read_text(encoding='utf-8')
        cases = re.findall(r'\b(?:test|it)\s*\(\s*(["\'`])(.*?)\1', text)
        relative = path.relative_to(ROOT).as_posix()
        area = 'wiki' if '/wiki/' in relative else 'ops' if '/ops/' in relative else 'battle'
        if path.name == 'shell.test.ts':
            area = 'shell'
        rows.append(dict(id=relative, area=area, source=relative,
                         cases=[name for _, name in cases],
                         sha256=hashlib.sha256(path.read_bytes()).hexdigest(),
                         native='', status='pending', evidence='未執行本輪來源基準'))
    for path in sorted((ROOT / 'e2e').glob('*.spec.ts')):
        text = path.read_text(encoding='utf-8')
        cases = re.findall(r'\b(?:test|formalTest)\s*\(\s*(["\'`])(.*?)\1', text)
        for _, title in cases:
            variants = ['mouse', 'touch'] if '${input}' in title else ['']
            for variant in variants:
                name = title.replace('${input}', variant)
                relative = path.relative_to(ROOT).as_posix()
                rows.append(dict(id=relative + ':' + name, area=path.stem.split('.')[0],
                                 source=relative, cases=[name],
                                 sha256=hashlib.sha256(path.read_bytes()).hexdigest(),
                                 native='', status='pending', evidence='未執行本輪來源基準'))
    path = ROOT / 'src/ops/world/lords.test.ts'
    for _, title in re.findall(r'\btest\s*\(\s*(["\'`])(.*?)\1', path.read_text(encoding='utf-8')):
        if title.startswith('UI：presence'):
            relative = path.relative_to(ROOT).as_posix()
            rows.append(dict(id=relative + ':' + title, area='battle', source=relative, cases=[title],
                             sha256=hashlib.sha256(path.read_bytes()).hexdigest(), native='', status='pending',
                             evidence='外部領域中的有效UI案例；來源基準待battle owner提供'))
    return rows


def main():
    rows = collect()
    if DEST.exists():
        table = load(str(DEST))
        previous = {row['id']: row for row in table.rows}
        for row in rows:
            for key in ['native', 'status', 'evidence']:
                row[key] = previous.get(row['id'], {}).get(key, row[key])
        table.rows[:] = rows
        table.save()
    else:
        DEST.write_text(json.dumps(dict(contract='wf-table/1', source='REPORT.md',
                                      extracted='2026-12-08',
                                      columns=list(rows[0]), rows=[]), ensure_ascii=False, indent=2), encoding='utf-8')
        table = load(str(DEST))
        for row in rows:
            table.add(row)
        table.save()
    print(json.dumps(dict(ui_files=sum(row['id'].endswith('.test.ts') for row in rows),
                          e2e_cases=sum(row['id'].startswith('e2e/') for row in rows),
                          external_cases=sum(row['id'].startswith('src/ops/') for row in rows)), ensure_ascii=False))


if __name__ == '__main__':
    main()
