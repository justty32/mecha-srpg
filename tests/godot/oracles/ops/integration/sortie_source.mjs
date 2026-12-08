import {check_ops_plan} from '../file_gate.mjs';
import {encode_oracle_value,VALUE_CODEC_VERSION} from '../../value_codec.mjs';
// Fixed short source vectors; the original node:test baseline is run separately.
import {mkdirSync,writeFileSync,readFileSync,readdirSync,existsSync} from 'node:fs';
import {gzipSync} from 'node:zlib';
import {createHash} from 'node:crypto';
import assert from 'node:assert/strict';
import {mercFixture,mercResult} from '../../../../../src/ops/war/merc-fixture.ts';
import {merc} from '../../../../../src/ops/sim/policies.ts';
import {fixture,result as emptyResult} from '../../../../../src/ops/sortie/test-support.ts';
import {createOpsCtx} from '../../../../../src/ops/content/start.ts';
import {instantiateMech} from '../../../../../src/ops/content/instantiate.ts';
import {validateSortie} from '../../../../../src/ops/sortie/validate.ts';
import {generateScenario} from '../../../../../src/ops/sortie/scenario.ts';
import {applyBattleResult} from '../../../../../src/ops/sortie/apply.ts';
import {runSortie,sortieBattleSetup,applySortieResult} from '../../../../../src/ops/sortie/run.ts';
const base=fixture(), {db,world}=base, dir='tests/godot/oracles/ops/integration/sortie';
mkdirSync(dir,{recursive:true}); const outputs=[];const planned=new Map();const groups=new Map();let totalBytes=0;
const fresh=()=>{const s=structuredClone(base.s),sortie=structuredClone(base.sortie);return {s,sortie,ctx:createOpsCtx(s,db,world),mech:base.mech,person:base.person,contract:s.contracts[base.contract.id]};};
function vector(name,api,prepare=()=>{},argument=null,make=fresh){
 const f=make(),battle=emptyResult();prepare(f,battle);const before=structuredClone(f.s),sortie=structuredClone(f.sortie),input=argument??battle;
 const value=({validate:()=>validateSortie(f.s,f.ctx,f.sortie),scenario:()=>generateScenario(f.s,f.ctx,f.sortie),setup:()=>sortieBattleSetup(f.s,f.ctx,f.sortie),apply:()=>applyBattleResult(f.s,f.ctx,f.sortie,battle),apply_sortie:()=>applySortieResult(f.s,f.ctx,f.sortie,battle),run:()=>runSortie(f.s,f.ctx,f.sortie,input),merc:()=>merc(f.s,f.ctx)})[api]();
 if(name==='anchored clear scenario'){assert.equal(value.rounds,db.rules.constants.opsBattleMaxRounds);assert(value.ops.map.deployZones.player.every(c=>c.x===1||c.x===2));assert(value.ops.map.exits.every(c=>c.x===0));assert(value.ops.map.deployZones.enemy.every(c=>c.x===value.ops.map.width-1));}
 if(name==='AI crew occupied abilities setup'){assert(value.ok);assert.deepEqual(value.sim.setup.units.find(u=>u.owner==='player').persons[0].state.abilities,f.s.roster.persons[f.person].abilities);}
 if(name==='AI crew empty seats scripted setup'){assert(value.ok);const player=value.sim.setup.units.find(u=>u.owner==='player');assert.equal(player.controlMode,'scripted');assert.equal(player.crew,'ai');assert.equal(value.scenario.slots.player.units[0].crew,'ai');}
 if(name==='forged operation rejected')assert.deepEqual(value,{ok:false,error:'inactive-operation'});
 if(name==='operation result retains active join')assert.equal(f.c.status,'active');
 if(name==='operation duplicate full state purity')assert.deepEqual(f.s,before);
 if(name==='merc policy full state and RNG purity'){assert.equal(value.v,'sortie');assert.deepEqual(f.s,before);}
 const data={name,api,before,sortie,input,after:f.s,value:value??null};
 const group=api==='validate'?'validation':api==='scenario'?'scenario':api==='setup'||api==='run'?'entry':'result';
 if(!groups.has(group))groups.set(group,[]);groups.get(group).push(data);console.log('SORTIE_ORACLE '+name);

}
vector('valid composition','validate');
vector('dead pilot rejected','validate',f=>f.s.roster.dead.push({person:f.person,day:0,cause:'test'}));
vector('missing hangar rejected','validate',f=>f.s.hangar.bays=[]);
vector('duplicate mech rejected','validate',f=>f.sortie.units.push(structuredClone(f.sortie.units[0])));
vector('supplies integer rejection','validate',f=>f.sortie.supplies.airstrikeTickets=.5);
vector('captured seats rejected','validate',f=>f.s.restraint.beasts[f.mech]={mech:f.mech,kind:'live',wear:0,vitality:100,bond:{}});
vector('anchored clear scenario','scenario');
vector('opening snapshot excludes anchor','scenario',f=>{f.contract.target.snapshot.phase='opening';f.contract.target.snapshot.depth='core';});
vector('shaken pilot effect injection','scenario',f=>f.s.roster.employment[f.person].mood=-1);
vector('readonly interactive setup','setup');
vector('run maxSteps rollback','run',()=>{},{maxSteps:0});
vector('empty win contract result','apply');
vector('alive old damage preserved','apply',(f,b)=>{const own=structuredClone(f.s.mechs[f.mech]),part=Object.keys(own.parts).sort()[0];f.s.mechs[f.mech].parts[part].layers[0].hp-=7;own.parts[part].layers[0].hp-=10;b.units.push({id:f.mech,status:'alive',state:own});const p=structuredClone(f.s.roster.persons[f.person]);f.s.roster.persons[f.person].pools.hp.cur-=4;p.pools.hp.cur-=6;b.persons.push({id:f.person,status:'alive',state:p,xpGained:0});});
for(const status of ['dead','derelict-lost','derelict-recovered'])vector(`own ${status}`,'apply',(f,b)=>b.units.push({id:f.mech,status,state:structuredClone(f.s.mechs[f.mech])}));
vector('enemy anchor death and duplicate head','apply',(f,b)=>{const anchor=instantiateMech(db,'anchor-unit','frame/bio-nestmother');anchor.owner='enemy';const dead={id:anchor.id,status:'dead',state:anchor};b.units.push(dead,structuredClone(dead));b.events=[0,1].map(seq=>({seq,round:1,type:'UnitDied',payload:{unit:anchor.id}}));});
vector('ledger material loot','apply',(_f,b)=>b.loot.push({fromUnit:'enemy-0',components:[],materials:{scrap:7}}));
vector('collected source dedup withdrawal','apply',(_f,b)=>{b.winner='enemy';b.reason='withdrew';const loot={fromUnit:'wreck-source',owner:'player',collected:true,components:[],materials:{scrap:5}};b.loot.push(loot,structuredClone(loot),{fromUnit:loot.fromUnit,components:[],materials:{scrap:5}});});
vector('collected cargo overflow','apply',(f,b)=>{const used=f.s.inventory.components.length+f.s.inventory.relics.length+Object.entries(f.s.ledger.balances).filter(([key])=>key.startsWith('stock:')&&key!=='stock:fuel').reduce((n,[,amount])=>n+amount,0);f.s.ship.capacity.cargo=used+2;b.loot.push({fromUnit:'corpse-source',owner:'player',collected:true,components:[],materials:{flesh:5}});});
vector('timeout retains contract','apply',(_f,b)=>{b.winner=null;b.reason='timeout';});
vector('reapplication is idempotent','apply_sortie',(f,b)=>applySortieResult(f.s,f.ctx,f.sortie,b));
vector('AI crew occupied abilities setup','setup',f=>{f.sortie.units[0].crew='ai';f.s.roster.persons[f.person].abilities=[db.require('ability','ability/pa-quick-thought').id];f.s.mechs[f.mech].seats={pilot:f.person,soul:null};f.s.roster.persons[f.person].seat={mech:f.mech,role:'pilot'};});
vector('AI crew empty seats scripted setup','setup',f=>{f.sortie.units[0].crew='ai';f.sortie.units[0].seats={};f.sortie.units[0].controlMode='none';});
const mercState=()=>{const f=mercFixture();return {...f,sortie:f.sortie()};};
vector('forged operation rejected','validate',f=>f.sortie.operation='wrong',null,mercState);
vector('operation result retains active join','apply',(_f,b)=>Object.assign(b,mercResult()),null,mercState);
vector('operation duplicate full state purity','apply',(f,b)=>{Object.assign(b,mercResult());applyBattleResult(f.s,f.ctx,f.sortie,b);},null,mercState);
vector('merc policy full state and RNG purity','merc',()=>{},null,mercState);
for(const [group,vectors] of groups){
 const raw=JSON.stringify(encode_oracle_value(vectors));const compressed=gzipSync(raw,{level:9});
 if(compressed.length>=1_000_000||Buffer.byteLength(raw)>16_000_000)throw new Error('sortie oracle group gate: '+group);
 const file=group+'.json.gz';planned.set(`${dir}/${file}`,compressed);outputs.push({file,name:group,cases:vectors.map(v=>v.name),bytes:compressed.length,uncompressedBytes:Buffer.byteLength(raw)});totalBytes+=compressed.length;
}
const sourceFiles=['src/ops/sortie/test-support.ts','src/ops/sortie/scenario.ts','src/ops/sortie/validate.ts','src/ops/sortie/run.ts','src/ops/sortie/apply.ts','src/ops/crew/cockpit-growth.test.ts','src/ops/war/merc.test.ts','src/ops/war/merc-fixture.ts'];
planned.set(`${dir}/manifest.json`,JSON.stringify(encode_oracle_value({complete:true,codecVersion:VALUE_CODEC_VERSION,sourceHashes:Object.fromEntries(sourceFiles.map(file=>[file,createHash('sha256').update(readFileSync(file)).digest('hex')])),database:'unmodified content/base; fixture state and all expected outputs are complete',totalBytes,outputs}),null,2)+'\n');
console.log(`SORTIE_ORACLE_PREPARED ${[...groups.values()].reduce((n,v)=>n+v.length,0)} vectors in ${outputs.length} groups ${totalBytes} bytes`);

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
