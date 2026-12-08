import { strict as assert } from "node:assert";
import { readFileSync, writeFileSync } from "node:fs";

const data = JSON.parse(readFileSync(new URL("../../core/canonical/vectors.json", import.meta.url), "utf8")) as {
  numbers: [string, string, string][];
};
const bits = (value: number): string => {
  const bytes = Buffer.alloc(8);
  bytes.writeDoubleLE(value);
  return bytes.toString("hex");
};
assert.equal(data.numbers.length, 580);
for (const [originalBits, canonicalText] of data.numbers) {
  const lexical = originalBits === "0000000000000080" ? "-0" : canonicalText;
  assert.equal(bits(JSON.parse(lexical)), originalBits, lexical);
}

function scaledInteger(mantissa: bigint, places: number): bigint {
  return mantissa * 5n ** BigInt(places);
}
const lowTie = scaledInteger(1n, 1075);
const normalTie = scaledInteger((1n << 53n) - 1n, 1075);
const firstTie = scaledInteger((1n << 53n) + 1n, 53);
const secondTie = scaledInteger((1n << 53n) + 3n, 53);
const maxTie = ((1n << 54n) - 1n) << 970n;
const samples: [string, string][] = [
  ["pcg-roll", "60.711465240456164"],
  ["pcg-roll-negative", "-60.711465240456164"],
  ["chance", "50.17361111111111"],
  ["normal-tie-even-lower", `${firstTie}e-53`],
  ["normal-tie-even-upper", `${secondTie}e-53`],
  ["normal-tie-below", `${firstTie - 1n}e-53`],
  ["normal-tie-above", `${firstTie + 1n}e-53`],
  ["negative-normal-tie", `-${firstTie}e-53`],
  ["zero-midpoint-minus", `${lowTie - 1n}e-1075`],
  ["zero-midpoint-tie", `${lowTie}e-1075`],
  ["zero-midpoint-plus", `${lowTie + 1n}e-1075`],
  ["negative-zero-midpoint", `-${lowTie}e-1075`],
  ["normal-edge-below", `${normalTie - 1n}e-1075`],
  ["normal-edge-tie", `${normalTie}e-1075`],
  ["normal-edge-above", `${normalTie + 1n}e-1075`],
  ["overflow-edge-below", (maxTie - 1n).toString()],
  ["overflow-edge-tie", maxTie.toString()],
  ["overflow-edge-above", (maxTie + 1n).toString()],
  ["negative-overflow", "-" + maxTie.toString()],
  ["long-mantissa-tie-plus", `${firstTie}${"0".repeat(1500)}1e-1554`],
  ["long-mantissa-tie-minus", `${firstTie - 1n}${"9".repeat(1501)}e-1554`],
  ["long-whole-value", "9".repeat(1500)],
  ["large-normal", "1e308"],
  ["maximum-finite", "1.7976931348623157e308"],
  ["minimum-normal", "2.2250738585072014e-308"],
  ["largest-subnormal", "2.225073858507201e-308"],
  ["minimum-positive", "5e-324"],
  ["negative-underflow", "-1e-999999999999999999999"],
  ["positive-overflow", "1e+999999999999999999999"],
  ["negative-zero-with-exponent", "-0.0000E+999999999999999999999"],
  ["positive-zero-with-exponent", "0e-999999999999999999999"],
  ["noncanonical-decimal", "0.6086911102000000000000e+2"],
  ["safe-integer", "9007199254740991"],
  ["large-integer-tie", "9007199254740993"],
  ["large-integer", "9007199254740994"],
  ["integer-power", "9007199254740993e0"],
];
const vectors = samples.map(([label, lexical]) => [label, lexical, bits(JSON.parse(lexical))] as const);
assert.equal(vectors[0][2], "0000024b115b4e40");
const records = {
  contract: "wf-table/1", source: "../../../../wf/workflows/dispatch/handoffs/godot-sim/REPORT.md",
  extracted: "2026-12-08", columns: ["id", "text", "bits"], link_columns: [],
  rows: vectors.map(([id, text, expected]) => ({ id, text, bits: expected })),
};
writeFileSync(new URL("./number_parsing_vectors.json", import.meta.url), JSON.stringify(records, null, 2) + "\n");
console.log(`JSON number parsing oracle: ${data.numbers.length} canonical numbers, ${vectors.length} decimal boundary cases`);
