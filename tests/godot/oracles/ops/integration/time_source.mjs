import {check_ops_plan} from '../file_gate.mjs';
import {encode_oracle_value,VALUE_CODEC_VERSION} from '../../value_codec.mjs';
import {mkdirSync,writeFileSync,readFileSync,readdirSync,existsSync} from 'node:fs';
import {gzipSync} from 'node:zlib';
import {createHash} from 'node:crypto';
import assert from 'node:assert/strict';
import {fixture,addRift,day} from '../../../../../src/ops/world/test-support.ts';
import {requirePlace} from '../../../../../src/ops/world/places.ts';
import {cmdSail} from '../../../../../src/ops/world/move.ts';
import {offerContract} from '../../../../../src/ops/contracts/index.ts';
import {createOpsCtx} from '../../../../../src/ops/content/start.ts';
import {applyCommand} from '../../../../../src/ops/time/commands.ts';
import {tick} from '../../../../../src/ops/time/tick.ts';
import {canonicalJson,fnv1a64} from '../../../../../src/core/eventlog.ts';
const dir='tests/godot/oracles/ops/integration/time';mkdirSync(dir,{recursive:true});const outputs=[];const planned=new Map();let bytes=0;
function write(name,data){const raw=JSON.stringify(encode_oracle_value(data));const compressed=gzipSync(raw,{level:9});if(compressed.length>=1e6||Buffer.byteLength(raw)>16e6)throw Error('time oracle size gate');const file=`case-${String(outputs.length).padStart(3,'0')}.json.gz`;planned.set(`${dir}/${file}`,compressed);outputs.push({name,file,bytes:compressed.length,uncompressedBytes:Buffer.byteLength(raw)});bytes+=compressed.length;console.log('TIME_ORACLE '+name);}
function commandStep(data,state,ctx,command){const output=applyCommand(state,ctx.db,ctx.world,command);data.steps.push({command,output:structuredClone(output)});assert(output.result.ok,output.result.error);return output.state;}
function settle(data,state,ctx){let limit=0;while(state.pendingChoices.length||state.pendingEncounter){if(++limit>50)throw Error('oracle prompt loop');const actor=state.actors[state.pendingEncounter?.actor??''];state=commandStep(data,state,ctx,{v:'choose',choice:actor&&actor.kind!=='swarm'?3:1});}return state;}
{
 const {s,ctx}=fixture();day(s,ctx,13);s.pendingEvents.push(ctx.world.require('event','event/funeral').id);s.actors={};s.flags.actorPopulationDay=14;
 const node=requirePlace(s,ctx,'place/chittagong').id;assert(cmdSail(s,ctx,{v:'sail',to:node}).ok);const rift=addRift(s,ctx);
 const issuer=ctx.world.all('faction-ops').find(f=>f.contractKinds.includes(ctx.world.require('contract','contract/clear').id)).id;
 const contract=offerContract(s,ctx,'contract/clear',issuer,{place:rift.site,rift:rift.id});assert(contract);contract.deadlineDay=13;
 const mech=s.mechs[s.hangar.bays[0]],part=Object.keys(mech.parts).sort()[0];s.jobs.push({id:'job-order',kind:'repair',target:mech.id,part,layer:0,needHours:1,doneHours:0,materials:{},paid:true,priority:0});
 const data={kind:'tick',before:structuredClone(s),steps:[]};const start=s.log.length;tick(s,ctx);data.afterTick=structuredClone(s);const state=settle(data,s,ctx);const stages=state.log.slice(start).map(e=>Number(e.payload.stage));assert(stages.every(Number.isFinite));assert.deepEqual(stages,[...stages].sort((a,b)=>a-b));for(const stage of [1,2,3,4,5,6,7,8])assert(stages.includes(stage));assert.equal(state.clock.day,14);data.final=state;data.stages=stages;data.hash=fnv1a64(canonicalJson(state));write('eight actual stages and same-day resume',data);
}
for(const mode of ['batch','singles']){
 const {s,ctx}=fixture();const data={kind:'commands',before:structuredClone(s),steps:[]};let state=s;
 if(mode==='batch')state=settle(data,commandStep(data,state,ctx,{v:'wait',days:7}),ctx);else for(let i=0;i<7;i++)state=settle(data,commandStep(data,state,ctx,{v:'wait',days:1}),ctx);
 assert.equal(state.clock.day,7);data.final=state;data.hash=fnv1a64(canonicalJson(state));write('wait seven '+mode,data);
}
for(const mode of ['souls-only','no-pilots']){
 const {s,ctx}=fixture();for(const p of Object.values(s.roster.persons)){const kind=ctx.db.require('person',p.def).kind;if(mode==='souls-only'&&kind!=='soul'){delete s.roster.persons[p.id];delete s.roster.employment[p.id];}else if(mode==='no-pilots'){if(kind==='soul')delete s.roster.persons[p.id];else if(s.roster.employment[p.id]?.role==='pilot')p.pools.hp.cur=0;}}
 if(mode==='souls-only')assert(Object.values(s.roster.persons).some(p=>ctx.db.require('person',p.def).kind==='soul'));
 s.time={resume:5};const data={kind:'tick',before:structuredClone(s),steps:[]};tick(s,ctx);assert.equal(s.log.filter(e=>e.type==='CampaignEnd').length,mode==='souls-only'?0:1);data.afterTick=structuredClone(s);data.final=s;data.hash=fnv1a64(canonicalJson(s));write('day end '+mode,data);
}
const sources=['src/ops/time/tick.ts','src/ops/time/commands.ts','src/ops/world/test-support.ts'];planned.set(`${dir}/manifest.json`,JSON.stringify(encode_oracle_value({complete:true,codecVersion:VALUE_CODEC_VERSION,sourceHashes:Object.fromEntries(sources.map(file=>[file,createHash('sha256').update(readFileSync(file)).digest('hex')])),database:'unmodified content/base; world fixture has only isolated initial state without start rifts',bytes,outputs}),null,2)+'\n');console.log(`TIME_ORACLE_PREPARED ${outputs.length} vectors ${bytes} bytes`);

