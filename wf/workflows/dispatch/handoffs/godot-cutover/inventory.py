"""Read-only tracked-file inventory; writes only this handoff's tabledb reports."""
import collections
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[5]
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT / 'wf/tools'))
from tabledb import Table, load


def command(*args):
    return subprocess.check_output(args, cwd=ROOT).decode('utf-8').strip()


def save(name, columns, rows, **meta):
    table = Table(str(HERE / name), columns, meta={
        'contract': 'wf-table/1', 'source': 'REPORT.md', 'extracted': '2026-12-08',
        **meta})
    for row in rows:
        table.add(row)
    table.save()


def classification(path):
    if path.startswith('art/'):
        return '歷史獨立art保留', '獨立試作，不進遊戲包；不承諾其 Node 工具已遷移', ''
    if path.startswith('scripts/godot/') or path in (
            'project.godot', '.mcp.json', '.codex/config.toml', 'scripts/heavy-lock.sh',
            'wf/tools/content_accept.sh'):
        return '原生必要不可刪', '原生設定／工具或歷史對照負載排程；設定切換另由root執行', ''
    exact = {
        'src/sim/probe-baselines.json': 'game/sim/probe_baselines.json',
        'src/ui-adapter/ops/vm/keymap-ui.json': 'assets/ui/ops-keymap.json',
        'src/ui-adapter/vm/keymap.json': 'assets/ui/battle-keymap.json',
        'src/ui-adapter/vm/wiki/keymap-wiki.json': 'assets/ui/wiki-keymap.json',
    }
    if path in exact:
        return '仍有資料需要保留或遷移', '原樣轉入正式原生資料；舊來源待完整gate與刪除批准', exact[path]
    mappings = {
        'src/ops/world/fixtures/grid40/': 'tests/godot/ops/fixtures/grid40/',
        'src/ops/content/worldgen/': 'tests/godot/ops/fixtures/worldgen/',
        'test/ai/fixtures/': 'tests/godot/fixtures/ai/',
        'test/scenarios/': 'tests/godot/fixtures/scenarios/',
        'test/golden/': 'tests/godot/fixtures/golden/',
    }
    for prefix, target in mappings.items():
        if path.startswith(prefix) and not path.endswith(('.ts', '.md')):
            return '仍有資料需要保留或遷移', '原生測試資料；逐檔同SHA且消費端改線後才可退役原位置', target + path[len(prefix):]
    if path.endswith(('.json', '.hash', '.jsonl')) and path.startswith(('src/', 'test/')):
        return '仍有資料需要保留或遷移', '既有fixture／keymap／kind／golden／探針資料；不能因在舊目錄就刪', ''
    return '移植後可刪', '僅為退役候選；待完整行為gate、歷史再生方案、引用清理及使用者刪除批准', ''


def main():
    head = command('git', 'rev-parse', 'HEAD')
    scopes = ['src', 'test', 'e2e', 'art', 'scripts', 'package.json', 'package-lock.json',
              'tsconfig.json', 'tsconfig.ui.json', 'vite.config.ts', 'playwright.config.ts',
              'index.html', '.nvmrc', '.mcp.json', '.codex/config.toml', 'project.godot',
              'content/lore/check.ts', 'wf/tools/content_accept.sh']
    paths = command('git', 'ls-files', '-z', '--', *scopes).split('\0')
    rows = []
    changed = set(command('git', 'diff', '--name-only', 'HEAD', '--', *scopes).splitlines())
    provenance = load(str(HERE.parent / 'godot-ops/golden-provenance.json'))
    golden = {row['source_path']: row for row in provenance.rows}
    for name in sorted(p for p in paths if p):
        path = ROOT / name
        if not path.is_file():
            raise ValueError('Tracked source missing: ' + name)
        data = path.read_bytes()
        category, reason, destination = classification(name)
        copied = ROOT / destination if destination else None
        same = bool(copied and copied.is_file() and copied.read_bytes() == data)
        proof = ''
        if name in golden:
            record = golden[name]
            subtree = json.loads((ROOT / record['destination_path']).read_text(encoding='utf-8'))
            for key in record['destination_pointer'].strip('/').split('/'):
                subtree = subtree[key]
            if json.loads(data) != subtree or hashlib.sha256(data).hexdigest() != record['source_sha256']:
                raise ValueError('Golden provenance mismatch: ' + name)
            destination = record['destination_path'] + '#' + record['destination_pointer']
            proof = 'JSON語義逐欄相等；' + record['normalized_json_sha256']
            reason = '原資料已保存到原生oracle子樹；不是原檔bytes複製，七golden仍待行為驗證'
        rows.append({'file': name, 'tracked': True, 'working_tree_changed': name in changed,
                     'bytes': len(data),
                     'sha256': hashlib.sha256(data).hexdigest(), 'category': category,
                     'reason': reason, 'destination': destination,
                     'copy_verified': same, 'semantic_proof': proof})
    save('retirement.json', list(rows[0]), rows, frozen_head=head,
         exclusion='content/, schemas/, game/, scenes/, assets/, tests/godot/, wf/ and user dirty files are not deletion candidates; ignored node_modules/dist/cache/exe untouched',
         authorization='No deletion authorized or performed. Categories are conditional review proposals.')
    pattern = r'(?:src/|test/|e2e/|package(?:-lock)?\.json|node:[a-z_]+|\bnpm\b)'
    args = ['rg', '-n', '--no-heading', '--max-columns', '260', '--max-columns-preview',
            pattern, 'game', 'tests/godot', 'scripts/godot', '.github/workflows',
            'wf/tools/content_accept.sh', 'content/lore/check.ts',
            'wf/tools/content_accept_native.py', 'wf/tools/content_accept_runtime.py',
            '--glob', '*.gd', '--glob', '*.py', '--glob', '*.mjs', '--glob', '*.yml',
            '--glob', '*.sh', '--glob', '*.ts']
    result = subprocess.run(args, cwd=ROOT, stdout=subprocess.PIPE, check=False)
    if result.returncode not in (0, 1):
        raise ValueError('Reference scan failed')
    refs = []
    for text in result.stdout.decode('utf-8').splitlines():
        match = re.match(r'(.+?):(\d+):(.*)', text)
        if match:
            file, line, snippet = match.groups()
            file = file.replace('\\', '/')
            kind = '選用歷史來源工具' if file.endswith('.mjs') or 'baseline' in file or 'source_' in file or 'source-' in file else '待owner判定執行／比對／禁用規則'
            refs.append({'file': file, 'line': int(line), 'kind': kind,
                         'snippet': snippet, 'note': '字串命中需判讀；非每條都是執行期依賴'})
    save('legacy-references.json', ['file', 'line', 'kind', 'snippet', 'note'], refs,
         scope='Bounded code/CI text scan only; excludes data vectors, art, node_modules and historical wf reports')
    counts = collections.Counter(row['category'] for row in rows)
    print({'head': head, 'files': len(rows), 'bytes': sum(row['bytes'] for row in rows),
           'categories': dict(counts), 'references': len(refs),
           'report_bytes': sum(p.stat().st_size for p in HERE.iterdir() if p.is_file())})


if __name__ == '__main__':
    main()
