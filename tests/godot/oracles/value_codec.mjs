// Test-only native-snapshot transport; JSON formatting stays with JSON.stringify.
// Only safe integers stay JSON numbers. Other finite values travel as IEEE bits,
// so an expected value does not depend on the product decimal parser under test.
// Product wire/save JSON.stringify semantics (including -0 -> 0) stay unchanged.
export const VALUE_CODEC_VERSION = 'ops-oracle-value/2';
export const MAX_CONTAINER_DEPTH = 128;
const MARKER = '$opsValue';
const escapePointer = key => key.replaceAll('~', '~0').replaceAll('/', '~1');

function text(value, path) {
  for (const glyph of value) {
    const point = glyph.codePointAt(0);
    if (point === 0 || point >= 0xd800 && point <= 0xdfff) throw new TypeError(`unsupported Unicode scalar at ${path}`);
  }
  return value;
}

export function encode_oracle_value(value) {
  const seen = new Map();
  const active = new Set();
  function visit(input, path) {
    if (input === undefined) return { [MARKER]: 'undefined' };
    if (input === null || typeof input === 'boolean') return input;
    if (typeof input === 'string') return text(input, path);
    if (typeof input === 'number') {
      if (Object.is(input, -0)) return { [MARKER]: 'number', value: '-0' };
      if (!Number.isFinite(input)) return { [MARKER]: 'number', value: String(input) };
      if (!Number.isSafeInteger(input)) {
        const bytes = Buffer.alloc(8);
        bytes.writeDoubleLE(input);
        return { [MARKER]: 'binary64', bits: bytes.toString('hex') };
      }
      return input;
    }
    if (typeof input !== 'object') throw new TypeError(`unsupported ${typeof input} at ${path}`);
    if (active.has(input)) throw new TypeError(`cycle at ${path}`);
    if (active.size >= MAX_CONTAINER_DEPTH) throw new TypeError(`container depth exceeds ${MAX_CONTAINER_DEPTH} at ${path}`);
    const array = Array.isArray(input);
    const prototype = Object.getPrototypeOf(input);
    if (array ? prototype !== Array.prototype : prototype !== Object.prototype && prototype !== null) throw new TypeError(`nonplain object at ${path}`);
    if (Object.hasOwn(input, MARKER)) throw new TypeError(`reserved marker collision at ${path}`);
    if (seen.has(input)) return { [MARKER]: 'reference', path: seen.get(input) };
    seen.set(input, path); active.add(input);
    const ownKeys = Reflect.ownKeys(input);
    for (const key of ownKeys) {
      if (typeof key !== 'string') throw new TypeError(`symbol key at ${path}`);
      if (array && key === 'length') continue;
      const descriptor = Object.getOwnPropertyDescriptor(input, key);
      if (!descriptor.enumerable || !Object.hasOwn(descriptor, 'value')) throw new TypeError(`non-enumerable/accessor property at ${path}/${key}`);
      if (array && (!/^(0|[1-9][0-9]*)$/.test(key) || Number(key) >= input.length)) throw new TypeError(`extra array property at ${path}/${key}`);
    }
    let output;
    if (array) {
      output = [];
      for (let i = 0; i < input.length; i++) {
        if (!Object.hasOwn(input, i)) throw new TypeError(`sparse array at ${path}/${i}`);
        output.push(visit(input[i], `${path}/${i}`));
      }
    } else {
      output = Object.create(null);
      for (const key of ownKeys) output[text(key, path)] = visit(input[key], `${path}/${escapePointer(key)}`);
    }
    active.delete(input);
    return output;
  }
  return visit(value, '');
}
