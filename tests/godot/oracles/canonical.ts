import { writeFileSync } from "node:fs";
import { appendEvent, canonicalJson, createLog, fnv1a64, hashLog } from "../../../src/core/eventlog.ts";
import { EVENT_TYPES } from "../../../src/core/events.ts";
import { createRng, d100 } from "../../../src/core/rng.ts";

const bytes = Buffer.alloc(8);
const numberBits = new Set<bigint>();
function addNumber(number: number) {
  bytes.writeDoubleLE(number);
  numberBits.add(bytes.readBigUInt64LE());
}

for (const number of [
  -0, 0, 1, -1, 0.1, -0.1, 0.1 + 0.2, 1 / 3, 1.0000000000000002,
  9007199254740991, 9007199254740992, 1000000000000000128, Number.MAX_VALUE, Number.MIN_VALUE,
  2 ** -1022, 2.225073858507201e-308, 1.7976931348623155e308,
  0.000001, 0.0000009999999999999999, 0.0000001, 1e20, 1e21, 1e22,
  3.355445e7, 2.9802322387695312e-8, 0.84551240822557006, 1.2345678901234567,
  1.00000762939453125, 1.00002288818359375, 0.5000000000000001, 0.49999999999999994,
]) addNumber(number);

// 十進位切換點以及二次冪兩側的相鄰 binary64 值。
for (const number of [1e-6, 1e-7, 1e20, 1e21, 2 ** -1022, 0.5, 1, 2, 2 ** 53, 2 ** 1023]) {
  bytes.writeDoubleLE(number);
  const bits = bytes.readBigUInt64LE();
  for (const delta of [-2n, -1n, 0n, 1n, 2n]) numberBits.add(bits + delta);
}
const rng = createRng(81);
for (let i = 0; i < 512; i++) {
  const bits = Buffer.alloc(8);
  for (let j = 0; j < 8; j++) bits[j] = d100(rng) + 100 * (d100(rng) % 3);
  const number = bits.readDoubleLE();
  if (Number.isFinite(number)) addNumber(number);
}
const numbers = Array.from(numberBits, (bits) => {
  bytes.writeBigUInt64LE(bits);
  const canonical = canonicalJson(bytes.readDoubleLE());
  return [bytes.toString("hex"), canonical, fnv1a64(canonical)];
});

const documents = [
  { z: [{ b: 2, a: 1 }], a: { y: true, x: null } },
  { "2": 2, "10": 10, "😀": 1, "\ue000": 2, "\ud7ff": 3, "😀a": 4, "😀😀": 5, "\u{10000}": 6 },
  { text: '\b\t\n\f\r"\\/\u0001\u000b\u001f \u2028\u2029\u007f é 漢字 😀' },
  { "😀\ua000": "pair", "😀\uf000": "split", "🍋": "whole" },
  [null, [], {}, true, false, "null"],
].map((value) => [value, canonicalJson(value), fnv1a64(canonicalJson(value))]);

const hashes = ["", "a", "é", "戰鬥😀", "\u2028\u2029", "e\u0301"].map((s) => [s, fnv1a64(s)]);
const seededLogs = [7, 8].map((seed) => {
  const dice = createRng(seed);
  const log = createLog();
  for (let i = 0; i < 20; i++) {
    appendEvent(log, { round: 1 + Math.floor(i / 5), type: "Hit", payload: { roll: d100(dice) } });
  }
  return [seed, hashLog(log), canonicalJson(log.events)];
});

const offsetLog = createLog();
appendEvent(offsetLog, { round: 1, type: "Hit" });
appendEvent(offsetLog, { round: 1, type: "Miss" });
offsetLog.seqOffset = Number.MAX_SAFE_INTEGER;
const lastEvent = appendEvent(offsetLog, { round: 2, type: "Hit" });
const offset = { seq: lastEvent.seq, canonical: canonicalJson(offsetLog.events), hash: hashLog(offsetLog) };

writeFileSync(new URL("../core/canonical/vectors.json", import.meta.url), JSON.stringify({
  numbers, documents, hashes, seededLogs, offset, eventTypes: EVENT_TYPES,
}, null, 2) + "\n");
