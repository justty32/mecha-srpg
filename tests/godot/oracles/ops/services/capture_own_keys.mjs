// Validate pure-data descriptors before capture reads fields or dispatches DB/ctx.
export function own_data_keys(value) {
  const array = Array.isArray(value), prototype = Object.getPrototypeOf(value);
  if (array ? prototype !== Array.prototype : prototype !== Object.prototype && prototype !== null)
    throw new Error('unsupported oracle object prototype');
  const keys = Reflect.ownKeys(value);
  for (const key of keys) {
    if (typeof key !== 'string') throw new Error('unsupported oracle Symbol key');
    if (array && key === 'length') continue;
    const descriptor = Object.getOwnPropertyDescriptor(value, key);
    if (!descriptor.enumerable || !Object.hasOwn(descriptor, 'value'))
      throw new Error('unsupported oracle non-enumerable/accessor property: '+key);
    if (array && (!/^(0|[1-9][0-9]*)$/.test(key) || Number(key) >= value.length))
      throw new Error('unsupported oracle extra array property: '+key);
  }
  if (array) {
    for (let i = 0; i < value.length; i++)
      if (!Object.hasOwn(value, i)) throw new Error('unsupported oracle sparse array: '+i);
  }
  return keys;
}

export function verify_own_data_keys() {
  if (own_data_keys({value: 1}).join() !== 'value') throw new Error('capture object positive guard failed');
  if (own_data_keys([1, 2]).join() !== '0,1,length') throw new Error('capture array positive guard failed');
  let invoked = 0;
  const sparse = Array(1), extra = [1], symbolArray = [1], hidden = {}, accessor = {};
  extra.extra = () => 1;
  symbolArray[Symbol('extra')] = 1;
  Object.defineProperty(hidden, 'hidden', {value: 1});
  Object.defineProperty(accessor, 'world', {enumerable: true, get() { invoked++; return {}; }});
  const arrayAccessor = [1];
  Object.defineProperty(arrayAccessor, '0', {enumerable: true, get() { invoked++; return 1; }});
  const exoticArray = [1]; Object.setPrototypeOf(exoticArray, null);
  const rejected = [sparse, extra, symbolArray, hidden, accessor, arrayAccessor, exoticArray, Object.create({inherited: true}), {[Symbol('key')]: 1}];
  for (const value of rejected) {
    let failed = false;
    try { own_data_keys(value); } catch { failed = true; }
    if (!failed) throw new Error('capture unsupported data guard did not reject');
  }
  if (invoked !== 0) throw new Error('capture guard invoked an accessor');
  return rejected.length + 2;
}
