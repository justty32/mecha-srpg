import { strict as assert } from "node:assert";
import { mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { loadContentDirs } from "../../../../src/content/loader.ts";
import { hashLog } from "../../../../src/core/eventlog.ts";
import type { Command } from "../../../../src/core/types-state.ts";
import { createBattle, startBattle, tryCommand } from "../../../../src/rules/index.ts";
import type { BattleSetup } from "../../../../src/rules/index.ts";
import { createSession } from "../../../../src/sim/session.ts";
import { runBattle, scenarioToSetup } from "../../../../src/sim/run.ts";
import { createSave, serializeSave } from "../../../../src/sim/save.ts";

import { VALUE_CODEC_VERSION, encode_oracle_value } from "../value_codec.mjs";

const directory = new URL("./vectors/", import.meta.url);
mkdirSync(directory, { recursive: true });
const { db, errors } = loadContentDirs(["content/base", "test/scenarios/pack"]);
assert.deepEqual(errors, []);
const fixtureNames = readdirSync("test/scenarios").filter(name => name.endsWith(".json")).sort();
assert.equal(fixtureNames.length, 6);

const outputs = new Map<string, string>();
const limit = 850_000;

function queue(name: string, value: unknown): void {
  const text = JSON.stringify(encode_oracle_value(value), null, 2) + "\n";
  assert.ok(Buffer.byteLength(text) < limit, name);
  outputs.set(name, text);
}

function write(name: string, meta: Record<string, unknown>, steps: unknown[]): void {
  const shards: string[] = [];
  let chunk: unknown[] = [];
  let bytes = 0;
  const flush = () => {
    if (!chunk.length) return;
    const shard = name + "-steps-" + (shards.length + 1);
    queue(shard, chunk);
    shards.push(shard);
    chunk = [];
    bytes = 0;
  };
  for (const step of steps) {
    const estimate = Buffer.byteLength(JSON.stringify(encode_oracle_value(step), null, 2)) + 200;
    if (bytes + estimate > 650_000) flush();
    chunk.push(step);
    bytes += estimate;
  }
  flush();
  queue(name, { codec: VALUE_CODEC_VERSION, ...meta, shards });
}

type Step = Command | { cmd: Command; reject: string };
for (const name of fixtureNames) {
  const fixture = JSON.parse(readFileSync("test/scenarios/" + name, "utf8")) as {
    id: string; setup: BattleSetup; seed: number; commands: Step[];
  };
  const state = createBattle(db, fixture.setup, fixture.seed);
  const ctx = { db, s: state };
  startBattle(ctx);
  const initial = structuredClone(state);
  const aliasAudit = auditIdentity(initial);
  const replyAliasAudit: AliasAudit = { snapshots: 0, totalAliases: 0, maxAliases: 0 };
  let previous: unknown = initial;
  const steps: unknown[] = [];
  for (const step of fixture.commands) {
    const reply = tryCommand(ctx, "cmd" in step ? step.cmd : step);
    if ("cmd" in step) {
      assert.equal(reply.ok, false, fixture.id);
      if (!reply.ok) assert.equal(reply.rejection.code, step.reject);
    } else assert.ok(reply.ok, fixture.id);
    const next = structuredClone(state);
    const delta = verifyEdits(previous, next);
    auditIdentity(next, aliasAudit, delta.restored);
    const replyEventIndices = reply.ok ? reply.events.map(event => state.log.events.indexOf(event)) : [];
    assert.ok(replyEventIndices.every(index => index >= 0), "reply events belong to source state log");
    const recordedReply = structuredClone(reply);
    const linkedReply = reply.ok ? { ...recordedReply,
      events: replyEventIndices.map(index => (delta.restored.log as { events: unknown[] }).events[index]) } : recordedReply;
    auditIdentity({ state, reply }, replyAliasAudit, { state: delta.restored, reply: linkedReply });
    steps.push({ edits: delta.changes, reply: recordedReply, replyEventIndices });
    previous = next;
  }
  const hash = hashLog(state.log);
  assert.equal(hash, readFileSync("test/golden/" + fixture.id + ".hash", "utf8").trim());
  write(fixture.id, { initial, hash, aliasAudit, replyAliasAudit }, steps);
  console.log(fixture.id, JSON.stringify({ state: aliasAudit, reply: replyAliasAudit }));
}

type Edit = { path: (string | number)[]; value?: unknown; append?: unknown[] };
function edits(previous: unknown, current: unknown, path: (string | number)[] = [], out: Edit[] = []): Edit[] {
  if (Object.is(previous, current)) return out;
  if (Array.isArray(previous) && Array.isArray(current) && previous.length <= current.length) {
    for (let i = 0; i < previous.length; i++) {
      assert.ok(Object.hasOwn(previous, i) && Object.hasOwn(current, i), "oracle diff cannot normalize array holes");
      edits(previous[i], current[i], [...path, i], out);
    }
    if (previous.length < current.length) out.push({ path, append: current.slice(previous.length) });
    return out;
  }
  if (previous && current && typeof previous === "object" && typeof current === "object"
      && !Array.isArray(previous) && !Array.isArray(current)) {
    const a = previous as Record<string, unknown>, b = current as Record<string, unknown>;
    for (const key of new Set([...Object.keys(a), ...Object.keys(b)])) {
      if (!Object.hasOwn(b, key)) out.push({ path: [...path, key] });
      else if (!Object.hasOwn(a, key)) out.push({ path: [...path, key], value: b[key] });
      else edits(a[key], b[key], [...path, key], out);
    }
    return out;
  }
  out.push({ path, value: current });
  return out;
}

type AliasAudit = { snapshots: number; totalAliases: number; maxAliases: number };

function identitySignature(value: unknown): [string, string][] {
  const seen = new Map<object, string>();
  const references: [string, string][] = [];
  const walk = (node: unknown, pointer: string) => {
    if (node === null || typeof node !== "object") return;
    if (seen.has(node)) {
      references.push([pointer, seen.get(node)!]);
      return;
    }
    seen.set(node, pointer);
    const container = node as Record<string, unknown>;
    for (const key of Object.keys(container).sort()) {
      walk(container[key], pointer + "/" + key.replaceAll("~", "~0").replaceAll("/", "~1"));
    }
  };
  walk(value, "");
  return references;
}

function auditIdentity(original: unknown, totals?: AliasAudit, restored?: unknown): AliasAudit {
  const audit = totals ?? { snapshots: 0, totalAliases: 0, maxAliases: 0 };
  const references = identitySignature(original);
  if (restored !== undefined) assert.deepEqual(identitySignature(restored), references, "strict state alias topology");
  audit.snapshots++;
  audit.totalAliases += references.length;
  audit.maxAliases = Math.max(audit.maxAliases, references.length);
  return audit;
}

function verifyEdits(previous: unknown, current: unknown): { changes: Edit[]; restored: Record<string | number, unknown> } {
  const changes = edits(previous, current);
  type Container = Record<string | number, unknown>;
  const restored = structuredClone(previous) as Container;
  for (const edit of structuredClone(changes)) {
    const key = edit.path.at(-1);
    assert.notEqual(key, undefined, "full roots remain records");
    const owner = edit.path.slice(0, -1).reduce<Container>((item, part) => item[part] as Container, restored);
    if (edit.append) (owner[key!] as unknown[]).push(...edit.append);
    else if (Object.hasOwn(edit, "value")) Object.defineProperty(owner, key!, {
      value: edit.value, enumerable: true, writable: true, configurable: true,
    });
    else delete owner[key!];
  }
  assert.deepEqual(restored, current, "oracle state edits must retain all own fields and numeric types");
  return { changes, restored };
}

const base = loadContentDirs(["content/base"]);
assert.deepEqual(base.errors, []);
const seed = 1;
const id = "scenario/skirmish-whitegloves";
for (const mode of ["ai", "mixed", "formal"] as const) {
  const sim = scenarioToSetup(base.db, id, seed, mode === "formal" ? {} : { rounds: 3 });
  const session = createSession({ db: base.db, sim, seed, human: mode === "mixed" ? ["player"] : [] });
  if (mode === "mixed") session.trackKnowledge("player");
  const initial = structuredClone(session.state);
  const aliasAudit = auditIdentity(initial);
  const sessionGraphAudit: AliasAudit = { snapshots: 0, totalAliases: 0, maxAliases: 0 };
  let notification: unknown;
  const unsubscribe = session.observe(step => { notification = step; });
  const { log: initialLog, ...initialRest } = initial;
  const reconstructedLog = structuredClone(initialLog);
  let previous: unknown = initialRest;
  const sessionSteps: unknown[] = [];
  while (!session.outcome()) {
    notification = undefined;
    let step;
    if (session.isHumanTurn()) {
      const cmd: Command = { kind: "end", actor: session.currentActor()! };
      const reply = session.submit(cmd);
      assert.ok(reply.ok);
      step = { cmd, actor: cmd.actor, events: reply.events };
    } else {
      step = session.stepAi();
      assert.ok(step);
    }
    const snapshot = structuredClone(session.state);
    const { log, ...state } = snapshot;
    const delta = verifyEdits(previous, state);
    assert.ok(notification, "one notification per successful session step");
    const transport = structuredClone({ step, notification });
    reconstructedLog.events.push(...transport.step.events);
    const reconstructed = { ...delta.restored, log: reconstructedLog };
    assert.deepEqual(reconstructed, snapshot, "session reconstructed complete state and log");
    auditIdentity(snapshot, aliasAudit, reconstructed);
    auditIdentity({ state: session.state, step, notification }, sessionGraphAudit, { state: reconstructed, ...transport });
    sessionSteps.push({ ...transport, edits: delta.changes, eventCount: log.events.length });
    previous = state;
  }
  unsubscribe();
  const run = mode === "mixed" ? null : runBattle({ db: base.db, sim, seed });
  const runSnapshot = run && structuredClone(run);
  const runResult = runSnapshot?.result && { ...runSnapshot.result, events: undefined };
  let runAliasAudit: AliasAudit | null = null;
  if (runSnapshot) {
    const restored = { ...runSnapshot, state: structuredClone(session.state), commands: structuredClone(session.commands),
      result: runResult && { ...runResult, events: structuredClone(reconstructedLog.events) } };
    assert.deepEqual(restored, runSnapshot, "independent run must match reconstructed complete result graph");
    assert.equal(session.hash(), runSnapshot.hash);
    runAliasAudit = auditIdentity(runSnapshot, undefined, restored);
  }
  const save = mode === "ai" ? serializeSave(createSave(base.db, { scenario: sim.scenario, setup: sim.setup, seed,
    commands: session.commands.slice(), campaignBlob: { literal: { $sim: "number", value: "treat as data" },
      array: [Infinity, -Infinity, NaN, undefined] } })) : null;
  write(mode, { id, seed, sim, initial, aliasAudit, runAliasAudit, sessionGraphAudit, hash: session.hash(), result: session.result(), runResult,
    stopped: run?.stopped ?? "outcome", rejected: run?.rejected ?? 0, save }, sessionSteps);
  console.log(mode, JSON.stringify({ state: aliasAudit, run: runAliasAudit, session: sessionGraphAudit }));
}

const totalBytes = [...outputs.values()].reduce((sum, text) => sum + Buffer.byteLength(text), 0);
assert.ok(totalBytes <= 3_800_000, `oracle bytes ${totalBytes} exceed the fixture allowance`);
assert.ok(outputs.size <= 50, `oracle shard count ${outputs.size} exceeds the fixture allowance`);
for (const [name, text] of outputs) writeFileSync(new URL(name + ".json", directory), text);
console.log(`sim oracle: ${outputs.size} shards, ${totalBytes} bytes`);
