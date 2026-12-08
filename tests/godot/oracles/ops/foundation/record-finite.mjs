import assert from 'node:assert/strict';
import { readFileSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { buildGridMap, stepCost, findPath } from '../../../../../src/ops/world/grid.ts';
import { reveal } from '../../../../../src/ops/world/fog.ts';
import { createWorldDB } from '../../../../../src/ops/content/worlddb.ts';
import { encode_oracle_value, VALUE_CODEC_VERSION } from '../../value_codec.mjs';

console.log('FINITE begin');
const mapId = 'probe:map/finite';
const terrain = value => ({ id: 'probe:wterrain/plain', name: 'plain', glyph: '.', airCost: value, groundCost: value,
  sight: 0, encounter: 0, riftAffinity: 1, battlePool: [], flavor: '' });
const definition = road => ({ id: mapId, name: 'finite', width: 2, height: 1, cellKm: 40, fog: 'charted', riftRate: 0,
  legend: { '.': 'probe:wterrain/plain' }, base: { rows: ['.2'] }, ...(road ? { road: [[1, 0]] } : {}) });
function snapshotMap(map) {
  return structuredClone({ id: map.id, width: map.width, height: map.height, base: [...map.base], terrains: map.terrains,
    region: [...map.region], regionKeys: map.regionKeys, road: [...map.road], dark: [...map.dark], land: map.land });
}
function outcome(fn) {
  try { return { ok: true, value: fn() }; }
  catch (error) { return { ok: false, error: error.message, type: error.name }; }
}
const rows = [];
function gridCase(label, value, { road = false, layer = 'air', callback = false, mp = 10, missingMp = false } = {}) {
  const def = definition(road), td = terrain(callback ? 10 : value), map = buildGridMap(def, [td]);
  const mover = { layer, ...(missingMp ? {} : { mp }) };
  const before = { map: snapshotMap(map), mover: structuredClone(mover) };
  const result = outcome(() => callback
    ? stepCost(map, mover, { x: 0, y: 0 }, { x: 1, y: 0 }, () => value)
    : stepCost(map, mover, { x: 0, y: 0 }, { x: 1, y: 0 }));
  const after = { map: snapshotMap(map), mover: structuredClone(mover) };
  assert.deepEqual(after, before, label + ' query must not mutate map/mover');
  rows.push({ family: callback ? 'callback' : 'terrain', label, input: { value, road, mover }, before, after, result });
  console.log('FINITE', label, result);
  return result;
}
for (const [label, value, valid] of [['integer', 1, true], ['fraction', 1.5, true], ['negative-zero', -0, true],
  ['undefined', undefined, true], ['null', null, false], ['numeric-string', '1', false], ['true', true, false],
  ['false', false, false], ['NaN', NaN, false], ['Infinity', Infinity, false], ['negative', -1, false], ['object', {}, false]]) {
  const result = gridCase('callback-' + label, value, { callback: true }); assert.equal(result.ok, valid);
  if (!valid) assert.equal(result.error, 'entry cost must be finite and nonnegative');
}
for (const [label, value, expected] of [['number', 10, 10], ['numeric-string', '1', 'error'], ['true', true, 'error'],
  ['false', false, 'error'], ['null', null, undefined], ['undefined', undefined, undefined]]) {
  const result = gridCase('air-' + label, value);
  if (expected === 'error') assert.equal(result.error, 'entry cost must be finite and nonnegative'); else assert.equal(result.value, expected);
}
for (const [label, value, expected] of [['number', 10, 5], ['numeric-string', '1', 0.5], ['true', true, 0.5], ['false', false, 0],
  ['null', null, undefined], ['undefined', undefined, 'error'], ['empty-string', '', 0], ['whitespace', ' \t\n', 0],
  ['hex', '0x10', 8], ['negative-zero-string', '-0', -0], ['malformed', '1foo', 'error'], ['Infinity', 'Infinity', 'error'], ['empty-array', [], 0],
  ['one-array', [2], 1], ['null-array', [null], 0], ['object', {}, 'error']]) {
  const result = gridCase('road-' + label, value, { road: true, layer: 'ground' });
  if (expected === 'error') assert.equal(result.error, 'entry cost must be finite and nonnegative'); else assert.equal(result.value, expected);
}
for (const [label, mp, valid] of [['integer', 10, true], ['fraction', 1.5, true], ['string', '1', false], ['true', true, false],
  ['null', null, false], ['undefined', undefined, false], ['missing', undefined, false], ['zero', 0, false], ['Infinity', Infinity, false]]) {
  const map = buildGridMap(definition(false), [terrain(10)]), mover = label === 'missing' ? { layer: 'air' } : { layer: 'air', mp };
  const before = { map: snapshotMap(map), mover: structuredClone(mover) };
  const result = outcome(() => findPath(map, { x: 0, y: 0 }, { x: 1, y: 0 }, mover));
  const after = { map: snapshotMap(map), mover: structuredClone(mover) };
  assert.deepEqual(after, before); assert.equal(result.ok, valid);
  if (!valid) assert.equal(result.error, 'mp must be positive and finite');
  rows.push({ family: 'mp', label: 'mp-' + label, input: { mover }, before, after, result });
}
const td = terrain(10), def = definition(false);
const world = createWorldDB([{ id: 'probe', version: '1', depends: [] }], {
  map: { [mapId]: def }, wterrain: { [td.id]: td }, action: { 'probe:action/ops-world': { id: 'probe:action/ops-world', effects: [],
    rules: { grid: { sight: 0, uplinkSight: 0, blightCost: { shallow: 14, deep: 20, core: 30 } }, nodes: { deepMonths: 2 } } } } });
const loc = { map: 'map/finite', region: '', cell: { x: 1, y: 0 } };
const cases = [['radius-integer', { days: 1, radius: 0, cell: loc }, true], ['radius-fraction', { days: 1, radius: 0.5, cell: loc }, true],
  ...[['string', '1'], ['true', true], ['null', null], ['undefined', undefined], ['Infinity', Infinity], ['negative', -1]]
    .map(([label, radius]) => ['radius-' + label, { days: 1, radius, cell: loc }, false]),
  ['radius-missing', { days: 1, cell: loc }, false], ['days-Infinity', { days: Infinity, radius: 0, cell: loc }, false],
  ['days-string', { days: '1', radius: 0, cell: loc }, false], ['days-missing', { radius: 0, cell: loc }, false],
  ['days-unsafe-integer-valid', { days: 9007199254740992, radius: 0, cell: loc }, true],
  ['extra-input-alias', { days: 1, radius: 0, cell: loc, alias: loc, own: undefined }, true]];
for (const [label, input, valid] of cases) {
  const state = { clock: { day: 0 }, maps: { [mapId]: { known: {}, blight: {} } }, patches: {}, rifts: {}, actors: {}, places: {}, factions: {},
    ship: { pos: { map: mapId, region: '', cell: { x: 0, y: 0 } } } };
  const before = structuredClone(state), beforeInput = structuredClone(input);
  const result = outcome(() => reveal(state, { world }, input));
  assert.deepEqual(input, beforeInput); assert.deepEqual(result, { ok: true, value: valid });
  if (!valid) assert.deepEqual(state, before, label + ' rejection must preserve state');
  rows.push({ family: 'reveal', label, input: structuredClone(input), before, after: structuredClone(state), result });
  console.log('FINITE', label, result);
}
const hashes = Object.fromEntries(['grid', 'fog'].map(name => [name, createHash('sha256').update(readFileSync(`src/ops/world/${name}.ts`)).digest('hex')]));
const data = JSON.stringify({ codec: VALUE_CODEC_VERSION, hashes, fixture: encode_oracle_value({ packs: world.packs,
  tables: { map: { [mapId]: def }, wterrain: { [td.id]: td }, action: { 'probe:action/ops-world': world.require('action', 'action/ops-world') } } }), rows: encode_oracle_value(rows) });
if (Buffer.byteLength(data) >= 1_000_000) throw new Error('finite source probe exceeds 1 MB');
writeFileSync('tests/godot/oracles/ops/foundation/finite.json', data);
console.log('FINITE done rows=' + rows.length + ' bytes=' + Buffer.byteLength(data));
