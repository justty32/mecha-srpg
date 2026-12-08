// Shared write-before-publish limits for this migration's ops oracle artifacts.
import {existsSync,readdirSync,statSync} from 'node:fs';
import path from 'node:path';

export function check_ops_plan(planned) {
  const root=process.cwd(),roots=['game/ops','tests/godot/ops','tests/godot/oracles/ops'].map(p=>path.resolve(root,p));
  const replacements=new Map();
  for(const [file,data] of planned) {
    const full=path.resolve(root,file);
    if(!roots.some(folder=>full.startsWith(folder+path.sep)))throw new Error('ops artifact path outside owned roots: '+file);
    const bytes=Buffer.byteLength(data);
    if(bytes>=1_000_000)throw new Error('ops artifact single-file gate: '+file);
    replacements.set(full,bytes);
  }
  const files=new Set(replacements.keys());
  function scan(folder) {
    if(!existsSync(folder))return;
    for(const entry of readdirSync(folder,{withFileTypes:true})) {
      const full=path.join(folder,entry.name);
      if(entry.isDirectory())scan(full);else if(entry.isFile())files.add(full);
    }
  }
  roots.forEach(scan);
  let bytes=0;
  for(const file of files) {
    const size=replacements.get(file)??statSync(file).size;
    if(size>=1_000_000)throw new Error('ops existing single-file gate: '+file);
    bytes+=size;
  }
  const nonUidFiles=[...files].filter(file=>!file.endsWith('.gd.uid')).length;
  const summary={physicalFiles:files.size,nonUidFiles,bytes};
  console.log('OPS_ORACLE_PLAN '+JSON.stringify(summary));
  if(files.size>650||nonUidFiles>350||bytes>20_000_000)throw new Error('ops aggregate gate; request expansion before publishing');
  return summary;
}
