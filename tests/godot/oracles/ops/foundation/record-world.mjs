import {check_ops_plan} from '../file_gate.mjs';
import { writeFileSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { canonicalJson, fnv1a64 } from '../../../../../src/core/eventlog.ts';
import { createOpsCtx } from '../../../../../src/ops/content/start.ts';
import { createWorldDB } from '../../../../../src/ops/content/worlddb.ts';
import { WORLD_KINDS } from '../../../../../src/ops/content/load.ts';
import { growPatch, removePatch } from '../../../../../src/ops/world/patches.ts';
import { rebuildBlightIndex, patchDepth } from '../../../../../src/ops/world/blight.ts';
import { cmdTrade, marketsDaily7 } from '../../../../../src/ops/world/market.ts';
import { refreshFog, reveal, knownActors } from '../../../../../src/ops/world/fog.ts';
import { cmdSail, moveDaily3, shortestPath } from '../../../../../src/ops/world/move.ts';
import { locAt } from '../../../../../src/ops/war/loc.ts';
import { planActor, actorsDaily2c, actorsDaily3 } from '../../../../../src/ops/world/actors.ts';
import { riftsDaily2, onBattleRift } from '../../../../../src/ops/world/rifts.ts';
import { lordScripts, namedLordsDaily2, namedLordsDaily4, lordTrace } from '../../../../../src/ops/world/lords.ts';
import { encode_oracle_value, VALUE_CODEC_VERSION } from '../../value_codec.mjs';

console.log('OPS_WORLD_SOURCE fixture import begin');
const { fixture, day, addRift } = await import('../../../../../src/ops/world/test-support.ts');
console.log('OPS_WORLD_SOURCE fixture import complete', VALUE_CODEC_VERSION);
if (VALUE_CODEC_VERSION !== 'ops-oracle-value/2') throw new Error('world traces require shared codec v2');
const outputs = new Map();

function record(name, state, queries = {}) {
  const sourceHash = createHash('sha256').update(readFileSync(`src/ops/world/${name === 'patches' ? 'patches' : name === 'actors' ? 'actors' : name === 'rifts' ? 'rifts' : name === 'lords' ? 'lords' : name}.ts`)).digest('hex');
  const value = { state, queries };
  const data = JSON.stringify({ source: `src/ops/world/${name}.ts`, sourceHash, seed: 7, codec: VALUE_CODEC_VERSION, canonicalHash: fnv1a64(canonicalJson(value)), value: encode_oracle_value(value) });
  if (Buffer.byteLength(data) >= 1_000_000) throw new Error(`${name} oracle exceeds 1 MB`);
  const output = `tests/godot/oracles/ops/foundation/world-${name}-7.json`;
  outputs.set(output, data); console.log('OPS_WORLD_SOURCE recorded', name, Buffer.byteLength(data));
}

{
  console.log('OPS_WORLD_SOURCE begin', 'patches');
  const { s, ctx } = fixture(); const r = addRift(s, ctx, { phase: 'anchored' });
  for (let i = 0; i < 3; i++) growPatch(s, ctx, r);
  day(s, ctx, 56); const depth = r.patches.map(id => patchDepth(s, ctx, s.patches[id]));
  removePatch(s, ctx, r.patches.at(-1)); rebuildBlightIndex(s);
  record('patches', s, { depth });
}
{
  console.log('OPS_WORLD_SOURCE begin', 'market');
  const { s, ctx } = fixture();
  const buy = cmdTrade(s, ctx, { v: 'trade', market: 'market/dhaka', buy: ['stock:fuel'] });
  const sell = cmdTrade(s, ctx, { v: 'trade', market: 'market/dhaka', sell: ['stock:fuel'] });
  day(s, ctx, 6); marketsDaily7(s, ctx); record('market', s, { buy, sell });
}
{
  console.log('OPS_WORLD_SOURCE begin', 'fog');
  const { s, ctx } = fixture(); const near = structuredClone(s.ship.pos); const far = structuredClone(near); far.cell = { x: 20, y: 20 };
  s.actors.seen = { id: 'seen', kind: 'patrol', faction: 'base:faction/migrant-crew', pos: near, mp: 60, goal: { type: 'idle' }, str: 10, stance: 'neutral', born: 0, flags: [] };
  s.actors.hidden = { ...structuredClone(s.actors.seen), id: 'hidden', pos: far };
  refreshFog(s, ctx); s.actors.seen.pos = far; reveal(s, ctx, { cell: far, radius: 0, days: 1 });
  day(s, ctx, 1); record('fog', s, { known: knownActors(s) });
}
{
  console.log('OPS_WORLD_SOURCE begin', 'actors');
  const { s, ctx } = fixture(); const first = Object.keys(s.actors).sort()[0];
  const planned = planActor(s.actors[first], s, ctx, structuredClone(s.actorRng));
  day(s, ctx, 1); actorsDaily2c(s, ctx); actorsDaily3(s, ctx); record('actors', s, { first, planned });
}
{
  console.log('OPS_WORLD_SOURCE begin', 'rifts');
  const { s, ctx } = fixture(); const r = addRift(s, ctx);
  day(s, ctx, 4); riftsDaily2(s, ctx); day(s, ctx, 14); riftsDaily2(s, ctx);
  onBattleRift(s, ctx, r.id, 'anchor-killed'); onBattleRift(s, ctx, r.id, 'defended');
  day(s, ctx, 28); onBattleRift(s, ctx, r.id, 'defended'); day(s, ctx, 56); riftsDaily2(s, ctx);
  record('rifts', s);
}
{
  console.log('OPS_WORLD_SOURCE begin', 'lords');
  const { s, ctx } = fixture(); const script = lordScripts(ctx)[0]; const lord = s.namedLords[script.lord];
  day(s, ctx, lord.northwardDay); namedLordsDaily2(s, ctx); namedLordsDaily4(s, ctx); record('lords', s, { trace: lordTrace(s, ctx) });
}
{
  console.log('OPS_WORLD_SOURCE begin', 'move');
  const base = fixture(); const tables = Object.fromEntries(WORLD_KINDS.map(k => [k, Object.fromEntries(base.ctx.world.all(k).map(d => [d.id, structuredClone(d)]))]));
  for (const id of ['base:map/test-move', 'base:map/test-other']) tables.map[id] = { id, name: id, width: 60, height: 20, cellKm: 40, fog: 'charted', riftRate: 0, legend: { '.': 'base:wterrain/plain', X: 'base:wterrain/test-wall' }, base: { rows: Array.from({ length: 20 }, (_, y) => y === 2 ? '.20X.39' : '.60') } };
  tables.wterrain['base:wterrain/test-wall'] = { id: 'base:wterrain/test-wall', name: 'wall', glyph: 'X', airCost: null, groundCost: null, sight: 0, encounter: 0, riftAffinity: 0, battlePool: [], flavor: '' };
  const rules = tables.action['base:action/ops-world'].rules; rules.grid.mpMods = { damaged: 1, spring: 1, neap: 1 }; rules.grid.blightEncounter = { shallow: 0, deep: 0, core: 0 }; rules.pressure.poissonScale = 0;
  for (const [id, map, x] of [['base:place/test-port', 'base:map/test-move', 2], ['base:place/test-exit', 'base:map/test-other', 2], ['base:place/test-blight', 'base:map/test-move', 4]]) tables.place[id] = { id, map, at: { x, y: 2 }, name: id, kind: 'port', services: [], tags: [] };
  tables.lane['base:lane/test-cross'] = { id: 'base:lane/test-cross', a: 'base:place/test-port', b: 'base:place/test-exit', kind: 'orbital', days: 3, departDays: [7, 21], fare: 10, carriesShip: false, hazards: [], tags: [] };
  const s = base.s, ctx = createOpsCtx(s, base.ctx.db, createWorldDB(base.ctx.world.packs, tables));
  for (const id of ['base:place/test-port', 'base:place/test-exit', 'base:place/test-blight']) s.places[id] = { def: id, wreckage: [], flags: [] };
  for (const id of ['base:map/test-move', 'base:map/test-other']) s.maps[id] = { blight: {}, known: {} };
  s.ship.pos = locAt(ctx, 'base:map/test-move', { x: 1, y: 2 }); s.clock.phase = 'ordinary';
  const target = locAt(ctx, s.ship.pos.map, { x: 28, y: 14 }); const path = shortestPath(s, ctx, s.ship.pos, target);
  const command = cmdSail(s, ctx, { v: 'sail', to: target.cell }); let days = 0;
  while (s.ship.path && days < 50) { moveDaily3(s, ctx); days++; }
  record('move', s, { path, command, days });
}

// 全部七片完成後，先檢查本線容量，再寫入；不產生半份超預算的 trace。
function treeBytes(directory) {
  return readdirSync(directory, { withFileTypes: true }).reduce((sum, entry) => {
    const path = `${directory}/${entry.name}`;
    return sum + (entry.isDirectory() ? treeBytes(path) : statSync(path).size);
  }, 0);
}
const reportDir = 'wf/workflows/dispatch/handoffs/godot-ops-world-regression';
let total = treeBytes('tests/godot/ops/world') + treeBytes(reportDir) + statSync(import.meta.filename).size;
for (const data of outputs.values()) total += Buffer.byteLength(data);
if (outputs.size !== 7) throw new Error('world trace must contain all seven domains');
if (total > 2_000_000) throw new Error(`world scope exceeds 2 MB: ${total}`);
check_ops_plan(outputs);
for (const [path, data] of outputs) { writeFileSync(path, data); console.log(path, Buffer.byteLength(data)); }
console.log('OPS_WORLD_SOURCE complete', { traces: outputs.size, scopeBytes: total });
