// 唯讀原 TS 對照產生器；不參與原生執行期。
import { writeFileSync } from "node:fs";
import { loadContentDirs } from "../../../src/content/loader.ts";
import { generate } from "../../../test/fuzz/gen.ts";
import { runTrial } from "../../../test/fuzz/drive.ts";
const { db, errors } = loadContentDirs(["content/base"]);
if (errors.length) throw new Error(JSON.stringify(errors));
const mode = process.argv[2] ?? "generate";
const rows: unknown[] = [];
if (mode === "generate") {
  for (const seed of [2218, 1295]) for (const mode of ["random", "ai", "scenario"] as const) {
    rows.push({ seed, mode, value: generate(db, seed, mode) });
  }
} else if (mode === "trial") {
  for (const mode of ["random", "ai"] as const) rows.push(runTrial(db, 2218, mode));
} else throw new Error("unknown baseline operation");
const path = `tests/godot/oracles/tools/fuzz-source-${mode}.json`;
writeFileSync(path, JSON.stringify({ contract: "fuzz-source/1", rows }, null, 2) + "\n");
console.log("FUZZ_SOURCE", path, rows.length);
