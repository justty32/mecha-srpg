import assert from 'node:assert/strict';
import { writeFileSync, readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { actorCost, planActor } from '../../../../../src/ops/world/actors.ts';
import { createWorldDB } from '../../../../../src/ops/content/worlddb.ts';
import { createRng } from '../../../../../src/core/rng.ts';
import { encode_oracle_value, VALUE_CODEC_VERSION } from '../../value_codec.mjs';

console.log('ACTOR_CACHE begin');
const mapId = 'probe:map/cache', actorId = 'probe:actor/caravan';
const location = (x, y) => ({ map: mapId, region: '', cell: { x, y } });
const tables = {
  map: { [mapId]: { id: mapId, name: 'cache', width: 4, height: 3, cellKm: 40, fog: 'charted', riftRate: 0,
    legend: { '.': 'probe:wterrain/plain' }, base: { rows: ['.4', '.4', '.4'] } } },
  wterrain: { 'probe:wterrain/plain': { id: 'probe:wterrain/plain', name: 'plain', glyph: '.', airCost: 10, groundCost: 10,
    sight: 0, encounter: 0, riftAffinity: 1, battlePool: [], flavor: '' } },
  calendar: { 'probe:calendar/tide': { id: 'probe:calendar/tide', daysPerMonth: 28, spring: [1, 15], neap: [7, 21] } },
  action: { 'probe:action/ops-world': { id: 'probe:action/ops-world', effects: [], rules: {
    nodes: { deepMonths: 2 }, grid: { contact: { air: 2, ground: 1 }, blightCost: { shallow: 14, deep: 20, core: 30 } } } } },
  actor: { [actorId]: { id: actorId, kind: 'caravan', layer: 'ground', contact: 1,
    behavior: { maxIdleDays: 100, wanderRadius: 4, stopDays: 2 } } },
};
const world = createWorldDB([{ id: 'probe', version: '1', depends: [] }], tables), ctx = { world, db: null };
function state() {
  return { calendar: 'probe:calendar/tide', clock: { day: 0, dom: 1 }, patches: {}, maps: { [mapId]: { known: {}, blight: {} } },
    rifts: {}, places: {}, factions: {}, actors: {}, contracts: {}, log: [], ship: { pos: location(0, 2), drifting: true } };
}
function patch(s, sinceDay) {
  s.patches.p = { id: 'p', rift: 'r', map: mapId, cells: [{ x: 1, y: 0 }], sinceDay };
  s.maps[mapId].blight['1,0'] = { patch: 'p', rift: 'r' };
}
const actor = { id: 'a', def: actorId, kind: 'caravan', faction: 'same', pos: location(0, 0), layer: 'ground', contact: 1,
  mp: 60, str: 10, stance: 'neutral', born: 0, flags: [], home: location(0, 0), destination: location(3, 0),
  goal: { type: 'trade', target: location(3, 0) } };
const sample = (s) => actorCost(s, ctx, actor)({ x: 1, y: 0 }, 10);
const rows = [];
const observe = (label, value) => { rows.push({ label, value }); console.log('ACTOR_CACHE', label, value); return value; };

const a = state(), b = state(); patch(a, 0); patch(b, -1000);
observe('a-shallow-first', sample(a));
observe('b-deep-first', sample(b));
const retainedA = actorCost(a, ctx, actor);
a.patches.p.sinceDay = -1000;
observe('a-same-day-same-count-mutation-stale', sample(a));
observe('b-alternate-keeps-own-cache', sample(b));
observe('a-revisit-after-b-still-stale', sample(a));
a.clock.day = 1;
observe('a-day-change-refreshes', sample(a));
observe('old-cost-closure-retains-snapshot', retainedA({ x: 1, y: 0 }, 10));
a.patches.p.sinceDay = 1;
observe('a-same-day-shallow-mutation-still-deep', sample(a));
a.patches.unindexed = { id: 'unindexed' };
observe('a-count-change-refreshes', sample(a));
b.patches.p.sinceDay = 0;
observe('b-same-day-count-still-deep', sample(b));
b.clock.day = 1;
observe('b-day-change-refreshes', sample(b));
assert.deepEqual(rows.map(r => r.value), [14, undefined, 14, undefined, 14, undefined, 14, undefined, 14, undefined, 14]);

const routeState = state(); routeState.actors.a = actor;
const plan = () => planActor(actor, routeState, ctx, createRng(7));
const first = plan(), baseline = structuredClone(first.path);
first.path[0].x = 99; first.path.push({ x: 99, y: 99 });
const again = plan();
observe('path-returned-copy-isolated', { path: again.path, baseline, arrayDistinct: first.path !== again.path, firstCellDistinct: first.path[0] !== again.path[0] });
assert.deepEqual(again.path, baseline);
patch(routeState, -1000);
observe('route-same-day-patch-count-change-keeps-cached-path', plan().path);
assert.deepEqual(plan().path, baseline);
routeState.clock.day = 1;
const refreshed = plan().path;
observe('route-day-change-recomputes-around-deep', refreshed);
assert(!refreshed.some(c => c.x === 1 && c.y === 0));
assert.notDeepEqual(refreshed, baseline);

const sourceHash = createHash('sha256').update(readFileSync('src/ops/world/actors.ts')).digest('hex');
const data = JSON.stringify({ source: 'src/ops/world/actors.ts', sourceHash, codec: VALUE_CODEC_VERSION,
  fixture: encode_oracle_value({ packs: world.packs, tables, actor }), rows: encode_oracle_value(rows) });
if (Buffer.byteLength(data) >= 1_000_000) throw new Error('actor cache probe exceeds 1 MB');
writeFileSync('tests/godot/oracles/ops/foundation/actor-cache.json', data);
console.log('ACTOR_CACHE done bytes=' + Buffer.byteLength(data));
