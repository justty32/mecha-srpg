import { readFileSync, readdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { encode_oracle_value, VALUE_CODEC_VERSION } from "../value_codec.mjs";
import { strict as assert } from "node:assert";
import { createRng } from "../../../../src/core/rng.ts";
import type { BattleState, Command } from "../../../../src/core/types-state.ts";
import type { Objective } from "../../../../src/core/types-def.ts";
import { createAgent, createFactionAI, createDefaultStrategy, dangerMap, emptyKnowledge, getPolicy,
  maskedState, observe, publicLayers, runUnitTurn, startRound, updateKnowledge,
  previewOutcome, scoreCandidate, targetValue, tacticWeights, want, selectCandidate, candidateKey } from "../../../../src/ai/index.ts";
import { buildSearchRoute, readSearchMemory, searchAllowed, reduceSearchProgress } from "../../../../src/ai/search.ts";
import { searchCells, knownPursuitCells, pursuitCells } from "../../../../src/ai/knowledge.ts";
import { inferIntent, individualRetreat, planIntent } from "../../../../src/ai/intent.ts";
import { objectiveInfo, objectiveMoveValue } from "../../../../src/ai/objectives.ts";
import type { Agent, AiCtx, Assignment, Candidate } from "../../../../src/ai/policy.ts";
import type { IntentMemory } from "../../../../src/ai/intent.ts";
import { createStubRules, loadStubAbilities, makeStubBattle } from "../../../../test/ai/stub-rules.ts";
import type { StubUnit, StubBattle } from "../../../../test/ai/stub-rules.ts";

const abilities = loadStubAbilities();
const rifle = "stub:ability/rifle";
const mortar = "stub:ability/mortar";
const caps = { bytes: 950_000, written: 0 };
const seed = 31;

function write(name: string, value: unknown) {
  const data = JSON.stringify(encode_oracle_value({ codec: VALUE_CODEC_VERSION, value })) + "\n";
  caps.written += Buffer.byteLength(data);
  assert.ok(caps.written < caps.bytes, "AI unit oracle capacity");
  writeFileSync(new URL(name + ".json", import.meta.url), data);
}

function unit(id: string, owner: string, x: number, y: number, active: string[] = []): StubUnit {
  return { id, owner, pos: { x, y }, abilities: active, ap: 4, controlMode: "scripted" };
}

function fresh(spec: Partial<StubBattle> = {}, extra = abilities) {
  const rules = createStubRules(extra);
  const s = makeStubBattle({ width: 12, height: 5, units: [unit("a", "blue", 1, 2, [rifle]), unit("b", "red", 4, 2, [rifle])], ...spec }, seed);
  rules.startRound(s);
  return { rules, s };
}

function context(s: BattleState, q: ReturnType<typeof createStubRules>["q"], params = {}): AiCtx {
  const know = updateKnowledge(q, s, "blue", emptyKnowledge());
  const view = maskedState(q, s, "blue", know);
  return { q, s, view, know, slot: "blue", danger: dangerMap(q, view, "blue", know), assignment: null, params, rng: createRng(seed, 101) };
}

function snapshot(ctx: AiCtx) {
  const { q: _q, ...data } = ctx;
  return structuredClone(data);
}

function inspectPolicy(id: string, s: BattleState, agent: Agent, params = {}, assignment: Assignment | null = null) {
  const { q } = createStubRules();
  const ctx = context(s, q, params);
  ctx.assignment = assignment;
  const initial = snapshot(ctx);
  const start = structuredClone(agent);
  const policy = getPolicy(id);
  const candidates = policy.propose(ctx, agent);
  const scored = candidates.map(c => ({ c, score: policy.score(ctx, agent, c), key: candidateKey(c) }));
  const choice = selectCandidate(ctx.rng, scored, policy.band ?? ctx.params.band ?? 0.8);
  assert.deepEqual(ctx.s, initial.s);
  assert.deepEqual(ctx.view, initial.view);
  return { id, initial, agent: start, memory: agent.memory, scored, choice, rng: ctx.rng };
}

const basic = fresh();
const policies = [
  inspectPolicy("tactical", basic.s, createAgent("a", "tactical")),
  inspectPolicy("tactical", fresh({ units: [unit("a", "blue", 1, 1, [rifle]), unit("b", "red", 6, 1, [])] }).s,
    createAgent("a", "tactical"), { rangeWeight: 1, rangeMin: 2, rangeMax: 3, maxMoves: 3 }),
  inspectPolicy("berserk", fresh({ units: [unit("a", "blue", 1, 2, [mortar]), unit("f", "blue", 3, 2)] }).s, createAgent("a", "berserk")),
  inspectPolicy("swarm", fresh({ units: [unit("a", "blue", 1, 2), { ...unit("f", "blue", 8, 2), tags: ["spawner"] }] }).s, createAgent("a", "swarm"), { leash: 2 }),
  inspectPolicy("sentinel", basic.s, createAgent("a", "sentinel")),
  inspectPolicy("sentinel", basic.s, createAgent("a", "sentinel", { home: { x: 0, y: 1 } })),
  inspectPolicy("flee", fresh({ exitsBySlot: { blue: [{ x: 1, y: 2 }], red: [{ x: 11, y: 0 }] } }).s, createAgent("a", "flee")),
  inspectPolicy("flee", fresh({ exitsBySlot: { blue: [], red: [{ x: 0, y: 1 }] } }).s, createAgent("a", "flee")),
  inspectPolicy("flee", fresh({ noRetreat: true, exits: [{ x: 1, y: 2 }] }).s, createAgent("a", "flee")),
  inspectPolicy("regroup", fresh({ units: [unit("a", "blue", 4, 2), unit("f", "blue", 1, 2), unit("b", "red", 7, 2)] }).s, createAgent("a", "regroup")),
  inspectPolicy("scripted", basic.s, createAgent("a", "scripted", { script: [{ kind: "wait", actor: "different" }] })),
];
write("policies", policies);

const searchSpec = { width: 30, height: 12, deployZones: {
  blue: [{ x: 0, y: 0 }, { x: 0, y: 11 }],
  red: [{ x: 27, y: 0 }, { x: 27, y: 2 }, { x: 27, y: 4 }, { x: 27, y: 6 }, { x: 27, y: 8 }, { x: -1, y: 0 }, { x: 27, y: 0 }],
}, units: [0, 1, 2].map(i => ({ ...unit("a" + i, "blue", 1, i), perception: 1 })) };
const searching = fresh(searchSpec);
const searchCtx = context(searching.s, searching.rules.q);
searchCtx.searchEnabled = true;
const searchAgent = createAgent("a0", "tactical");
const routes = searchSpec.units.map(u => buildSearchRoute(searchCtx, createAgent(u.id, "tactical")));
searchAgent.memory.search = routes[0];
const searchInitial = snapshot(searchCtx);
const searchProgress = routes[0]!.route.map(w => {
  searchCtx.view.units.a0!.pos = { ...w.cell };
  const next = reduceSearchProgress(searchCtx, searchAgent, readSearchMemory(searchAgent)!);
  searchAgent.memory.search = next;
  return { cell: w.cell, memory: next, goal: searchCells(searchCtx, searchAgent) };
});
const searchCases = ["tactical", "berserk", "flee", "scripted", "regroup", "swarm", "sentinel"].flatMap(policy =>
  [-1, 2, 3, 4, 5, 8].map(intent => ({ policy, intent, allowed: searchAllowed(searchCtx, searchAgent, policy, { intent }) })));
const asciiIds = [...Array.from({ length: 95 }, (_, i) => "u" + String.fromCharCode(32 + i)),
  "a-b", "ab", "aB", "Ab", "AB", "red_1", "red-1", "red:1", "red.1", "red/1", "red1",
  "red-2", "red-10", "redA", "reda", "unit.002", "unit.02", "unit.2", "unit.10"];
function domain(): { ids: string[]; charDomain: string; counts: Record<string, number>; slots: string[] } {
  const ids = new Set<string>();
  const slots = new Set<string>();
  const counts = { scenarios: 0, generatedUnits: 0, explicitJsonUnits: 0, literalUnitDeclarations: 0 };
  const paths = (root: string) => readdirSync(root, { recursive: true, withFileTypes: true })
    .filter(entry => entry.isFile()).map(entry => join(entry.parentPath, entry.name)).sort();
  for (const path of paths("content")) {
    if (!path.endsWith(".json") || !path.split(/[\\/]/).includes("scenarios")) continue;
    const scenario = JSON.parse(readFileSync(path, "utf8"));
    if (!scenario.slots) continue;
    counts.scenarios++;
    for (const [slot, setup] of Object.entries(scenario.slots) as [string, { units: unknown[] }][]) {
      slots.add(slot);
      setup.units.forEach((_unit, index) => { ids.add(`${slot}-${index}`); counts.generatedUnits++; });
    }
  }
  function visit(value: unknown): void {
    if (!value || typeof value !== "object") return;
    if (Array.isArray(value)) { value.forEach(visit); return; }
    const fields = value as Record<string, unknown>;
    if (typeof fields.id === "string" && typeof fields.owner === "string") {
      ids.add(fields.id);
      counts.explicitJsonUnits++;
    }
    Object.values(fields).forEach(visit);
  }
  for (const root of ["src", "test", "e2e"]) for (const path of paths(root)) {
    if (!path.endsWith(".json") && !path.endsWith(".ts")) continue;
    const raw = readFileSync(path, "utf8");
    if (path.endsWith(".json")) {
      try { visit(JSON.parse(raw.replace(/^\uFEFF/, ""))); } catch (error) {
        if (!(error instanceof SyntaxError)) throw error;
      }
    } else {
      for (const match of raw.matchAll(/\bid\s*:\s*["']([^"']+)["']\s*,\s*owner\s*:/g)) {
        ids.add(match[1]!);
        counts.literalUnitDeclarations++;
      }
    }
  }
  return { ids: [...ids].sort(), charDomain: [...new Set([...ids].join(""))].sort().join(""), counts, slots: [...slots].sort() };
}
const identifierDomain = domain();
assert.ok(identifierDomain.ids.every(id => /^[ -~]+$/.test(id)), "new Unicode unit ID requires full locale parity");
const expanded = [...asciiIds, ...identifierDomain.ids,
  ...identifierDomain.ids.flatMap(id => [id + "-inf", id + "-spawn-1", id + "-spawn-10"])];
const stable = ["red-1", "red-1", "redA", "reda", "redA", "red-1"].map((id, ordinal) => ({ id, ordinal }));
const collation = {
  input: expanded, sorted: expanded.slice().sort((a, b) => a.localeCompare(b)),
  stable, stableSorted: stable.slice().sort((a, b) => a.id.localeCompare(b.id)),
  metadata: { node: process.versions.node, icu: process.versions.icu, unicode: process.versions.unicode,
    cldr: process.versions.cldr, options: new Intl.Collator().resolvedOptions(), identifierDomain },
};
const shared = { preserved: undefined };
const transport = { undef: undefined, nil: null, array: [undefined, null, -0, Infinity, -Infinity, NaN],
  literal: { $sim: "number", value: "Infinity" }, alias: [shared, { item: shared }] };
write("search", { initial: searchInitial, routes, progress: searchProgress, cases: searchCases, collation, transport });

const { s, rules } = fresh({ units: [unit("a", "blue", 1, 2, [rifle]), unit("b", "red", 3, 2, [rifle]),
  { ...unit("far", "red", 11, 3), perception: 0 }] });
s.units.b!.parts.torso!.layers[1]!.hp = 5;
const first = context(s, rules.q);
const shot: Command = { kind: "useAbility", actor: "a", ability: rifle, target: { unit: "b" } };
const c: Candidate = { cmd: shot };
const initial = snapshot(first);
const known = {
  publicLayers: publicLayers(first.q, s, "b"),
  scan: observe(first.q, s, first.know, "blue",
    [{ seq: 0, round: 1, type: "AbilityUsed", payload: { unit: "a", ability: "stub:ability/scan", target: "b" } }]),
  pursues: knownPursuitCells(first, "a"),
  preview: previewOutcome(first.q, first.view, shot),
  previewMove: previewOutcome(first.q, first.view, shot, { x: 11, y: 4 }),
  want: want(first, "a", "b"),
  weights: tacticWeights(first.q, s, "a", rifle),
  targetValue: targetValue(first.q, first.view, "b", "b"),
  score: scoreCandidate(first, createAgent("a", "tactical"), c),
};
assert.deepEqual(snapshot(first), initial);
const aged = [4, 5].map(round => {
  s.round = round;
  s.units.b!.pos = { x: 11, y: 2 };
  const know = updateKnowledge(first.q, s, "blue", initial.know);
  const view = maskedState(first.q, s, "blue", know);
  return { round, pos: s.units.b!.pos, know, view, pursuit: pursuitCells({ ...first, s, view, know }, "a") };
});
write("knowledge-score", { initial, shot, known, aged });

const goalCases = [];
for (const kind of ["killTarget", "capture", "hold", "survive", "escort", "reachExit", "eliminate"] as const) {
  for (const weak of [false, true]) {
    const { s: state, rules: r } = fresh({ exitsBySlot: { blue: [{ x: 11, y: 4 }], red: [] } });
    state.round = 8;
    state.rt!.maxRounds = 9;
    const params = { unit: kind === "escort" || kind === "reachExit" ? "a" : "b", zone: [{ x: 11, y: 2 }], rounds: 13 };
    state.rt!.objectives = [{ kind, for: "blue", params, onComplete: "win" } as Objective];
    if (weak) for (const part of Object.values(state.units.a!.parts)) for (const l of part.layers) l.hp *= 0.2;
    const ctx = context(state, r.q);
    const memory: IntentMemory = { stalled: 8, lastRound: state.round, damageRate: 0 };
    const plans: Assignment[] = [{ unit: "a", stance: "hold", allowRetreat: false }];
    const snapshotMemory = structuredClone(memory);
    planIntent(ctx, memory, plans);
    const strat = createDefaultStrategy();
    goalCases.push({ initial: snapshot(ctx), snapshotMemory, inferred: inferIntent(ctx), plans, memory, strategy: strat.roundPlan(ctx),
      retreat: individualRetreat(ctx, "a"), info: objectiveInfo(ctx.q, ctx.view, "blue"),
      move: objectiveMoveValue(ctx, "a", state.units.a!.pos, { x: 2, y: 2 }) });
  }
}
write("intent", goalCases);

const turns = [];
for (const policy of ["tactical", "sentinel", "scripted", "flee", "swarm", "regroup", "berserk"]) {
  const { s: state, rules: r } = fresh({ exits: [{ x: 1, y: 2 }],
    units: [unit("a", "blue", 1, 2, [rifle, mortar]), unit("mate", "blue", 1, 1), unit("b", "red", 3, 2, [rifle])] });
  const opts = { slot: "blue", seed, policy, params: { band: 1 },
    memory: { a: { script: [{ kind: "move", actor: "other", path: [{ x: 2, y: 2 }] },
      { kind: "useAbility", actor: "other", ability: rifle, target: { unit: "b" } }] as Command[] } } };
  const ai = createFactionAI(opts);
  const before = structuredClone(state);
  startRound(ai, r.q, state);
  const steps: unknown[] = [];
  const commands = runUnitTurn(ai, r.q, state, "a", (s, cmd) => {
    const result = r.exec(s, cmd);
    steps.push(structuredClone({ cmd, result, state: s }));
    return result;
  }, { maxActions: 2 });
  turns.push({ opts, before, steps, after: structuredClone(state), commands, know: ai.know, agents: ai.agents, assignments: ai.assignments, rng: ai.rng });
}
write("turns", turns);
assert.ok(readFileSync(new URL("turns.json", import.meta.url)).length > 0);
console.log("AI oracle bytes:", caps.written);
