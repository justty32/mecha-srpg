import { strict as assert } from "node:assert";
import { writeFileSync } from "node:fs";
import { encode_oracle_value, VALUE_CODEC_VERSION } from "../value_codec.mjs";
import { CONTENT_KINDS } from "../../../../src/core/ids.ts";
import type { AbilityDef, EffectDef } from "../../../../src/core/types-def.ts";
import { createRng } from "../../../../src/core/rng.ts";
import { createContentDB } from "../../../../src/content/contentdb.ts";
import { loadContentDirs } from "../../../../src/content/loader.ts";
import type { Defs } from "../../../../src/content/contentdb.ts";
import { createBattle } from "../../../../src/rules/index.ts";
import { createRulesQuery } from "../../../../src/ai/adapters/rules-adapter.ts";
import { createAgent, emptyKnowledge, previewOutcome, scoreCandidate, selectCandidate } from "../../../../src/ai/index.ts";
import type { AiCtx, Candidate } from "../../../../src/ai/index.ts";
import { proposeTactical } from "../../../../src/ai/policies/tactical.ts";

const loaded = loadContentDirs(["content/base"]);
assert.deepEqual(loaded.errors, []);
const base = loaded.db;
const guard = "base:ability/kx-shield-raise";
const dodge = "base:ability/kx-surf-runner-skip";
const relief = "base:ability/m2-relieve-ally";
const aim = "base:ability/aim-test";
type Patch = { kind: string; value: Record<string, unknown> & { id: string } };
const cases = [];
const agent = createAgent("a", "tactical");

function fixture(abilities: string[], additions: Patch[] = [], monster = false) {
  const defs = Object.fromEntries(CONTENT_KINDS.map(k => [k, Object.fromEntries(base.all(k).map(d => [d.id, d]))])) as Defs;
  const frame = structuredClone(base.require("frame", "frame/hound-mk2"));
  frame.innateAbilities = abilities;
  const patches = [{ kind: "frame", value: frame }, ...additions];
  const index = defs as unknown as Record<string, Record<string, unknown>>;
  for (const patch of patches) index[patch.kind]![patch.value.id] = patch.value;
  const db = createContentDB([...base.packs], base.registries, base.rules, defs);
  const s = createBattle(db, { id: "ai-effects", map: { width: 16, height: 8, fill: "terrain/plain", exits: [] }, objectives: [], maxRounds: 10,
    units: [
      { id: "a", owner: "player", frame: frame.id, pos: { x: 2, y: 3 }, persons: [{ id: "pa", def: "person/ren-kasai", seat: "pilot" }] },
      { id: "c", owner: "player", frame: "frame/bulwark-i", pos: { x: 3, y: 3 }, persons: [{ id: "pc", def: "person/ren-kasai", seat: "pilot" }] },
      monster ? { id: "b", owner: "enemy", monster: { species: "species/nestmother", grade: "A", def: "monster/nestmother-landlord" }, pos: { x: 4, y: 3 } }
        : { id: "b", owner: "enemy", frame: "frame/bulwark-i", pos: { x: 4, y: 3 }, persons: [{ id: "pb", def: "person/ren-kasai", seat: "pilot" }] },
    ] }, 1);
  s.rt!.active = "a";
  const q = createRulesQuery(db);
  const original = q.abilitiesOf;
  q.abilitiesOf = (view, id) => id === "a" ? abilities : original(view, id);
  const ctx: AiCtx = { s, view: s, q, slot: "player", know: emptyKnowledge(), danger: {}, assignment: null,
    rng: createRng(1, 101), params: { maxMoves: 0, objMoves: 0, band: 1 } };
  return { ctx, abilities, patches };
}

function use(ability: string, target: Record<string, unknown> = { unit: "a" }): Candidate {
  return { cmd: { kind: "useAbility", actor: "a", ability, target } };
}

function capture(name: string, fixtureData: ReturnType<typeof fixture>, candidates: Candidate[]) {
  const { ctx, patches, abilities } = fixtureData;
  const { q, ...data } = ctx;
  const initial = structuredClone(data);
  const legal = proposeTactical(ctx, agent);
  const scored = legal.map(c => ({ c, score: scoreCandidate(ctx, agent, c) }));
  const samples = candidates.map(c => ({ candidate: c, score: scoreCandidate(ctx, agent, c), preview: previewOutcome(q, ctx.view, c.cmd, c.move) }));
  const choice = selectCandidate(ctx.rng, scored, 1);
  assert.deepEqual(data, initial);
  cases.push({ name, patches, abilities, initial, scored, samples, choice });
  return choice;
}

for (const ability of [guard, dodge]) {
  const f = fixture([ability]);
  capture("defense-idle-" + ability, f, [use(ability)]);
  f.ctx.danger = { "2,3": 6 };
  for (const wounded of [false, true]) {
    if (wounded) for (const part of Object.values(f.ctx.view.units.a!.parts)) for (const l of part.layers) l.hp /= 2;
    assert.deepEqual(capture("defense-threat-" + ability + "-" + wounded, f, [use(ability)]), use(ability));
  }
}
const heat = fixture([relief]);
heat.ctx.danger = { "3,3": 6 };
const cool = use(relief, { unit: "c" });
capture("relief-low", heat, [cool]);
heat.ctx.view.units.c!.pools.heat!.cur = 100;
assert.deepEqual(capture("relief-high", heat, [cool]), cool);
const pool = structuredClone(heat.ctx.view.units.c!.pools.heat!);
delete heat.ctx.view.units.c!.pools.heat;
capture("relief-no-pool", heat, [cool]);
heat.ctx.view.units.c!.pools.heat = pool;
heat.ctx.view.units.c!.pos = { x: 6, y: 3 };
heat.ctx.view.units.b!.pos = { x: 1, y: 1 };
heat.ctx.view.persons.pa!.pools.ap!.cur = 4;
heat.ctx.params = { maxMoves: 1, maxSupportMoves: 1, objMoves: 0 };
capture("relief-approach", heat, [cool]);
heat.ctx.view.units.c!.pools.heat!.cur = 0;
capture("relief-no-approach", heat, [cool]);

