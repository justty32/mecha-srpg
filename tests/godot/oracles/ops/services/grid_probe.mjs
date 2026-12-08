// Representation bridge evidence only; not a campaign or war gameplay fixture.
import assert from 'node:assert/strict';
import {writeFileSync} from 'node:fs';
import path from 'node:path';
import {encode_oracle_value} from '../../value_codec.mjs';
import {own_data_keys} from './capture_own_keys.mjs';
import {grid_candidate,capture_grid,reject_unscoped_grid_value} from './grid_capture.mjs';
import {check_ops_plan} from '../file_gate.mjs';

function snapshot(value,seen=new Map(),pointer='') {
  if(value===null||typeof value!=='object')return value;
  if((ArrayBuffer.isView(value)||value instanceof Set)&&seen.has(value))return {$reference:seen.get(value)};
  if(grid_candidate(value))return capture_grid(value,snapshot,seen,pointer);
  reject_unscoped_grid_value(value);
  const keys=own_data_keys(value);
  if(seen.has(value))return {$reference:seen.get(value)};
  seen.set(value,pointer);
  if(Array.isArray(value))return value.map((v,i)=>snapshot(v,seen,pointer+'/'+i));
  const out={};
  for(const key of keys)out[key]=snapshot(value[key],seen,pointer+'/'+key.replaceAll('~','~0').replaceAll('/','~1'));
  return out;
}

function map() {
  const base=new Uint8Array([0,1,1,0]);
  return {id:'base:map/bridge',width:2,height:2,base,
    terrains:[{id:'base:wterrain/plain'},{id:'base:wterrain/ridge'}],
    region:new Uint16Array([0,1,1,0]),regionKeys:['','region/a'],road:new Set([3,0]),dark:base,land:3};
}
const first=map(),second=map();
const expected=snapshot({first,second,returned:first.base,returnedRoads:first.road,again:first});
assert.equal(expected.first.$gridMap.fields.dark.$reference,'/first/base');
assert.equal(expected.returned.$reference,'/first/base');
assert.equal(expected.returnedRoads.$reference,'/first/road');
assert.equal(expected.again.$reference,'/first');
let rejected=0;
for(const build of [
  ()=>new Uint8Array([1]),
  ()=>({...map(),base:new Uint8Array(3)}),
  ()=>({...map(),road:new Set([4])}),
  ()=>({...map(),base:new Uint16Array(4)}),
  ()=>({...map(),extra:1}),
  ()=>{const value=map();value.dark=new Uint8Array(value.base.buffer);return value;},
  ()=>({$gridMap:{schema:'ops-grid-map/1'}}),
]) {
  assert.throws(()=>snapshot(build()));rejected++;
}
const data=Buffer.from(JSON.stringify(encode_oracle_value({schema:'ops-grid-map-probe/1',sourceChecks:4+rejected,expected}),null,2)+'\n');
const target=path.join(process.cwd(),'tests/godot/oracles/ops/services/grid-probe.json');
check_ops_plan(new Map([[target,data]]));
writeFileSync(target,data);
console.log('GRID_MAP_SOURCE',4+rejected,'checks',data.length,'bytes');
