import assert from 'node:assert/strict';
import { writeFileSync } from 'node:fs';
import { encode_oracle_value, VALUE_CODEC_VERSION } from '../../value_codec.mjs';

console.log('CODEC begin');

const shared = { id: 'shared', value: undefined };
const finite = { minimum: Number.MIN_VALUE, lowNormal: 2.2250738585072014e-308, fraction: 0.25, roll: 60.711465240456164, unsafe: Number.MAX_SAFE_INTEGER + 1 };
const input = { own: undefined, nil: null, minusZero: -0, numbers: [NaN, Infinity, -Infinity, undefined], finite, left: shared, right: shared };
const encoded = encode_oracle_value(input);
console.log('CODEC positive encoded');
assert.deepEqual(encoded.own, { $opsValue: 'undefined' });
assert.deepEqual(encoded.right, { $opsValue: 'reference', path: '/left' });
assert.equal(encoded.nil, null);
for (const key of Object.keys(finite)) assert.equal(encoded.finite[key].$opsValue, 'binary64', `finite ${key} uses bits`);
const cycle = {}; cycle.self = cycle;
const sparse = Array(1);
const extraArray = [1]; extraArray.extra = 1;
const hidden = {}; Object.defineProperty(hidden, 'hidden', { value: 1 });
const accessor = {}; Object.defineProperty(accessor, 'getter', { enumerable: true, get() { throw new Error('getter must not run'); } });
const symbolKey = { [Symbol('key')]: 1 };
const rejected = [[cycle, 'cycle'], [sparse, 'sparse'], [extraArray, 'array-extra'], [hidden, 'hidden'], [accessor, 'accessor'], [symbolKey, 'symbol-key'], [() => 1, 'function'], [Symbol('value'), 'symbol'], [1n, 'bigint'], [new Date(0), 'date'], [new Map(), 'map'], [Object.create({ inherited: true }), 'nonplain'], [{ $opsValue: 'undefined' }, 'collision'], ['a\u0000b', 'nul'], ['\ud800', 'surrogate']];
let deep = {};
for (let i = 0; i < 129; i++) deep = { child: deep };
rejected.push([deep, 'depth']);
for (const [value, label] of rejected) {
  console.log('CODEC reject', label);
  assert.throws(() => encode_oracle_value(value));
}
let ownUndefinedInitial;
if (process.argv.includes('--audit-initial')) {
  console.log('CODEC audit imports begin');
  const { loadWorldDirs } = await import('../../../../../src/ops/content/load.ts');
  const { newCampaign } = await import('../../../../../src/ops/content/start.ts');
  console.log('CODEC audit imports end; load begin');
  const loaded = loadWorldDirs(['content/base']);
  if (loaded.errors.length) throw new Error(JSON.stringify(loaded.errors));
  console.log('CODEC audit load end; new campaign begin');
  const initial = newCampaign(loaded.db, loaded.world, 'start/default', 7);
  console.log('CODEC audit campaign end');
  ownUndefinedInitial = 0; const seen = new Set();
  function audit(value) {
    if (!value || typeof value !== 'object' || seen.has(value)) return;
    seen.add(value);
    for (const key of Object.keys(value)) { if (value[key] === undefined) ownUndefinedInitial++; else audit(value[key]); }
  }
  audit(initial);
}
const finiteBits = Object.fromEntries(Object.entries(finite).map(([key, value]) => { const bytes = Buffer.alloc(8); bytes.writeDoubleLE(value); return [key, bytes.toString('hex')]; }));
const decimalTexts = Object.fromEntries(Object.entries(finite).map(([key, value]) => [key, JSON.stringify(value)]));
const data = JSON.stringify({ codec: VALUE_CODEC_VERSION, encoded, finiteBits, decimalTexts, rejected: rejected.map(([, name]) => name), ownUndefinedInitial });
if (Buffer.byteLength(data) >= 1_000_000) throw new Error('codec fixture exceeds 1 MB');
console.log('CODEC fixture write begin');
writeFileSync('tests/godot/oracles/ops/foundation/value-codec.json', data);
console.log('CODEC', VALUE_CODEC_VERSION, 'positive=1 negative=' + rejected.length, 'initialOwnUndefined=' + ownUndefinedInitial);
