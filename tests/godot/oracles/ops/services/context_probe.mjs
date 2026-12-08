// Minimal real createOpsCtx callback-owner evidence; no full content load.
import assert from 'node:assert/strict';
import {writeFileSync} from 'node:fs';
import path from 'node:path';
import {createOpsCtx} from '../../../../../src/ops/content/start.ts';
import {register_context,capture_context,call_snapshot} from './context_capture.mjs';
import {encode_oracle_value} from '../../value_codec.mjs';
import {check_ops_plan} from '../file_gate.mjs';
function snapshot(value,seen=new Map(),pointer='') {
  if(value===null||typeof value!=='object')return value;
  if(value.world&&typeof value.emit==='function')return capture_context(value,seen,pointer,snapshot,(_value,kind)=>'fixture/'+kind);
  if(seen.has(value))return {$reference:seen.get(value)};
  seen.set(value,pointer);
  if(Array.isArray(value))return value.map((v,i)=>snapshot(v,seen,pointer+'/'+i));
  const out={};
  for(const key of Object.keys(value))out[key]=snapshot(value[key],seen,pointer+'/'+key.replaceAll('~','~0').replaceAll('/','~1'));
  return out;
}
const rows=[];
for(const kind of ['same','foreign','owner-in-args']) {
  const owner={clock:{day:7},log:[]};
  const ctx=register_context(createOpsCtx(owner,{},{}),owner);
  const first=kind==='same'?owner:structuredClone(owner);
  const args=kind==='owner-in-args'?[first,owner,ctx]:[first,ctx];
  const ctxIndex=args.length-1;
  const before=call_snapshot(args,args,snapshot);
  const value=ctx.emit('Fixture',{amount:3});
  assert.equal(owner.log[0],value);
  assert.equal(first.log.length,kind==='same'?1:0);
  const after=call_snapshot({args,value},args,snapshot);
  if(kind==='same')assert.equal(Object.hasOwn(before[ctxIndex].$context,'emitState'),false);
  if(kind==='foreign')assert.equal(after.value.$reference,'/args/1/@emitState/log/0');
  if(kind==='owner-in-args')assert.deepEqual(before[ctxIndex].$context.emitState,{$reference:'/1'});
  rows.push({kind,ctxIndex,before,after});
}
assert.throws(()=>call_snapshot([{clock:{day:0},log:[]},{world:{},db:{},emit:()=>{}}],[],snapshot),/unregistered|not registered/);
const bytes=Buffer.from(JSON.stringify(encode_oracle_value({schema:'ops-context-owner/1',sourceChecks:10,rows}),null,2)+'\n');
const target=path.join(process.cwd(),'tests/godot/oracles/ops/services/context-probe.json');
check_ops_plan(new Map([[target,bytes]]));writeFileSync(target,bytes);
console.log('CONTEXT_OWNER_SOURCE 10 checks '+bytes.length+' bytes');
