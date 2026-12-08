// One-time source oracle. Product/runtime tests never execute TypeScript.
import { registerHooks, stripTypeScriptTypes } from 'node:module';
import { readFileSync, writeFileSync, mkdirSync, readdirSync, existsSync, statSync } from 'node:fs';
import { gzipSync } from 'node:zlib';
import { createHash } from 'node:crypto';
import { fileURLToPath, pathToFileURL } from 'node:url';
import path from 'node:path';
import { encode_oracle_value, VALUE_CODEC_VERSION } from '../../value_codec.mjs';
import { own_data_keys, verify_own_data_keys } from './capture_own_keys.mjs';
import { SOURCE_CASES, source_key, assemble_manifest } from './source_parts.mjs';
import { check_ops_plan } from '../file_gate.mjs';
import { CAPTURE_POLICY, capture_scope } from './capture_scope.mjs';
import {grid_candidate,capture_grid,reject_unscoped_grid_value} from './grid_capture.mjs';
import {register_context,capture_context,call_snapshot} from './context_capture.mjs';
globalThis.__registerServicesContext=register_context;

process.stderr.write('CAPTURE_GUARDS '+verify_own_data_keys()+'\n');

const root = process.cwd();
const output = path.join(root, 'tests/godot/oracles/ops/services');
const areas = process.argv.slice(2);
if(areas.length!==1||!Object.hasOwn(SOURCE_CASES,areas[0]))throw new Error('record one source per invocation: crew/crew, crew/debt, crew/restraint, crew/cockpit-growth, contracts/contracts, contracts/board, war/war, war/rnd, or war/merc');
const captureScope=capture_scope(areas[0]);
const contentKinds = ['frame','bodyplan','component','ability','effect','person','soultree','terrain','map','faction','species','monster','scenario','loot','aiprofile','curve'];
const worldKinds = ['calendar','ship','keymap','affinity','operation','treaty','lineage','model','forces','rift','encounter','faction-ops','actor','map','place','lane','regions','wterrain','contract','action','market','service','recruit','background','beasts','omen','research','job','names','event','dialogue','room','templates','start'];
const snapshots = new WeakMap();
const worldLookupTables = new WeakMap();
const blobs = new Map();
const traces = new Map();
const traceGroups = new Map();
const traceSizes = new Map();
const seenRecords = new Set();
let depth = 0;
let naturalDepth = 0;
globalThis.__servicesTest = '';
globalThis.__servicesStats = {passed:0,failed:0,tests:[]};
const sourceHashes = {};
const returnKinds = new Map();
const expectedCaseCounts=SOURCE_CASES;
const selectedSources=[];
const testsWithRecords=new Set();
const zeroApiDelegates={
 '內容檢查拒絕非機械 frame、循環依賴與死 holder':'tests/godot/ops/content/check_cases.gd',
 '內容檢查市場 filter 引用：壞引用紅、真內容綠':'tests/godot/ops/content/check_cases.gd',
};
const startedAt=performance.now();
globalThis.__servicesStartedAt=startedAt;
const traceApi=process.env.SERVICES_TRACE_API==='1';
const traceDb=process.env.SERVICES_TRACE_DB==='1';
const timings={databaseCalls:0,databaseMs:0,blobCalls:0,blobMs:0,gzipMs:0};
const nullableApis = new Set(['peekCrew','beastRules','factionId','relation','placeOwner','terminalPhase','forceUnitModel','joinOperation','offerContract','startOperation','repGate','repGateBlocked','joinRejection','placeAt','marchPath']);
function planIssue(shards,files,bytes) {
  if(Object.values(shards).some(s=>s.bytes>=1000000))return 'single-file';
  if(Object.values(shards).some(s=>s.uncompressedBytes>16000000))return 'expanded-shard';
  if(bytes>6000000)return 'total-bytes';
  if(files>150)return 'total-files';
  return null;
}
const gateCases = [
  [{a:{bytes:999999,uncompressedBytes:16000000}},150,6000000,null],
  [{a:{bytes:1000000,uncompressedBytes:1}},1,1000000,'single-file'],
  [{a:{bytes:1,uncompressedBytes:16000001}},1,1,'expanded-shard'],
  [{},1,6000001,'total-bytes'],[{},151,1,'total-files'],
];
for(const [shards,files,bytes,expected] of gateCases)if(planIssue(shards,files,bytes)!==expected)throw new Error('oracle preflight self-test failed');