// Plan every output before writing; never partially publish an over-gate oracle.
function publish(){
 const owned=["game/ops/time", "game/ops/sortie", "game/ops/sim", "game/ops/text", "tests/godot/ops/time", "tests/godot/ops/sortie", "tests/godot/ops/sim", "tests/godot/ops/text", "tests/godot/oracles/ops/integration", "wf/workflows/dispatch/handoffs/godot-ops-integration"];
 const existing=new Set();
 function scan(folder){if(!existsSync(folder))return;for(const e of readdirSync(folder,{withFileTypes:true})){const f=folder+'/'+e.name;if(e.isDirectory())scan(f);else if(e.isFile())existing.add(f);}}
 owned.forEach(scan);let total=0;
 for(const file of existing)if(!planned.has(file))total+=readFileSync(file).length;
 for(const [file,data] of planned){if(Buffer.byteLength(data)>=1_000_000)throw Error('oracle file gate '+file);total+=Buffer.byteLength(data);}
 const physicalFiles=new Set([...existing,...planned.keys()]);
 const files=[...physicalFiles].filter(file=>!file.endsWith('.gd.uid')).length;
 console.log('INTEGRATION_ORACLE_PLAN '+JSON.stringify({files,physicalFiles:physicalFiles.size,bytes:total,outputs:planned.size}));
 if(files>110||total>6_000_000)throw Error('integration oracle aggregate gate; request expansion before write');
 check_ops_plan(planned);
 for(const [file,data] of planned)writeFileSync(file,data);
}
publish();
console.log("INTEGRATION_ORACLE_PUBLISHED "+planned.size+" files");
