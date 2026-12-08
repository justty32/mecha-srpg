import { readFileSync, writeFileSync } from "node:fs";
const input = new URL("./literal-candidates.json", import.meta.url);
const table = JSON.parse(readFileSync(input, "utf8"));
if (table.rows.length > 512) throw new Error("candidate gate exceeded");
const rows = table.rows.map(row => {
  const source = row.literal.replaceAll("_", "");
  if (!/^(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$/.test(source)) {
    throw new Error(`invalid extracted literal: ${row.literal}`);
  }
  const bytes = Buffer.alloc(8);
  bytes.writeDoubleLE(Number(source));
  return { ...row, bits: bytes.toString("hex") };
});
const payload = JSON.stringify({ ...table, source: "tests/godot/oracles/core/literals.mjs",
  columns: ["literal", "locations", "bits"], rows }, null, 2) + "\n";
if (Buffer.byteLength(payload) >= 1_000_000) throw new Error("artifact gate exceeded");
writeFileSync(new URL("./literal-vectors.json", import.meta.url), payload);
console.log(`Node literal expectations: ${rows.length}`);