function blob(data) {
  const start=performance.now();timings.blobCalls++;
  const text = JSON.stringify(encode_oracle_value(data));
  const key = createHash('sha256').update(text).digest('hex').slice(0, 20);
  if (!blobs.has(key)) {
    const gzipStart=performance.now();
    blobs.set(key, {data:gzipSync(text,{level:9}),uncompressedBytes:Buffer.byteLength(text)});
    timings.gzipMs+=performance.now()-gzipStart;
  }
  timings.blobMs+=performance.now()-start;
  if(traceDb)process.stderr.write(`BLOB_DONE key=${key} raw=${Buffer.byteLength(text)} gzip=${blobs.get(key).data.length} ms=${(performance.now()-start).toFixed(1)}\n`);
  return key;
}
function flushTrace(area) {
  const pending=traces.get(area)??[]; if(!pending.length)return;
  const raw='['+pending.join(',')+']';
  if(!traceGroups.has(area))traceGroups.set(area,[]);
  traceGroups.get(area).push({data:gzipSync(raw,{level:9}),uncompressedBytes:Buffer.byteLength(raw),count:pending.length});
  traces.set(area,[]);traceSizes.set(area,2);
}
function recordTrace(area,record) {
  testsWithRecords.add(record.test);
  const raw=JSON.stringify(encode_oracle_value(record)), hash=createHash('sha256').update(raw).digest('hex');
  if(seenRecords.has(hash))return; seenRecords.add(hash);
  if(!traces.has(area))traces.set(area,[]);
  const size=Buffer.byteLength(raw)+1;
  if(traces.get(area).length>=32 || (traceSizes.get(area)??2)+size>8000000)flushTrace(area);
  traces.get(area).push(raw);traceSizes.set(area,(traceSizes.get(area)??2)+size);
}
function database(value, kind) {
  if (snapshots.has(value)) return snapshots.get(value);
  const start=performance.now();timings.databaseCalls++;
  if(traceDb)process.stderr.write('DATABASE_START '+kind+'\n');
  const kinds = kind === 'db' ? contentKinds : worldKinds;
  const tables = Object.fromEntries(kinds.map(k => [k, Object.fromEntries(value.all(k).map(d => [d.id, d]))]));
  const data = kind === 'db' ? {kind, packs:value.packs, registries:value.registries, rules:value.rules, tables} : {kind,packs:value.packs,tables};
  if(kind==='world') {
    // Spread adapters can override get/all independently while retaining require's closure.
    const prior=worldLookupTables.get(value.get)??worldLookupTables.get(value.require)??worldLookupTables.get(value.all)??{};
    const universe={}; data.lookups={};data.requires={};
    for(const k of kinds) {
      universe[k]={...(prior[k]??{}),...tables[k]};data.lookups[k]={};data.requires[k]={};
      const ids=new Set(Object.keys(universe[k]).flatMap(id=>[id,id.includes(':')?id.slice(id.indexOf(':')+1):id]));
      for(const id of ids) {
        data.lookups[k][id]=capture(value.get(k,id));
        try {data.requires[k][id]={value:capture(value.require(k,id))};}
        catch(error) {data.requires[k][id]={error:String(error.message)};}
      }
    }
    for(const method of [value.get,value.require,value.all])if(!worldLookupTables.has(method))worldLookupTables.set(method,universe);
  }
  const marker = {$database:blob(data)};
  snapshots.set(value, marker);
  timings.databaseMs+=performance.now()-start;
  if(traceDb)process.stderr.write(`DATABASE_END ${kind} ms=${(performance.now()-start).toFixed(1)}\n`);
  return marker;
}
function capture(value, seen = new Map(), pointer = '') {
  if(typeof value==='function')throw new Error('unsupported callable fixture at '+pointer+'; requires explicit adapter');
  if (value === undefined) return {$undefined:true};
  if (typeof value === 'function' || typeof value === 'symbol' || typeof value === 'bigint') throw new Error('unsupported oracle value: '+typeof value);
  if (typeof value === 'number' && Object.is(value,-0)) return {$number:'-0'};
  if (typeof value === 'number' && !Number.isFinite(value)) return {$number:String(value)};
  if (value === null || typeof value !== 'object') return value;
  if((ArrayBuffer.isView(value)||value instanceof Set)&&seen.has(value))return {$reference:seen.get(value)};
  if(grid_candidate(value))return capture_grid(value,capture,seen,pointer);
  reject_unscoped_grid_value(value);
  const keys = own_data_keys(value);
  if (typeof value.all === 'function' && typeof value.require === 'function') return database(value, value.registries ? 'db' : 'world');
  if (value.world && (value.db || Object.keys(value).every(k => ['world','emit'].includes(k)))) {
    return capture_context(value,seen,pointer,capture,database);
  }
  if (seen.has(value)) return {$reference:seen.get(value)};
  seen.set(value, pointer);
  if (Array.isArray(value)) return value.map((v,i) => capture(v,seen,pointer+'/'+i));
  const result = Object.create(null);
  for (const key of keys) {
    result[key] = capture(value[key],seen,pointer+'/'+key.replaceAll('~','~0').replaceAll('/','~1'));
  }
  return result;
}
globalThis.__captureServices = function(module, name, args, invoke) {
  const naturalCall=module.startsWith(captureScope.area+'/');
  if(naturalDepth || (depth && !naturalCall) || !globalThis.__servicesTest)return invoke();
  const suppress=naturalCall || (module==='content/start' && name==='newCampaign');
  depth++;if(suppress)naturalDepth++;
  let before,returned=false;
  const start=performance.now();
  if(traceApi)process.stderr.write(`API_START ${module}.${name} elapsed=${(start-startedAt).toFixed(1)}\n`);
  try {
    before = call_snapshot(args,args,capture);
    if(traceApi)process.stderr.write(`API_BEFORE_DONE ${module}.${name} ms=${(performance.now()-start).toFixed(1)}\n`);
    const value = invoke();
    returned=true;
    if(traceApi)process.stderr.write(`API_INVOKE_DONE ${module}.${name} ms=${(performance.now()-start).toFixed(1)}\n`);
    // Capture arguments and return in one graph, including return aliases into state.
    const output=call_snapshot({args,value},args,capture);
    const record = {test:globalThis.__servicesTest,module,name,returnKind:returnKinds.get(module+'.'+name)??'value',before,after:output.args,value:output.value};
    if(traceApi)process.stderr.write(`API_AFTER_DONE ${module}.${name} ms=${(performance.now()-start).toFixed(1)}\n`);
    const area = captureScope.area;
    recordTrace(area,record);
    if(traceApi)process.stderr.write(`API_RECORD_DONE ${module}.${name} ms=${(performance.now()-start).toFixed(1)}\n`);
    return value;
  } catch (error) {
    if(before===undefined||returned){process.exitCode=2;process.stderr.write('API_CAPTURE_FAILURE '+module+'.'+name+' '+String(error.message)+'\n');throw error;}
    const area = captureScope.area;
    recordTrace(area,{test:globalThis.__servicesTest,module,name,before,after:call_snapshot({args},args,capture).args,error:String(error.message)});
    throw error;
  } finally { depth--;if(suppress)naturalDepth--; }
};