const scoped: EffectDef = { id: "base:effect/tactics-test", name: "測試抑制", scope: "mech",
  clock: { kind: "ownerTurns", n: 2 }, stack: { policy: "refresh" },
  contribs: [{ path: "self.attrs.evasion", op: "add", value: -10, source: "test" }],
  hooks: {}, tags: ["suppressed"], ui: { badge: "測" } };
const buff: EffectDef = { ...scoped, id: "base:effect/tactics-buff", tags: [],
  contribs: [{ path: "self.attrs.evasion", op: "add", value: 10, source: "test" }] };
function makeAbility(id: string, changes: Partial<AbilityDef> = {}): AbilityDef {
  return { id, name: id, mode: "activated", costs: [], produces: [], require: [],
    target: { kind: "unit", range: { min: 1, max: 9 }, los: false, friendly: "no" }, accuracy: 1000,
    packets: [{ type: "physical", amount: 21 }], effects: [], tags: [], ai: { tactics: { attack: 1 } }, ...changes };
}
const aimAbility = makeAbility(aim, { partAim: { allowed: true, penalty: 10 }, accuracy: 30, packets: [{ type: "kinetic", amount: 21 }] });
for (const geometry of [false, true]) {
  const additions: Patch[] = [{ kind: "ability", value: geometry ? { ...aimAbility, aim: { dispersion: .5, trackingDelay: 0, projectileSpeed: 20 } } : aimAbility }];
  if (geometry) {
    const body = structuredClone(base.require("bodyplan", base.require("species", "species/nestmother").bodyPlan));
    body.targetRadius = 1;
    body.parts.find(p => p.id === "core-belly")!.targetRadius = .001;
    additions.push({ kind: "bodyplan", value: body });
  }
  const f = fixture([aim], additions, true);
  f.ctx.params.objSpawner = 0;
  if (!geometry) for (const layer of f.ctx.view.units.b!.parts["core-belly"]!.layers) layer.hp = 20;
  const candidates = [use(aim, { unit: "b" }), use(aim, { unit: "b", part: "core-belly" })];
  capture("aim-geometry-" + geometry, f, candidates);
  if (!geometry) {
    f.ctx.params.partAimProgress = 0;
    capture("aim-progress-zero", f, candidates);
    f.ctx.view.units.b!.parts["core-belly"]!.broken = true;
    capture("aim-broken-core", f, candidates.slice(0, 1));
  }
}
for (const kind of ["ball", "line", "cone"] as const) {
  const id = "base:ability/tactics-" + kind;
  const hostile = makeAbility(id, { target: { kind, radius: 1, range: { min: 1, max: 9 }, los: false, friendly: "no" },
    effects: [{ on: "hit", apply: [scoped.id] }], ai: { tactics: { attackArea: 1, disable: 1 } } });
  const attack = fixture([id], [{ kind: "ability", value: hostile }, { kind: "effect", value: scoped }]);
  capture("shape-attack-" + kind, attack, [use(id, { cell: attack.ctx.view.units.b!.pos })]);
  const aid = makeAbility(id, { target: { ...hostile.target, friendly: "yes" }, packets: [],
    effects: [{ on: "always", apply: [buff.id] }], ai: { tactics: { buff: 1, heal: 1, protect: 1 } } });
  const friendly = fixture([id], [{ kind: "ability", value: aid }, { kind: "effect", value: buff }]);
  friendly.ctx.view.units.c!.pos = { x: 5, y: 3 };
  friendly.ctx.danger = { "4,3": 6, "5,3": 6 };
  capture("shape-support-" + kind, friendly, [use(id, { cell: friendly.ctx.view.units.c!.pos })]);
  friendly.ctx.params.enemyBuffPenalty = 0;
  capture("shape-support-no-penalty-" + kind, friendly, [use(id, { cell: friendly.ctx.view.units.c!.pos })]);
}

const sustained = makeAbility("base:ability/tactics-sustain", { mode: "sustained", packets: [],
  target: { kind: "self", range: { min: 0, max: 0 }, los: false, friendly: "only" }, ai: { tactics: { buff: 2 } } });
const passive = { ...sustained, id: "base:ability/tactics-passive", mode: "passive" as const };
const toggles = fixture([sustained.id, passive.id], [{ kind: "ability", value: sustained }, { kind: "ability", value: passive }]);
const selected = capture("sustain-and-passive", toggles, [use(sustained.id)]);
assert.ok(selected?.cmd.kind === "useAbility");
const preview = toggles.ctx.q.previewCommand(toggles.ctx.view, selected.cmd);
assert.ok(preview.result.ok);
toggles.ctx.view = preview.state;
capture("sustain-already-active", toggles, []);

const text = JSON.stringify(encode_oracle_value({ codec: VALUE_CODEC_VERSION, value: cases })) + "\n";
assert.ok(Buffer.byteLength(text) < 770_000);
writeFileSync(new URL("effects.json", import.meta.url), text);
console.log("AI effects oracle:", cases.length, "cases", Buffer.byteLength(text), "bytes");
