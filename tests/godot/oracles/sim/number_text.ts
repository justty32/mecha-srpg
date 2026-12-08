import { strict as assert } from "node:assert";
import { writeFileSync } from "node:fs";
import { main } from "../../../../src/sim/cli.ts";

const textInputs = [
  "", " \u00a0\ufeff ", "+.5", "+.5e+1", "000024.50", " +060.711465240456164 ", "1.", "00.00e+1",
  "-.0e1", "-1e-324", "NaN", "Infinity", "+Infinity", "-Infinity", "infinity", "1e+", "+-1", ".e1", "1_000",
  "0x1a", " 0X10 ", "0x", "+0x1", "-0x0", "0o17", "-0o1", "0o8", "0b101", "+0b1", "0b12", "0b10_1",
  "9007199254740991", "9007199254740992", "9007199254740993", "9007199254740995", "0x1fffffffffffff",
  "0x20000000000001", "0x20000000000003", "0x2000000000000101", "0o4000000000000000000007",
  "0b1" + "0".repeat(52) + "11", "0x1" + "0".repeat(256),
  ...["8", "b", "c"].map(next => "0x" + "f".repeat(13) + next + "0".repeat(242)),
];
const invalidOptions = new Map([
  ["+.5", "--seed"], ["-0x0", "--seed"], ["0b101", "--seed"], ["Infinity", "--seed"],
  ["NaN", "--seed"], ["9007199254740992", "--seed"], ["9007199254740995", "--rounds"], ["00.00e+1", "--rounds"],
]);
const rows = textInputs.map(text => {
  const value = Number(text);
  const bytes = Buffer.alloc(8);
  bytes.writeDoubleLE(value);
  const option = invalidOptions.get(text) ?? "";
  const output: string[] = [];
  if (option) assert.equal(main([option, text], line => output.push(line)), 1);
  return { text, bits: Number.isNaN(value) ? "NaN" : bytes.toString("hex"), option, rejection: output.join("\n") };
});
const table = { contract: "wf-table/1", source: "tests/godot/oracles/sim/number_text.ts", extracted: "2026-12-08",
  columns: ["text", "bits", "option", "rejection"], rows };
writeFileSync(new URL("./vectors/number-text.json", import.meta.url), JSON.stringify(table, null, 2) + "\n");
console.log(`sim Number oracle: ${rows.length} inputs, ${invalidOptions.size} old CLI rejections`);
