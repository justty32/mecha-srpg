import {check_ops_plan} from '../../file_gate.mjs';
import {encode_oracle_value,VALUE_CODEC_VERSION} from '../../../value_codec.mjs';
// 一次性來源對照；遊戲及原生測試不依賴 Node。
import { mkdirSync,writeFileSync,readFileSync,readdirSync,existsSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { fixture,examples } from '../../../../../../src/ops/text/fixtures.ts';
import { parse } from '../../../../../../src/ops/text/parse.ts';
import { formatCommand } from '../../../../../../src/ops/text/format.ts';
import { render } from '../../../../../../src/ops/text/render.ts';
import { describeRoom,roomAvailable } from '../../../../../../src/ops/text/rooms.ts';
import { entityName } from '../../../../../../src/ops/text/names.ts';
import { eventLog,eventsLog,filterLogEvents } from '../../../../../../src/ops/text/templates.ts';
import { EVENT_TYPES } from '../../../../../../src/ops/state/events.ts';
const {state,world,db}=fixture();
const dir='tests/godot/oracles/ops/integration/text'; mkdirSync(dir,{recursive:true});
let totalBytes=0; const outputs=[]; const planned=new Map();
const write=(name,value)=>{const text=JSON.stringify(encode_oracle_value(value),null,2)+'\n';const bytes=Buffer.byteLength(text);if(bytes>=1_000_000)throw new Error(`oversize ${name}: ${bytes}`);totalBytes+=bytes;outputs.push({name,bytes});planned.set(`${dir}/${name}.json`,text);};
const optional=[{v:'look'},{v:'talk',who:'person-1',topic:'含 空白與"引號"'},{v:'board'},{v:'sail',to:'base:place/dhaka',via:[]},{v:'sortie',sortie:{}},{v:'assign',person:'person-1'},{v:'trade',market:'base:market/dhaka',buy:[],sell:[]},{v:'help'},{v:'explore',ruin:'base:place/old-array',party:[]},{v:'sail',to:{x:120,y:44}},{v:'sail',to:{actor:'鹽鷗'}}];
const commands=[...examples.map(e=>e.cmd),...optional];
write('fixture',{state,parse:[...examples.map(e=>({line:e.zh,expected:parse(e.zh,state,world)})),...commands.map(cmd=>({line:formatCommand(cmd,state,world),expected:cmd})),...['走 機','談 阿九','看 犬','跳舞','等 -1','等 1.5','圖 多餘','出戰 {"day":"bad"}','排 repair','談 "未結束'].map(line=>({line,expected:parse(line,state,world)}))],format:commands.map(command=>({command,expected:formatCommand(command,state,world)})),names:['person-1','person-2','mech-8','mech-9','base:place/dhaka','base:place/chittagong','contract-20','job-21','stock:ammo','base:frame/whatever','removed-24','中文/名字'].map(id=>({id,expected:entityName(id,state,world)})),rooms:world.all('room').map(room=>({id:room.id,available:roomAvailable(room.id,state,world,db),expected:describeRoom(room.id,state,world,db)}))});
write('screens',{default:render(state,[],world,db),map:render(state,[],world,db,true),hangar:render({...state,text:{...state.text,room:'hangar'}},[],world,db),restraint:render({...state,text:{...state.text,room:'restraint'}},[],world,db)});
const events=EVENT_TYPES.map((type,seq)=>({seq,day:3,type,payload:{}}));
write('events',{events,rows:events.map(e=>eventLog(e,state,world)),combined:eventsLog(events,state,world),filters:Object.fromEntries(['important','contracts','money','crew','world','all'].map(filter=>[filter,filterLogEvents(events,state,filter,world)]))});
write('manifest',{complete:true,codecVersion:VALUE_CODEC_VERSION,sourceSha:createHash('sha256').update(readFileSync('src/ops/text/fixtures.ts')).digest('hex'),sourceFixture:'src/ops/text/fixtures.ts',worldDB:'unmodified content/base; only state.text.names/contracts/jobs modified by source fixture',outputs,totalBytes});
console.log(`text oracle prepared ${totalBytes} bytes`);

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