const harness = pathToFileURL(path.join(output,'test_harness.mjs')).href;
registerHooks({load(url,context,next) {
  const traceLoad = process.env.SERVICES_TRACE_LOAD === '1' && url.startsWith('file:') && /\/src\/ops\/(crew|contracts|war)\//.test(url);
  if(traceLoad)process.stderr.write('LOAD_START '+url+'\n');
  const result = next(url,context);
  if (!url.startsWith('file:') || !url.endsWith('.ts')) return result;
  const filename = fileURLToPath(url);
  const relative = path.relative(root,filename).replaceAll('\\','/');
  if (!relative.startsWith('src/ops/')) return result;
  const sourceModule=relative.slice('src/ops/'.length,-3);
  if (!relative.endsWith('.test.ts') && !captureScope.has_module(sourceModule)) return result;
  if (relative.endsWith('/merc-fixture.ts')) return result;
  let source = stripTypeScriptTypes(readFileSync(filename,'utf8'),{mode:'strip'});
  if (relative.endsWith('.test.ts')) source = source.replaceAll('"node:test"',JSON.stringify(harness));
  else {
    const names = [];
    const original=readFileSync(filename,'utf8');
    source = source.replace(/export function (\w+)\s*\(/g,(whole,name) => {
      if(sourceModule==='content/start' && name==='createOpsCtx')return 'function __source_createOpsCtx(';
      if(!captureScope.accepts(sourceModule,name))return whole;
      names.push(name);return 'function __source_'+name+'(';
    });
    if(sourceModule==='content/start')source+='\nexport function createOpsCtx(...args) { return globalThis.__registerServicesContext(__source_createOpsCtx(...args),args[0]); }\n';
    if(sourceModule==='sim/policies' && captureScope.accepts(sourceModule,'merc')) {
      if(!/export const merc\s*=/.test(source))throw new Error('merc policy declaration changed');
      source=source.replace(/export const merc\s*=/,'const __source_merc =');names.push('merc');
    }
    const module = relative.slice('src/ops/'.length,-3).replaceAll('-','_');
    for (const name of names) {
      const declaration=original.split('\n').find(line=>line.startsWith('export function '+name+'('))??'';
      returnKinds.set(module+'.'+name,nullableApis.has(name)?'nullable':/\): void\s*\{/.test(declaration)?'void':'value');
      source += `\nexport function ${name}(...args) { return globalThis.__captureServices(${JSON.stringify(module)},${JSON.stringify(name)},args,()=>__source_${name}(...args)); }\n`;
    }
  }
  if(traceLoad)process.stderr.write('LOAD_END '+url+'\n');
  return {...result,source,format:'module'};
}});

process.on('exit',() => {
  if (globalThis.__servicesStats.failed || process.exitCode) {
    console.error('SERVICES_ORACLE_INCOMPLETE '+JSON.stringify(globalThis.__servicesStats));
    return;
  }
  const caseCounts=selectedSources.map(source=>({source,expected:expectedCaseCounts[source.slice('src/ops/'.length,-'.test.ts'.length)],actual:globalThis.__servicesStats.tests.filter(t=>t.source===source&&t.status==='passed').length}));
  const uncaptured=globalThis.__servicesStats.tests.filter(t=>!testsWithRecords.has(t.name)).map(t=>({source:t.source,test:t.name,delegate:zeroApiDelegates[t.name]??null}));
  if(!caseCounts.length || caseCounts.some(c=>c.actual!==c.expected) || !seenRecords.size || uncaptured.some(t=>!t.delegate)) {
    console.error('SERVICES_ORACLE_INCOMPLETE '+JSON.stringify({caseCounts,records:seenRecords.size,uncaptured}));process.exitCode=2;return;
  }
  let bytes = 0, count = 0;
  const planned = new Map();
  const manifest = {version:2,capturePolicy:CAPTURE_POLICY,codecVersion:VALUE_CODEC_VERSION,traceEncoding:'call-output-graph',complete:true,coverageComplete:selectedSources.length===9,gateChecks:gateCases.length,timings,selectedSources,caseCounts,uncaptured,sourceHashes,sourceTests:globalThis.__servicesStats,areas:{},databases:{},shards:{},records:0,bytes:0,maxUncompressedBytes:0};
  for (const [key,compressed] of blobs) {
    const name = 'db-'+key+'.json.gz', data = compressed.data;
    if (data.length >= 1000000) throw new Error('database shard exceeds 1 MB: '+name);
    const uncompressedBytes = compressed.uncompressedBytes;
    if (uncompressedBytes > 16000000) { console.error('SERVICES_ORACLE_GATE database expands above 16 MB: '+name); process.exitCode=2; return; }
    manifest.shards[name] = {bytes:data.length,uncompressedBytes,sha256:createHash('sha256').update(data).digest('hex')}; manifest.maxUncompressedBytes = Math.max(manifest.maxUncompressedBytes,uncompressedBytes);
    planned.set(path.join(output,name),data); manifest.databases[key] = name; bytes += data.length; count++;
  }
  for(const area of traces.keys())flushTrace(area);
  for (const [area,groups] of traceGroups) {
    manifest.areas[area] = [];
    for (let i = 0; i < groups.length; i++) {
      const {data,uncompressedBytes,count:recordCount}=groups[i];
      const name = `${source_key(selectedSources[0]).replaceAll('/','-')}-${area}-${String(i).padStart(3,'0')}.json.gz`;
      if (data.length >= 1000000) throw new Error('trace shard exceeds 1 MB: '+name);
      if (uncompressedBytes > 16000000) { console.error('SERVICES_ORACLE_GATE trace expands above 16 MB: '+name); process.exitCode=2; return; }
      manifest.shards[name] = {bytes:data.length,uncompressedBytes,records:recordCount,sha256:createHash('sha256').update(data).digest('hex')}; manifest.maxUncompressedBytes = Math.max(manifest.maxUncompressedBytes,uncompressedBytes);
      planned.set(path.join(output,name),data); manifest.areas[area].push(name); bytes += data.length; count++; manifest.records+=recordCount;
    }
  }
  manifest.bytes = bytes;
  const combined=assemble_manifest(root,output,manifest,planned);
  planned.set(path.join(output,'manifest.json'),Buffer.from(JSON.stringify(encode_oracle_value(combined),null,2)+'\n'));
  const owned = ['game/ops/crew','game/ops/contracts','game/ops/war','tests/godot/ops/crew','tests/godot/ops/contracts','tests/godot/ops/war','tests/godot/oracles/ops/services','wf/workflows/dispatch/handoffs/godot-ops-services'];
  const existing = [];
  function scan(folder,list=existing) { if (!existsSync(folder)) return; for (const entry of readdirSync(folder,{withFileTypes:true})) {const full=path.join(folder,entry.name); if(entry.isDirectory())scan(full,list);else list.push(full);} }
  for (const folder of owned) scan(path.join(root,folder));
  let totalBytes = 0;
  for (const file of existing) if (!planned.has(file)) totalBytes += statSync(file).size;
  for (const data of planned.values()) totalBytes += data.length;
  if([...planned.values()].some(data=>data.length>=1000000))throw new Error('planned index or shard exceeds 1 MB');
  const physicalFiles = new Set([...existing,...planned.keys()]);
  const totalFiles = [...physicalFiles].filter(file=>!file.endsWith('.gd.uid')).length;
  console.log('SERVICES_ORACLE_PLAN '+JSON.stringify({records:manifest.records,bytes,files:count,totalBytes,totalFiles,physicalFiles:physicalFiles.size}));
  const issue=planIssue(combined.shards,totalFiles,totalBytes);
  if (issue) { console.error('SERVICES_ORACLE_GATE: '+issue+'; request expansion before writing'); process.exitCode=2; return; }
  check_ops_plan(planned);
  mkdirSync(output,{recursive:true});
  for (const [file,data] of planned) writeFileSync(file,data);
  console.log('SERVICES_ORACLE '+JSON.stringify({records:manifest.records,bytes,files:count,recordedSources:combined.selectedSources.length,coverageComplete:combined.coverageComplete}));
});

const files = {crew:['crew','debt','restraint','cockpit-growth'],contracts:['contracts','board'],war:['war','rnd','merc']};
for (const selection of areas) {
 const [area,selectedFile]=selection.split('/');
 if(!files[area] || selectedFile&&!files[area].includes(selectedFile))throw new Error('unknown source selection: '+selection);
 for (const file of selectedFile?[selectedFile]:files[area]) {
  const relative = `src/ops/${area}/${file}.test.ts`;
  if(selectedSources.includes(relative))throw new Error('duplicate source selection: '+relative);
  selectedSources.push(relative);
  globalThis.__servicesRegisteringSource=relative;
  process.stderr.write('IMPORT_START '+relative+'\n');
  sourceHashes[relative] = createHash('sha256').update(readFileSync(path.join(root,relative))).digest('hex');
  await import(pathToFileURL(path.join(root,relative)));
  process.stderr.write('IMPORT_END '+relative+'\n');
 }
}
