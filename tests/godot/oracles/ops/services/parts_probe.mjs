// Metadata assembler checks only; these are not recorded gameplay assertions.
import assert from 'node:assert/strict';
import {readFileSync,mkdirSync,mkdtempSync,writeFileSync} from 'node:fs';
import path from 'node:path';
import {createHash} from 'node:crypto';
import {VALUE_CODEC_VERSION} from '../../value_codec.mjs';
import {SOURCE_CASES,assemble_manifest} from './source_parts.mjs';
import {check_ops_plan} from '../file_gate.mjs';
import {CAPTURE_POLICY} from './capture_scope.mjs';

const root=process.cwd(),runtime=path.join(root,'.godot-tools','ops');
mkdirSync(runtime,{recursive:true});
const output=mkdtempSync(path.join(runtime,'source-parts-probe-'));
function fixture(key) {
  const source='src/ops/'+key+'.test.ts',n=SOURCE_CASES[key];
  const file=key.replaceAll('/','-')+'-probe.json.gz';
  const manifest={version:2,capturePolicy:CAPTURE_POLICY,codecVersion:VALUE_CODEC_VERSION,traceEncoding:'call-output-graph',complete:true,
    coverageComplete:false,gateChecks:5,timings:{databaseCalls:1},selectedSources:[source],
    caseCounts:[{source,actual:n,expected:n}],uncaptured:[],
    sourceHashes:{[source]:createHash('sha256').update(readFileSync(path.join(root,source))).digest('hex')},
    sourceTests:{passed:n,failed:0,tests:Array.from({length:n},(_,i)=>({source,name:'metadata probe '+i,status:'passed'}))},
    areas:{[key.split('/')[0]]:[file]},databases:{},shards:{[file]:{bytes:1,uncompressedBytes:1,records:1,sha256:createHash('sha256').update('x').digest('hex')}},
    records:1,bytes:1,maxUncompressedBytes:1};
  return {manifest,planned:new Map([[path.join(output,file),Buffer.from('x')]])};
}
let checks=0;
function rejected(edit,pattern) {
  const {manifest,planned}=fixture('crew/crew');edit(manifest,planned);
  assert.throws(()=>assemble_manifest(root,output,manifest,planned),pattern);checks++;
}
rejected(m=>m.selectedSources.push(m.selectedSources[0]),/exactly one/);
rejected(m=>m.codecVersion='obsolete',/incompatible/);
rejected(m=>m.selectedSources[0]='../../x/crew/crew.test.ts',/unknown oracle source/);
rejected(m=>m.caseCounts[0].actual--,/source count mismatch/);
rejected(m=>m.sourceHashes[m.selectedSources[0]]='bad',/stale source part/);
rejected((m,p)=>p.clear(),/missing recorded shard/);
rejected(m=>Object.values(m.shards)[0].sha256='bad',/checksum mismatch/);
let recorded=0;
for(const key of Object.keys(SOURCE_CASES)) {
  const {manifest,planned}=fixture(key),combined=assemble_manifest(root,output,manifest,planned);
  assert.equal(combined.selectedSources.length,++recorded);checks++;
  for(const [file,bytes] of planned)writeFileSync(file,bytes);
  if(key==='war/merc') {
    assert.equal(combined.coverageComplete,true);
    assert.equal(combined.sourceTests.passed,146);
    assert.equal(combined.records,9);
    assert.equal(combined.bytes,9);
    checks+=4;
  }
}
const repeat=fixture('crew/crew'),again=assemble_manifest(root,output,repeat.manifest,repeat.planned);
assert.equal(again.selectedSources.length,9);assert.equal(again.sourceTests.passed,146);checks+=2;
assert.throws(()=>check_ops_plan(new Map([['../outside','x']])),/outside owned roots/);checks++;
assert.throws(()=>check_ops_plan(new Map([['tests/godot/oracles/ops/services/oversize-probe.json',Buffer.alloc(1_000_000)]])),/single-file gate/);checks++;
assert(check_ops_plan(new Map()).nonUidFiles<=350);checks++;
console.log('RESULT services source parts metadata checks='+checks+' temporary='+path.relative(root,output));
