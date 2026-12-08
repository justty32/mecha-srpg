import { strict as assert } from "node:assert";
import { writeFileSync } from "node:fs";
import { encode_oracle_value, VALUE_CODEC_VERSION } from "../value_codec.mjs";
import { loadContentDirs } from "../../../../src/content/loader.ts";
import { createBattle, currentActor, rt, startBattle } from "../../../../src/rules/index.ts";
import type { BattleSetup } from "../../../../src/rules/index.ts";
import { createFactionAI, observeEvents, runUnitTurn, startRound } from "../../../../src/ai/index.ts";
import { createRulesExec, createRulesQuery } from "../../../../src/ai/adapters/rules-adapter.ts";

const { db, errors } = loadContentDirs(["content/base"]);
assert.deepEqual(errors, []);
const setup: BattleSetup = {
  id: "ai-integration", map: { width: 20, height: 8, fill: "terrain/plain", exits: [{ x: 0, y: 4 }] },
  units: [
    { id: "hound", owner: "player", frame: "frame/hound-mk2", pos: { x: 1, y: 3 },
      components: { "right-weapon": "component/autocannon-30" }, persons: [{ id: "ren", def: "person/ren-kasai", seat: "pilot" }] },
    { id: "rival", owner: "enemy", frame: "frame/hound-mk2", pos: { x: 7, y: 2 },
      components: { "right-weapon": "component/autocannon-30" }, persons: [{ id: "mara", def: "person/mara-okoye", seat: "pilot" }] },
    { id: "wolf2", owner: "enemy", monster: { species: "species/tidewolf", grade: "D" }, pos: { x: 18, y: 5 } },
  ],
  objectives: [], maxRounds: 6,
};
type Edit = { path: (string | number)[]; value?: unknown; append?: unknown[] };

function assertDeltaTree(value: unknown, path = "$", seen = new WeakMap<object, string>()): void {
  if (value === null || typeof value !== "object") return;
  const firstPath = seen.get(value);
  assert.equal(firstPath, undefined, `狀態差量無法保存別名：${path} 共用 ${firstPath}`);
  seen.set(value, path);
  for (const [key, child] of Object.entries(value)) assertDeltaTree(child, `${path}/${key}`, seen);
}

function edits(previous: unknown, current: unknown, path: (string | number)[] = [], out: Edit[] = []): Edit[] {
  if (Object.is(previous, current)) return out;
  if (Array.isArray(previous) && Array.isArray(current) && previous.length <= current.length) {
    for (let i = 0; i < previous.length; i++) edits(previous[i], current[i], [...path, i], out);
    if (previous.length < current.length) out.push({ path, append: current.slice(previous.length) });
    return out;
  }
  if (previous && current && typeof previous === "object" && typeof current === "object"
      && !Array.isArray(previous) && !Array.isArray(current)) {
    const a = previous as Record<string, unknown>, b = current as Record<string, unknown>;
    for (const key of new Set([...Object.keys(a), ...Object.keys(b)])) {
      const next = [...path, key];
      if (!Object.hasOwn(b, key)) out.push({ path: next });
      else if (!Object.hasOwn(a, key)) out.push({ path: next, value: b[key] });
      else edits(a[key], b[key], next, out);
    }
    return out;
  }
  out.push({ path, value: current });
  return out;
}

const seed = 5;
const s = createBattle(db, setup, seed);
const q = createRulesQuery(db), exec = createRulesExec(db);
const ais = ["player", "enemy"].map(slot => createFactionAI({ slot, seed }));
startBattle({ db, s });
const initial = structuredClone(s);
assertDeltaTree(initial, "$initial");
let previous: unknown = initial;
let round = -1;
const turns = [];
for (let guard = 0; guard < 200; guard++) {
  const actor = currentActor(s);
  if (actor === null || rt(s).outcome) break;
  const roundStart = s.round !== round;
  if (roundStart) { round = s.round; for (const ai of ais) startRound(ai, q, s); }
  const current = ais.find(ai => ai.slot === s.units[actor]!.owner)!;
  const from = s.log.events.length;
  const attempts = [];
  const commands = runUnitTurn(current, q, s, actor, (state, cmd) => {
    const beforeRng = structuredClone(state.rng);
    const aiRng = structuredClone(current.rng);
    const reply = exec(state, cmd);
    const replyEventIndices = reply.ok ? reply.events.map(event => state.log.events.indexOf(event)) : [];
    assert.ok(replyEventIndices.every(index => index >= 0), "成功回覆事件應與當前戰鬥日誌共用物件");
    const next = structuredClone(state);
    assertDeltaTree(next, `$turns/${turns.length}/attempts/${attempts.length}`);
    attempts.push({ cmd, reply, replyEventIndices, edits: edits(previous, next), beforeRng, afterRng: structuredClone(state.rng), aiRng });
    previous = next;
    return reply;
  });
  for (const other of ais) if (other !== current) observeEvents(other, q, s, s.log.events.slice(from));
  turns.push({ actor, roundStart, attempts, commands,
    ais: ais.map(ai => structuredClone({ slot: ai.slot, know: ai.know, rng: ai.rng, agents: ai.agents, assignments: ai.assignments })) });
  if (currentActor(s) === actor && !commands.length) break;
}
assert.ok(turns.length > 1 && turns.every(t => t.attempts.every(a => a.reply.ok)), "AI 對真規則不得有非法指令");
assert.ok(turns.some(t => t.commands.some(c => c.kind === "useAbility" && c.actor === "hound")));
assert.ok(turns.some(t => t.commands.some(c => c.kind === "useAbility" && c.actor === "rival")));
assert.ok(turns.some(t => t.commands.some(c => c.actor === "wolf2" && ["move", "useAbility"].includes(c.kind))));
const before = { gone: undefined, toNull: undefined, toUndefined: null, numbers: [undefined, null, -0, NaN, Infinity] };
const after = { added: undefined, toNull: null, toUndefined: undefined, numbers: [null, undefined, 0, NaN, -Infinity] };
const changes = edits(before, after);
assert.deepEqual(changes.find(edit => edit.path[0] === "gone"), { path: ["gone"] });
assert.deepEqual(changes.find(edit => edit.path[0] === "added"), { path: ["added"], value: undefined });
const value = { setup, seed, initial, turns, transport: { before, after, changes } };
const json = JSON.stringify(encode_oracle_value({ codec: VALUE_CODEC_VERSION, value })) + "\n";
assert.ok(Buffer.byteLength(json) < 700_000);
writeFileSync(new URL("integration.json", import.meta.url), json);
console.log("AI integration oracle:", turns.length, "turns,", Buffer.byteLength(json), "bytes");
