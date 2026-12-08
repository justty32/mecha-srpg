import test from "node:test";
import assert from "node:assert/strict";
import { loadContentDirs } from "../../../src/content/loader.ts";
import { applyEffect, createBattle, signal } from "../../../src/rules/index.ts";

test("氣場結束依原 JavaScript 物件列舉順序移除效果", () => {
  const { db, errors } = loadContentDirs(["content/base"]);
  assert.deepEqual(errors, []);
  const aura = "effect/bf-dust-blind";
  const s = createBattle(db, {
    id: "aura-order", map: { width: 3, height: 1, fill: "terrain/plain", exits: [] }, objectives: [],
    units: [
      { id: "10", owner: "blue", frame: "frame/hound-mk2", pos: { x: 0, y: 0 } },
      { id: "2", owner: "blue", frame: "frame/hound-mk2", pos: { x: 1, y: 0 } },
      { id: "anchor", owner: "red", frame: "frame/hound-mk2", pos: { x: 2, y: 0 }, presence: { aura } },
    ],
  }, 42);
  const ctx = { db, s };
  const ten = applyEffect(ctx, aura, { unit: "10" }, "anchor");
  const two = applyEffect(ctx, aura, { unit: "2" }, "anchor");
  assert.ok(ten && two);
  const before = structuredClone(s);
  signal(ctx, "unitRemoved", { unit: "anchor", status: "dead" });
  assert.deepEqual(s.log.events.slice(0, before.log.events.length), before.log.events);
  const expired = s.log.events.slice(before.log.events.length).filter(event =>
    event.type === "EffectExpired" && event.payload.reason === "source-removed");
  assert.deepEqual(expired.map(event => [event.payload.owner, event.payload.uid]), [["2", two.uid], ["10", ten.uid]]);
  assert.deepEqual(s.rng, before.rng);
});
