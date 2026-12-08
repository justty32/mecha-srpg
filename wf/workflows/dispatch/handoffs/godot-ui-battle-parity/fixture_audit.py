"""Record exact source setup/deltas for the nine mandatory formal reruns."""
from pathlib import Path
import sys
import hashlib

ROOT = Path(__file__).resolve().parents[5]
sys.path.insert(0, str(ROOT / 'wf/tools'))
from tabledb import load
from tabledb_table import Table

folder = Path(__file__).parent
existing = folder / 'fixture-audit.json'
if existing.exists() and 'review_status' in load(str(existing)).columns:
    raise SystemExit('Parent review attached: do not regenerate or erase review fields. Update through tabledb with explicit renewed review.')
coverage = load(str(folder / 'coverage.json'))
table = Table(str(folder / 'fixture-audit.json'),
              ['id', 'source', 'line', 'base_setup', 'source_deltas', 'native_setup',
               'native_deltas', 'isolation', 'evidence_scope', 'remaining_gate'],
              meta={'contract': 'wf-table/1', 'source': 'REPORT.md', 'extracted': '2026-12-08'})
for row in coverage.rows:
    if row['status'] != 'native-green-probe':
        continue
    case = row['native_tests'].rsplit(': ', 1)[-1]
    close = case.startswith('feedback/12')
    deltas = {
        'viewmodel/unseen-cell': 'visible=[] then visible=[enemy]; original positive badge id restored',
        'viewmodel/unknown-layers': 'visible=[]; revealed={}; first-part armor max90 hp7 knowledge',
        'feedback/12-visible-stale': 'visible enemy capture; lastSeen then invisible; all live enemy layer hp=0',
        'viewmodel/enemy-structure-privacy': 'visible+lastSeen+capture; invisible; enemy blood1/100 regen-12; all layer hp=0',
        'viewmodel/component-privacy': 'find first own installed unit; visible enemy then invisible; no equipment mutation',
        'viewmodel/structural-ratio': 'player-0 nonstructural hp0 broken; both UnknownLayers modes call super.unit against same original state and freshly map layers; second mode never reuses first transformed view, matching original.unit rebinding',
        'viewmodel/public-exits-and-command': 'fresh for explicit×noRetreat; slot exits empty; actor at three source coordinates; preview retreat',
        'viewmodel/objective-exit-matrix': 'fresh for kind×explicit×noRetreat; first own nonactor target at0,2; maxRounds null; acted excludes actor; active/retreated preview end',
        'viewmodel/faction-exits': 'fresh original map; left0,2 right=width-1,2; faction exits; noRetreat; active/retreated previews; exact source matrix',
    }[case]
    table.add({'id': row['id'], 'source': row['source'], 'line': row['line'],
               'base_setup': 'scenarioToSetup(base ContentDB, scenario/skirmish-whitegloves, 1), no opts',
               'source_deltas': 'closeSim: map20x20/plain/no exits; only player-2/enemy-0 at2,2/3,2; rounds untouched' if close else 'none before per-case source operations',
               'native_setup': 'Run.scenario_to_setup(base ContentDB, scenario/skirmish-whitegloves, 1), no opts; default Fixture deep-equals independent untouched formal SimSetup; autoAdvance=false for source closeController' if close else 'Run.scenario_to_setup(base ContentDB, scenario/skirmish-whitegloves, 1), no opts; default Fixture deep-equals independent untouched formal SimSetup; explicit autoAdvance=true matches source VM BattleSession default',
               'native_deltas': deltas,
               'isolation': 'fresh native session/controller per source testcase; exits fresh per outer matrix combination',
               'evidence_scope': 'Historical 213/0 remains small8x8/2round only. Current formal setup has no execution proof.',
               'remaining_gate': 'Parent independent source/setup/assert/loop review pending; selected-enemy native context now uses snapshot.selected/cells and restores selected, no fake click. Then explicit information exits120 sole slot. No source Node setup fingerprint executed yet.'})
table.meta['code_sha256'] = {name: hashlib.sha256((ROOT / name).read_bytes()).hexdigest() for name in [
    'src/ui-adapter/vm/viewmodel.test.ts', 'src/ui-adapter/vm/feedback.test.ts',
    'tests/godot/ui/battle/parity/fixture.gd', 'tests/godot/ui/battle/parity/information.gd',
    'tests/godot/ui/battle/parity/exits.gd', 'tests/godot/ui/battle/parity/unknown_layers.gd',
    'tests/godot/ui/battle/parity/feedback.gd']}
table.meta['fingerprint_scope'] = 'File fingerprints for reviewed source/setup code; not a cross-runtime serialized SimSetup hash. Native default also asserts full SimSetup equality before session construction.'
table.meta['approved_adapters'] = ['Parent approved both UnknownLayers modes freshly rebuilding from super.unit against original state', 'Parent approved selected-enemy via Controller.selected and snapshot.selected/cells; restore selected after two source marker assertions', 'Parent approved per-call opts.autoAdvance through Controller; only eight VM source cases true, original closeController false']
table.meta['fixture_guard_scope'] = 'Extra setup/human/initial-command/hash assertions are labelled fixture guard, not source assertions. If trackKnowledge legitimately changes log, classify guard red separately; never weaken original expected values.'
table.save()
print('formal fixture audits', len(table.rows))
