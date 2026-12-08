// Narrow bridge for the existing GridMap representation, not a general typed-data codec.
import {own_data_keys} from './capture_own_keys.mjs';
const FIELDS=['id','width','height','base','terrains','region','regionKeys','road','dark','land'];
const MARKERS=['$gridMap','$gridArray','$gridRoads'];

export function grid_candidate(value) {
  return value!==null && typeof value==='object' && FIELDS.every(key=>Object.hasOwn(value,key));
}

export function reject_unscoped_grid_value(value) {
  if(ArrayBuffer.isView(value)||value instanceof Set)
    throw new Error('typed arrays and Set require the explicit GridMap fixture schema');
  if(value && typeof value==='object' && MARKERS.some(key=>Object.hasOwn(value,key)))
    throw new Error('reserved GridMap fixture marker in ordinary source data');
}

function check_map(map) {
  const keys=own_data_keys(map);
  if(keys.length!==FIELDS.length || keys.some(key=>!FIELDS.includes(key)))throw new Error('GridMap extra field');
  const length=map.width*map.height;
  if(typeof map.id!=='string'||!Number.isSafeInteger(map.width)||map.width<1||
     !Number.isSafeInteger(map.height)||map.height<1||!Number.isSafeInteger(length)||
     !Number.isSafeInteger(map.land)||map.land<0||map.land>length||
     !Array.isArray(map.terrains)||!Array.isArray(map.regionKeys))throw new Error('GridMap scalar schema');
  for(const [field,ctor] of [['base',Uint8Array],['region',Uint16Array],['dark',Uint8Array]]) {
    const view=map[field];
    if(Object.getPrototypeOf(view)!==ctor.prototype||view.length!==length||view.byteOffset!==0||
       view.byteLength!==view.buffer.byteLength||Reflect.ownKeys(view).length!==length)
      throw new Error('GridMap typed-array schema '+field);
  }
  if(Object.getPrototypeOf(map.road)!==Set.prototype||Reflect.ownKeys(map.road).length)
    throw new Error('GridMap road Set schema');
  for(const cell of map.road)if(!Number.isSafeInteger(cell)||cell<0||cell>=length)
    throw new Error('GridMap road index range');
}

export function capture_grid(map,capture,seen,pointer) {
  check_map(map);
  if(seen.has(map))return {$reference:seen.get(map)};
  seen.set(map,pointer);
  // Distinct views sharing an ArrayBuffer have mutation semantics that Array cannot represent.
  // The production GridMap constructor uses independent complete buffers; reject other layouts.
  seen.gridBuffers??=new Map();
  const fields={};
  for(const key of FIELDS) {
    const value=map[key],at=pointer+'/'+key;
    if(['base','region','dark'].includes(key)) {
      const previous=seen.gridBuffers.get(value.buffer);
      if(previous && previous!==value)throw new Error('GridMap shared buffer with distinct views');
      seen.gridBuffers.set(value.buffer,value);
      if(seen.has(value)){fields[key]={$reference:seen.get(value)};continue;}
      seen.set(value,at);
      fields[key]={$gridArray:{kind:key==='region'?'Uint16Array':'Uint8Array',values:Array.from(value)}};
    } else if(key==='road') {
      if(seen.has(value)){fields[key]={$reference:seen.get(value)};continue;}
      seen.set(value,at);fields[key]={$gridRoads:{kind:'Set<number>',values:Array.from(value)}};
    } else fields[key]=capture(value,seen,at);
  }
  return {$gridMap:{schema:'ops-grid-map/1',fields}};
}
