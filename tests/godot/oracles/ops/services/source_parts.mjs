// Metadata-only index for resumable, one-source-file oracle recording.
// Expected state remains in codec-v2 trace/database shards.
import {readFileSync,readdirSync,existsSync} from 'node:fs';
import {createHash} from 'node:crypto';
import path from 'node:path';
import {VALUE_CODEC_VERSION} from '../../value_codec.mjs';
import {CAPTURE_POLICY} from './capture_scope.mjs';

export const SOURCE_CASES = {
  'crew/crew':13,'crew/debt':6,'crew/restraint':8,'crew/cockpit-growth':6,
  'contracts/contracts':3,'contracts/board':2,'war/war':57,'war/rnd':20,'war/merc':31,
};

export function source_key(source) {
  const key=source.slice('src/ops/'.length,-'.test.ts'.length);
  if(!Object.hasOwn(SOURCE_CASES,key)||source!=='src/ops/'+key+'.test.ts')throw new Error('unknown oracle source '+source);
  return key;
}

export function assemble_manifest(root,output,current,planned) {
  if(current.capturePolicy!==CAPTURE_POLICY)throw new Error('incompatible source capture policy');
  if(current.codecVersion!==VALUE_CODEC_VERSION)throw new Error('incompatible current source codec');
  if(current.selectedSources.length!==1)throw new Error('record exactly one source file per invocation');
  const currentSource=current.selectedSources[0];
  const currentName='part-'+source_key(currentSource).replaceAll('/','-')+'.json';
  const parts=new Map([[currentName,current]]);
  if(existsSync(output))for(const name of readdirSync(output)) {
    if(/^part-[a-z-]+\.json$/.test(name)&&name!==currentName) {
      parts.set(name,JSON.parse(readFileSync(path.join(output,name),'utf8')));
    }
  }
  const result={version:2,capturePolicy:CAPTURE_POLICY,codecVersion:current.codecVersion,traceEncoding:'call-output-graph',complete:true,
    coverageComplete:false,gateChecks:0,timings:{},selectedSources:[],caseCounts:[],uncaptured:[],
    sourceHashes:{},sourceTests:{passed:0,failed:0,tests:[]},areas:{},databases:{},shards:{},
    records:0,bytes:0,maxUncompressedBytes:0};
  for(const [name,part] of [...parts].sort(([a],[b])=>a<b?-1:a>b?1:0)) {
    if(part.capturePolicy!==CAPTURE_POLICY||part.codecVersion!==current.codecVersion||part.traceEncoding!=='call-output-graph'||!part.complete)
      throw new Error('incompatible source part '+name);
    if(part.selectedSources?.length!==1||part.caseCounts?.length!==1||part.sourceTests.failed!==0)
      throw new Error('incomplete source part '+name);
    const source=part.selectedSources[0],key=source_key(source),count=part.caseCounts[0];
    if(result.selectedSources.includes(source))throw new Error('duplicate recorded source '+source);
    if(count.source!==source||count.actual!==SOURCE_CASES[key]||count.expected!==SOURCE_CASES[key]||
       part.sourceTests.passed!==SOURCE_CASES[key]||part.sourceTests.tests.length!==SOURCE_CASES[key]||
       part.sourceTests.tests.some(t=>t.source!==source||t.status!=='passed'))
      throw new Error('source count mismatch '+name);
    const hash=createHash('sha256').update(readFileSync(path.join(root,source))).digest('hex');
    if(part.sourceHashes[source]!==hash)throw new Error('stale source part '+name+'; re-record this source');
    result.selectedSources.push(source);result.caseCounts.push(count);result.sourceHashes[source]=hash;
    result.sourceTests.passed+=part.sourceTests.passed;result.sourceTests.tests.push(...part.sourceTests.tests);
    result.uncaptured.push(...part.uncaptured);result.records+=part.records;result.gateChecks+=part.gateChecks;
    for(const [key,value] of Object.entries(part.timings))result.timings[key]=(result.timings[key]??0)+value;
    for(const [area,files] of Object.entries(part.areas)) {
      result.areas[area]??=[];
      for(const file of files) {
        if(result.areas[area].includes(file))throw new Error('duplicate trace shard '+file);
        result.areas[area].push(file);
      }
    }
    for(const [key,value] of Object.entries(part.databases)) {
      if(result.databases[key]&&result.databases[key]!==value)throw new Error('database index conflict '+key);
      result.databases[key]=value;
    }
    for(const [file,metadata] of Object.entries(part.shards)) {
      if(path.basename(file)!==file)throw new Error('invalid shard basename '+file);
      if(result.shards[file]&&JSON.stringify(result.shards[file])!==JSON.stringify(metadata))
        throw new Error('shard metadata conflict '+file);
      if(!planned.has(path.join(output,file))&&!existsSync(path.join(output,file)))
        throw new Error('missing recorded shard '+file);
      const bytes=planned.get(path.join(output,file))??readFileSync(path.join(output,file));
      if(bytes.length!==metadata.bytes||createHash('sha256').update(bytes).digest('hex')!==metadata.sha256)
        throw new Error('recorded shard checksum mismatch '+file);
      result.shards[file]=metadata;
    }
  }
  for(const shard of Object.values(result.shards)) {
    result.bytes+=shard.bytes;result.maxUncompressedBytes=Math.max(result.maxUncompressedBytes,shard.uncompressedBytes);
  }
  result.coverageComplete=result.selectedSources.length===Object.keys(SOURCE_CASES).length;
  planned.set(path.join(output,currentName),Buffer.from(JSON.stringify(current,null,2)+'\n'));
  return result;
}
