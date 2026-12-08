import { writeFileSync, mkdirSync, readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { canonicalJson, fnv1a64 } from '../../../../../src/core/eventlog.ts';
import { encode_oracle_value, VALUE_CODEC_VERSION } from '../../value_codec.mjs';

console.log('INITIAL imports begin');
const { loadWorldDirs } = await import('../../../../../src/ops/content/load.ts');
const { newCampaign } = await import('../../../../../src/ops/content/start.ts');
console.log('INITIAL imports end; load begin');
const loaded = loadWorldDirs(['content/base']);
if (loaded.errors.length) throw new Error(JSON.stringify(loaded.errors));
console.log('INITIAL load end; campaign begin');
const state = newCampaign(loaded.db, loaded.world, 'start/default', 7);
console.log('INITIAL campaign end; codec begin');
const output = 'tests/godot/oracles/ops/foundation/initial-7.json';
mkdirSync('tests/godot/oracles/ops/foundation', { recursive: true });
const sourceHash = createHash('sha256').update(readFileSync('src/ops/content/start.ts')).digest('hex');
const canonicalHash = fnv1a64(canonicalJson(state));
const audit = { ownUndefined: 0, aliases: 0, negativeZero: 0, nonfinite: 0 };
const seen = new Set();
function inspect(value) {
  if (value === undefined) { audit.ownUndefined++; return; }
  if (typeof value === 'number') { if (Object.is(value, -0)) audit.negativeZero++; if (!Number.isFinite(value)) audit.nonfinite++; return; }
  if (!value || typeof value !== 'object') return;
  if (seen.has(value)) { audit.aliases++; return; }
  seen.add(value);
  for (const key of Object.keys(value)) inspect(value[key]);
}
inspect(state);
const data = JSON.stringify({ source: 'src/ops/content/start.ts newCampaign', sourceHash, canonicalHash, codecVersion: VALUE_CODEC_VERSION, audit, start: 'start/default', seed: 7, state: encode_oracle_value(state) });
if (Buffer.byteLength(data) >= 1_000_000) throw new Error('initial oracle exceeds 1 MB; split by domain before recording');
writeFileSync(output, data);
console.log(output, 'bytes=' + Buffer.byteLength(data), 'hash=' + canonicalHash, audit);
