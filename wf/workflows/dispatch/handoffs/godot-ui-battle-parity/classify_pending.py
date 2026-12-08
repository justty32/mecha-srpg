"""Freeze-safe planning only: no test/product/oracle writes or workloads."""
from pathlib import Path
import sys
from collections import Counter

ROOT = Path(__file__).resolve().parents[5]
sys.path.insert(0, str(ROOT / 'wf/tools'))
from tabledb import load
from tabledb_table import Table

folder = Path(__file__).parent
coverage = load(str(folder / 'coverage.json'))
snapshot = folder / 'pending-plan.json'
if snapshot.exists():
    original_ids = [row['id'] for row in load(str(snapshot)).rows]
    by_id = {row['id']: row for row in coverage.rows}
    pending = [by_id[case_id] for case_id in original_ids]
else:
    pending = [row for row in coverage.rows if row['status'] == 'pending']
assert len(pending) == 77
groups = [
    ('scene-input', list(range(0, 5)) + list(range(16, 22)) + [47], 2,
     'page.gd / scene.gd：真 Button、InputEvent、focus、確認取消；async 必須自然 settle'),
    ('grid-platform', [5, 9, 10, 14, 15, 20, 22, 23, 24, 25, 27, 28, 45, 46, 49], 3,
     'shared/grid.gd / grid.gd：單 Control；原 DOM 節點重用改驗可視資料、dirty 與固定 Node 數，保絕對座標與手勢原斷言'),
    ('full-replay', [6, 8, 51, 54, 67, 68], 6,
     '原 scenario/seed/rounds 與逐命令/hash；小圖只作首差，不能替代原完整 setup'),
    ('scenario-settings', [3, 7], 4,
     'page.gd / display_settings.gd：正式選單、載入事件、重建後設定保留'),
    ('presence', [11, 35, 72], 4,
     'units.gd / targeting.gd：公開不可選、迎戰確認、auto 不迎戰、捕獲後光環清除'),
    ('shortcuts', [12, 13], 4,
     'shortcuts.gd / page.gd；跨 ops 案與父協作，不能用 battle catalog 代替營運 prompt guard'),
    ('render-controls', list(range(26, 45)), 4,
     'details.gd / page.gd / grid draw：真 Control 文字、狀態、提示；純 VM 不代替呈現契約'),
    ('presentation-feedback', [48] + list(range(55, 65)), 3,
     'presentation.gd / effects.gd / controller.gd：逐 command 回饋、epoch、focus、idle move、自動待機'),
    ('parts-descriptions', [50, 52, 65, 66, 69, 70, 71, 73, 74], 2,
     'parts.gd / descriptions.gd 已有部分原斷言，仍須完整映射、跑真 case；不能只因已寫推綠'),
    ('mission-privacy', [53, 75, 76], 2,
     'mission.gd / map_view.gd：觀戰 slot、無 runtime、跨 owner 護送與能力未知'),
]
# More specific groups override broad render/scene buckets.
assignments = {}
for name, indices, priority, note in groups:
    for index in indices:
        assignments[index] = (name, priority, note)
assert set(assignments) == set(range(77))
risks = {
    7: '正式選單立即載入與選項集合尚需和原 source 事件對照。',
    23: '原 touch cancel 分支；shared/grid 未見 canceled 專用分支，需真 InputEvent 首差。',
    31: 'presentation log kind 目前沿事件 type；原 lowercase kind 契約需忠實斷言。',
    34: '士氣/移動定位/中文層級等原卡片欄位須逐項實控件核對。',
    35: '捕獲後 aura 清除條件尚待真 source case。',
    40: '操作者獨立摘要、預設收合人物池與原因尚未證明。',
    46: 'shared/grid Ctrl-wheel 分支未見；需真 InputEvent 首差，不能改成普通 wheel。',
    59: 'Hit/Miss 浮字 tone、中文部位前綴與同部位傷害聚合待真首差。',
    69: '特殊池中文 fallback 分散於 units/Text，須以 owner 宣告/未宣告正反證明。',
    70: 'map cell travelNote 未見；靜態地形成本原斷言疑缺。',
    72: 'units auraNote 目前由定義生成，捕獲後停止呈現待驗。',
}
written = {0, 2, 5, 9, 10, 16, 17, 18, 19, 20, 21, 22, 23, 24, 45, 46, 47, 50, 52, 65, 69, 70, 71}
platform = {14, 15, 25, 27, 28, 48, 49}
table = Table(str(folder / 'pending-plan.json'),
              ['id', 'source', 'line', 'case', 'classification', 'group', 'priority',
               'implementation_review', 'remaining_gate', 'assertion_count'],
              meta={'contract': 'wf-table/1', 'source': 'REPORT.md', 'extracted': '2026-12-08',
                    'note': 'Freeze-time pending77 snapshot, not current coverage status. See coverage.json for latest state.'})
for index, row in enumerate(pending):
    group, priority, note = assignments[index]
    category = ('static-risk-needs-first-difference' if index in risks else
                'platform-adaptation-needs-faithful-assertions' if index in platform else
                'written-unmapped-not-run' if index in written else
                'implemented-path-needs-faithful-assertions')
    table.add({'id': row['id'], 'source': row['source'], 'line': row['line'], 'case': row['case'],
               'classification': category, 'group': group, 'priority': priority,
               'implementation_review': risks.get(index, note),
               'remaining_gate': '保留全部 original_assertions；補 setup/真操作/平台對應後單組授槽。靜態審讀不等於綠或已證產品缺失。',
               'assertion_count': len(row['original_assertions'])})
table.save()
sys.stdout.reconfigure(encoding='utf-8')
print(dict(Counter(row['classification'] for row in table.rows)))
print(dict(Counter(row['group'] for row in table.rows)))
