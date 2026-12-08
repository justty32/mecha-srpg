// Fixture-only identity registration; original callbacks and product context stay untouched.
const owners=new WeakMap();
export function register_context(context,state) {
  if(typeof context?.emit!=='function'||!state||typeof state!=='object')throw Error('createOpsCtx fixture registration');
  owners.set(context.emit,state);
  return context;
}
export function capture_context(value,seen,pointer,capture,database) {
  const extra=Object.keys(value).filter(k=>!['db','world','emit'].includes(k));
  if(extra.length)throw Error('unsupported context fields: '+extra.join(','));
  if(value.emit && !owners.has(value.emit))throw Error('unsupported custom emit: not registered createOpsCtx callback');
  if(seen.has(value))return {$reference:seen.get(value)};
  seen.set(value,pointer);
  const marker={$context:{world:database(value.world,'world')}};
  if(value.db)marker.$context.db=database(value.db,'db');
  if(value.emit) {
    const owner=owners.get(value.emit);
    // The existing same-owner wire seam remains compatible. Other owners are explicit.
    if(owner!==seen.defaultEmitState || !seen.has(owner))
      marker.$context.emitState=capture(owner,seen,pointer+'/@emitState');
  }
  return marker;
}
export function call_snapshot(value,args,capture) {
  const seen=new Map();seen.defaultEmitState=args[0];
  return capture(value,seen,'');
}
