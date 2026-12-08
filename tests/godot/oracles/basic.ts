import { readFileSync, writeFileSync } from "node:fs";
import { apparentAge } from "../../../src/core/age.ts";
import { cloneBattleState } from "../../../src/core/clone-state.ts";
import { cellKey, CONTENT_KINDS, KIND_FOLDERS, kindOf, parseId, qualifyId } from "../../../src/core/ids.ts";
import { checkCond, checkNumExpr, collectRefs, evalCond, evalNum, objectRefs } from "../../../src/core/numexpr.ts";
import { chance, cloneRng, createRng, d100, nextFloat, nextInt, nextU32, pickWeighted, rollInt } from "../../../src/core/rng.ts";
import { GRADES, HOOK_VERBS, REGISTRY_KINDS, RULE_FILES } from "../../../src/core/types-def.ts";
import type { BattleState } from "../../../src/core/types-state.ts";
import type { Cond, NumExpr } from "../../../src/core/types-def.ts";

function result<T>(call: () => T): { ok: true; value: T } | { ok: false; error: string } {
  try {
    return { ok: true, value: call() };
  } catch (error) {
    if (!(error instanceof Error)) throw error;
    return { ok: false, error: error.message };
  }
}

function numberBits(value: number): string {
  const bytes = Buffer.alloc(8);
  bytes.writeDoubleLE(value);
  return bytes.toString("hex");
}

const streams = [[42, 54], [12345, 54], [0, 0], [2 ** 53, 2 ** 53], [2 ** 53 - 1, 2 ** 53 - 1], [2 ** 32 - 1, 2 ** 32 + 1]];
const rng = streams.map(([seed, stream]) => {
  const state = createRng(seed!, stream!);
  const start = cloneRng(state);
  const draws = Array.from({ length: 40 }, () => [nextU32(state), state.state]);
  const operations = [
    nextInt(state, 2 ** 31 + 1), nextInt(state, 2 ** 31 + 1),
    nextInt(state, 1), nextInt(state, 2 ** 32),
    numberBits(nextFloat(state)), chance(state, 0.5), rollInt(state, -6, 15), d100(state),
    pickWeighted(state, [0, 1, 3, 0], value => value),
  ];
  return { seed, stream, start, draws, operations, end: state };
});

const ids = [
  "frame/hound-mk2", "base:frame/hound-mk2", "0-p:future-kind/0.x_-",
  "Frame/x", "base:terrain/", "frame/x\n", "é:frame/x", "p:1frame/x", "frame/_x",
  "", "base:frame/x/y", "foo:bar:frame/x",
].map(id => [id, parseId(id), kindOf(id), result(() => qualifyId(id, "fallback"))]);
const cells = [[0, -0], [-3, 4], [1.5, -2.25], [0.1 + 0.2, 1e-7], [1e21, -1e20]]
  .map(([x, y]) => [numberBits(x!), numberBits(y!), cellKey(x!, y!)]);

const roots = { self: { power: 5, array: [3], nullable: null, text: "3" }, target: { armor: 3 }, battle: { round: 2 } };
const ctx = { ref: objectRefs(roots), hasTag: (tag: string) => tag === "pilot" };
const expressions: NumExpr[] = [
  3.5, { ref: "self.power", mul: 2, add: 3, min: 15, max: 20 },
  { sum: [1, { ref: "self.power" }, { sum: [2, 3] }] }, { product: [] },
  { ref: "self.array.0" }, { ref: "self.array.length" }, { ref: "self.nope" }, { ref: "self.text" },
  { pick: { if: { tag: "pilot" }, then: 7, else: { ref: "self.nope" } } },
  { pick: { if: { any: [] }, then: { ref: "self.nope" }, else: 8 } },
  { pick: {
    if: { cmp: { a: { ref: "battle.round" }, op: "<", b: 4 } },
    then: { ref: "self.power" },
    else: { product: [{ ref: "target.armor" }, 2] },
  } },
];
const conditions: Cond[] = [
  {}, { tag: "enemy", cmp: { a: { ref: "self.nope" }, op: "==", b: 1 } },
  { not: { any: [] }, all: [], any: [{}] },
  { cmp: { a: 3, op: ">=", b: 3 } }, { cmp: { a: 2, op: ">" , b: 3 } },
  { cmp: { a: 2, op: "!=" as never, b: 3 } },
];
const badExpressions = [null, [], "1", {}, { sum: 1 }, { sum: [], product: [] },
  { ref: 2 }, { pick: { then: 1 } }, { sum: [{ ref: "wrong.value", typo: 1 }] },
  { ref: "self", min: null, max: 2 },
];
const badConditions = [null, [], { tag: 1 }, { not: null }, { all: {} }, { any: 1 }, { cmp: {} }, { cmp: null },
  { unknown: true }, { any: [{ cmp: { a: 1, op: "!=", b: { ref: "bad.x" }, extra: true } }] },
];

const growth: Parameters<typeof apparentAge>[3] = JSON.parse(readFileSync(
  new URL("../../../content/base/rules/cockpit.json", import.meta.url), "utf8",
)).growth;
const ageRows = [
  [{ kind: "human", age: 35, activeYears: 16 }, {}, 0],
  [{ kind: "human", age: 35, activeYears: 16 }, { driveHours: 1000 }, 364],
  [{ kind: "human", age: 40 }, {}, 363],
  [{ kind: "human", age: 40 }, {}, 364],
  [{ kind: "human" }, {}, 0],
  [{ kind: "soul", age: 40 }, {}, 0],
  [{ kind: "human", age: 1, activeYears: 2 }, {}, 0],
] as const;
const ages = ageRows.map(([definition, state, day]) => {
  const value = apparentAge(definition, state, day, growth);
  return [definition, state, day, value, Object.is(value, -0)];
});

const shared: { self?: unknown; finite: number; absent: undefined } = { finite: Infinity, absent: undefined };
shared.self = shared;
const state = { a: shared, b: shared, log: { seqOffset: 5, events: [
  { seq: 5, round: 1, type: "Moved", payload: { positions: [1, 2] } },
  { seq: 6, round: 1, type: "PersonDied", payload: { person: "p" } },
] } } as unknown as BattleState;
const copy = cloneBattleState(state, event => event.type === "PersonDied");

writeFileSync(new URL("../core/basic/vectors.json", import.meta.url), JSON.stringify({
  rng, ids, cells, kinds: CONTENT_KINDS, folders: KIND_FOLDERS, constants: [GRADES, HOOK_VERBS, REGISTRY_KINDS, RULE_FILES],
  roots, expressions: expressions.map(expr => [expr, result(() => evalNum(expr, ctx)), collectRefs(expr)]),
  conditions: conditions.map(cond => [cond, result(() => evalCond(cond, ctx))]),
  badExpressions: badExpressions.map(expr => [expr, checkNumExpr(expr)]),
  badConditions: badConditions.map(cond => [cond, checkCond(cond)]),
  growth, ages, history: copy.log,
}, null, 2) + "\n");
