// Source comparator unit vectors; run only inside the parent's scheduled Node slot.
import {readFileSync,writeFileSync,readdirSync,statSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {stripTypeScriptTypes} from 'node:module';
import assert from 'node:assert/strict';
import {encode_oracle_value,VALUE_CODEC_VERSION} from '../../oracles/value_codec.mjs';

const base='tests/godot/ops/collation/';
const mapping=JSON.parse(readFileSync('wf/workflows/dispatch/handoffs/godot-ops-collation/mapping.json','utf8')).rows;
assert.equal(mapping.length,39);
const hashes={};
function source(path){const text=readFileSync(path,'utf8');hashes[path]=createHash('sha256').update(text).digest('hex');return text;}
function pureLine(path,name){
  const line=source(path).split('\n').find(text=>new RegExp('^(?:export )?function '+name+'\\(').test(text));
  assert(line,'source helper '+name);
  return stripTypeScriptTypes(line.replace(/^export /,''),{mode:'strip'});
}
const helpers=pureLine('src/ops/world/grid.ts','cellKey')+'\n'+pureLine('src/ops/world/grid.ts','chebyshev')+'\n'+pureLine('src/ops/world/actors.ts','distance');
function comparator(row,data){
  const text=source(row.source), lines=text.split('\n');
  const lineStart=lines.slice(0,row.source_line-1).reduce((sum,line)=>sum+line.length+1,0);
  const locale=text.indexOf('.localeCompare(',lineStart), at=text.lastIndexOf('.sort(',locale);
  assert(locale>=lineStart&&locale<lineStart+lines[row.source_line-1].length,'exact locale source line '+row.id);
  assert(at>=0,'sort start '+row.id);
  let depth=1,end=at+6,quote=null,escape=false;
  for(;end<text.length;end++){
    const c=text[end];
    if(quote){if(escape)escape=false;else if(c==='\\')escape=true;else if(c===quote)quote=null;}
    else if(c==='"'||c==="'"||c==='`')quote=c;
    else if(c==='(')depth++;
    else if(c===')'&&--depth===0)break;
  }
  assert.equal(depth,0,'complete comparator '+row.id);
  const code=stripTypeScriptTypes('const cmp='+text.slice(at+6,end)+';',{mode:'strip'});
  // Numeric rep gates are already-resolved comparator inputs, as in the native consumer.
  return Function('data',helpers+'\nconst {s,a,power,gp}=data;const ctx={};const repGate=(_s,_ctx,m)=>data.gates[m.id];'+code+'return cmp;')(data);
}
const ids=['中','A','é','e\u0301','機2','機10','b','a','same','same','2','10'];
const xs=[2,10,1,1,-2,-10,0,0,5,5,20,3];
function records(){return ids.map((id,i)=>{
  const bucket=Math.floor(i/2)%3,cell={x:xs[i],y:0};
  return {index:i,id,model:id,def:id,actor:{id},market:{id},c:{id},path:{fuel:3-bucket,days:bucket+1},exposure:bucket,value:20-bucket,priority:bucket,mark:bucket,grade:['D','C','B'][bucket],tier:['D','C','B'][bucket],cell,map:'m',pos:{map:'m',cell:{...cell}}};
});}
function context(items){
  const s={factions:{},models:{},actors:{}},power={},gates={};
  for(const item of items){
    const bucket=Math.floor(item.index/2)%3;
    s.factions[item.id]={territoryNow:bucket?['p']:[]};s.models[item.id]={releasedDay:bucket};s.actors[item.id]={id:item.id};
    power[item.model]=bucket+1;gates[item.id]=bucket;
  }
  return {s,power,gates,gp:{D:1,C:2,B:3},a:{pos:{map:'m',cell:{x:0,y:0}}}};
}
const vectors=[];
for(const row of mapping){
  const mixed=records();
  const equal=records().slice(2,4).concat(records().slice(2,4));
  equal.forEach((item,index)=>{item.index=index;});
  // Pair-only NaN vectors test source || fallthrough without specifying V8's
  // sorting algorithm for a larger, potentially nontransitive comparator.
  const nan=records().slice(0,2);Object.assign(nan[0],{value:NaN,priority:NaN,exposure:NaN,mark:NaN});nan[0].path={fuel:NaN,days:NaN};
  for(const [name,items] of [['mixed',mixed],['reversed',records().reverse()],['equal',equal],['numeric NaN fallthrough',nan]]){
    const data=context(items);
    if(name==='numeric NaN fallthrough'){data.gp.D=NaN;data.power[items[0].model]=NaN;data.gates[items[0].id]=NaN;data.s.models[items[0].id].releasedDay=NaN;}
    const cmp=comparator(row,data);
    const compare=(a,b)=>row.id===7?cmp(a.id,b.id):row.id===10||row.id===28?cmp([a.id,0],[b.id,0]):cmp(a,b);
    const sorted=items.slice().sort(compare);
    vectors.push({id:row.id,name,native:row.native,method:row.method,kind:row.kind,binding:row.binding,data,input:items,expected:sorted.map(item=>item.index)});
  }
}
const text=JSON.stringify(encode_oracle_value({version:1,codecVersion:VALUE_CODEC_VERSION,complete:true,locale:Intl.DateTimeFormat().resolvedOptions().locale,sourceHashes:hashes,vectors}))+'\n';
assert.equal(vectors.length,156);assert(Buffer.byteLength(text)<900000,'source vector file below gate');
const native=[...new Set(mapping.filter(row=>row.owner==='services').map(row=>row.native))];
const additions=[base,'wf/workflows/dispatch/handoffs/godot-ops-collation/'].flatMap(dir=>readdirSync(dir,{withFileTypes:true}).filter(item=>item.isFile()).map(item=>dir+item.name)).filter(file=>file!==base+'vectors.json');
assert(additions.length+1<=10,'new file gate');
assert([...native,...additions].reduce((sum,file)=>sum+statSync(file).size,Buffer.byteLength(text))<=1000000,'task total capacity gate');
writeFileSync(base+'vectors.json',text);
console.log('RESULT ops collation source comparators=39 vectors='+vectors.length+' bytes='+Buffer.byteLength(text));
