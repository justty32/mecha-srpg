// Small source-only supplement; schedule this before the services native runner.
import { readFileSync, writeFileSync, readdirSync, statSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { createHash } from 'node:crypto';
import { encode_oracle_value, VALUE_CODEC_VERSION } from '../../value_codec.mjs';
import assert from 'node:assert/strict';

const sourcePath = 'src/ops/war/rnd.ts', source = readFileSync(sourcePath, 'utf8');
const start = source.indexOf('function modelParameter(');
const end = source.indexOf('\nexport function onOperationSuccess(', start);
assert(start >= 0 && end > start, 'exact source modelParameter boundary');
const original = Function(stripTypeScriptTypes(source.slice(start, end), {mode: 'strip'})+'; return modelParameter;')();
const cases = [
  ['fallback', [], .3], ['hex', ['rate:0x0'], 0], ['binary', ['rate:0b1'], 1], ['octal', ['rate:0o1'], 1],
  ['Unicode fraction', ['rate:\u00a0\ufeff.25\u3000'], .25], ['BOM empty', ['rate:\ufeff'], 0],
  ['empty', ['rate:'], 0], ['invalid', ['rate:abc'], .3], ['invalid radix', ['rate:0x'], .3],
  ['signed radix invalid', ['rate:+0x1'], .3], ['Infinity fallback', ['rate:Infinity'], .3],
  ['high clamp', ['rate:2'], 1], ['low clamp', ['rate:-1'], 0], ['first tag', ['rate:.2','rate:.8'], .2]
];
const vectors = cases.map(([name, tags, expected]) => {
  const value = original({tags}, 'rate', .3);
  assert.equal(value, expected, name);
  return {name, tags, key:'rate', fallback:.3, value};
});
const output = 'tests/godot/oracles/ops/services/model_parameter.json';
const bytes = Buffer.from(JSON.stringify(encode_oracle_value({codecVersion:VALUE_CODEC_VERSION, source:sourcePath, sourceSha:createHash('sha256').update(source).digest('hex'), vectors}), null, 2)+'\n');
assert(bytes.length < 1000000, 'one source supplement below 1 MB');
const roots = ['game/ops/crew','game/ops/contracts','game/ops/war','tests/godot/ops/crew','tests/godot/ops/contracts','tests/godot/ops/war','tests/godot/oracles/ops/services','wf/workflows/dispatch/handoffs/godot-ops-services'];
function files(dir) { return readdirSync(dir, {withFileTypes:true}).flatMap(entry => entry.isDirectory() ? files(dir+'/'+entry.name) : [dir+'/'+entry.name]); }
const existing = roots.flatMap(files).filter(file => file !== output);
assert(existing.length+1 <= 100 && existing.reduce((sum,file) => sum+statSync(file).size, bytes.length) <= 6000000, 'services product plus oracle capacity gate');
writeFileSync(output, bytes);
console.log('RESULT model_parameter source vectors='+vectors.length+' bytes='+bytes.length);
