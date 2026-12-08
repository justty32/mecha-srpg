import { writeFileSync } from 'node:fs';
const literal = (value: unknown) => ({ kind: 'literal', value });
const array = (items: unknown[]) => ({ kind: 'array', items });
const object = (entries: [string, unknown][]) => ({ kind: 'object', entries });
const undef = { kind: 'undefined' };
function number(value: number) { const bytes = Buffer.alloc(8); bytes.writeDoubleLE(value); return { kind: 'number', bits: bytes.toString('hex') }; }
function materialize(spec: any): any {
  switch (spec.kind) {
    case 'literal': return spec.value;
    case 'undefined': return undefined;
    case 'nul_string': return String.fromCodePoint(...spec.points);
    case 'number': return Buffer.from(spec.bits, 'hex').readDoubleLE();
    case 'array': return spec.items.map(materialize);
    case 'object': return Object.fromEntries(spec.entries.map(([key, value]: any[]) => [key, materialize(value)]));
    case 'shared': { const shared = { value: 7 }; return [shared, shared]; }
    case 'cycle': { const root: any = {}; root.self = root; return root; }
    default: throw new Error(spec.kind);
  }
}
const inputs: { label: string; spec: any; indent?: number }[] = [
  { label: 'root undefined', spec: undef },
  ...[null, true, false, ''].map((value, i) => ({ label: 'scalar ' + i, spec: literal(value) })),
  { label: 'scalar 4 unrepresentable NUL', spec: { kind: 'nul_string', points: [...'繁體😀\u0000\b\f\n\r\t"\\\u2028\u2029'].map(c => c.codePointAt(0)) } },
  ...[0, -0, 1, -1, 5e-324, 1e-7, 1e-6, 1e20, 1e21, 9007199254740992, 1.0000000000000002, Infinity, -Infinity, NaN].map((value, i) => ({ label: 'number ' + i, spec: number(value) })),
  { label: 'array undefined and special numbers', spec: array([undef, literal(null), number(Infinity), number(NaN)]) },
  { label: 'object undefined omitted', spec: object([['keep', literal(null)], ['omit', undef], ['finite', number(1)]]) },
  { label: 'array index keys and insertion order', spec: object(['z','10','2','00','4294967294','a','4294967295','-0','0','01','+1','1.0','1e0','😀'].map(key => [key, literal(key)])) },
  { label: 'shared alias is not a cycle', spec: { kind: 'shared' } },
  { label: 'cycle rejected', spec: { kind: 'cycle' } },
  { label: 'empty pretty object', spec: object([]), indent: 2 },
  { label: 'empty pretty array', spec: array([]), indent: 2 },
];
const command = object([['kind', literal('useAbility')], ['actor', literal('player-0')], ['ability', literal('base:ability/slash')], ['target', object([['unit', literal('enemy-0')], ['part', undef]])]]);
for (const indent of [0, 2, 12, -2]) inputs.push({ label: 'command spacing ' + indent, spec: array([literal(null), command]), indent });
const cases = inputs.map(entry => {
  try { const text = JSON.stringify(materialize(entry.spec), null, entry.indent); return { ...entry, ok: true, undefinedRoot: text === undefined, text: text ?? null }; }
  catch { return { ...entry, ok: false }; }
});
writeFileSync(new URL('./vectors.json', import.meta.url), JSON.stringify(cases, null, 2) + '\n');
console.log(`JSON.stringify oracle: ${cases.length} cases`);
