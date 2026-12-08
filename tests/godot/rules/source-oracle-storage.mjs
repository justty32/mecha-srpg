import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, readdirSync, statSync, writeFileSync } from "node:fs";
import { basename } from "node:path";
import { gunzipSync, gzipSync } from "node:zlib";
import { CONTENT_KINDS } from "../../../src/core/ids.ts";
import { canonicalJson } from "../../../src/core/eventlog.ts";
import { loadContentDirs } from "../../../src/content/loader.ts";
import { VALUE_CODEC_VERSION, encode_oracle_value } from "../oracles/value_codec.mjs";

export const OUTPUT = "tests/godot/oracles/rules";
export const SOURCE_BYTES_MAX = 48 * 1024 * 1024;
const RAW_SHARD_MAX = 16 * 1024 * 1024;
const FILE_BYTES_MAX = 1_000_000;
const ORACLE_TOTAL_MAX = 3_600_000;
const ORACLE_FILES_MAX = 30;

function exactDefinition(def) {
  return JSON.stringify(encode_oracle_value(def));
}

export function readReference(path) {
  if (path) return JSON.parse(gunzipSync(readFileSync(path)));
  const { db, errors } = loadContentDirs(["content/base", "test/scenarios/pack"]);
  if (errors.length) throw new Error("rules oracle reference DB errors: " + JSON.stringify(errors.slice(0, 3)));
  const definitions = Object.fromEntries(CONTENT_KINDS.map(kind => [kind,
    Object.fromEntries(db.all(kind).map(def => [def.id, def]))]));
  const sha256 = createHash("sha256").update(canonicalJson(definitions), "utf8").digest("hex");
  const byKind = Object.fromEntries(CONTENT_KINDS.map(kind => [kind,
    Object.fromEntries(Object.entries(definitions[kind]).map(([id, def]) => [id, exactDefinition(def)]))]));
  return { sha256, byKind };
}

export function makeReferenceCache() {
  const directory = ".godot-tools/rules-oracle";
  mkdirSync(directory, { recursive: true });
  const path = directory + "/reference.json.gz";
  const compressed = gzipSync(JSON.stringify(readReference()), { level: 6 });
  if (compressed.length >= FILE_BYTES_MAX) throw new Error("rules oracle reference cache exceeds file budget");
  writeFileSync(path, compressed);
  return path;
}

export function databaseOverlay(db, reference) {
  const removed = {};
  const retained = {};
  const changed = {};
  let sameCount = 0;
  let totalBase = 0;
  for (const kind of CONTENT_KINDS) {
    const baseline = reference[kind];
    const omitted = new Set(Object.keys(baseline));
    totalBase += omitted.size;
    const retainedIds = [];
    const changedDefs = {};
    for (const def of db.all(kind)) {
      omitted.delete(def.id);
      if (baseline[def.id] === exactDefinition(def)) {
        retainedIds.push(def.id);
        sameCount++;
      } else changedDefs[def.id] = def;
    }
    if (omitted.size) removed[kind] = [...omitted];
    if (retainedIds.length) retained[kind] = retainedIds;
    if (Object.keys(changedDefs).length) changed[kind] = changedDefs;
  }
  const useBase = sameCount > totalBase / 2;
  const ids = CONTENT_KINDS.map(kind => db.ids(kind));
  const idsSha256 = createHash("sha256").update(canonicalJson(ids), "utf8").digest("hex");
  return {
    useBase, idsSha256, defs: changed, ...(useBase ? { removed } : { retained }),
    packs: db.packs, registries: db.registries, rules: db.rules,
  };
}

function splitCases(cases) {
  if (cases.length > 1) {
    const half = Math.floor(cases.length / 2);
    return [cases.slice(0, half), cases.slice(half)];
  }
  const [only] = cases;
  if (!only || only.calls.length < 2) throw new Error("single rules oracle operation exceeds file budget");
  const half = Math.floor(only.calls.length / 2);
  return [[{ ...only, calls: only.calls.slice(0, half) }],
    [{ ...only, calls: only.calls.slice(half), callOffset: (only.callOffset ?? 0) + half, continuation: true }]];
}

function planShards(source, referenceSha256, databases, cases) {
  const stack = [cases];
  const planned = [];
  while (stack.length) {
    const next = stack.pop();
    const data = {
      format: 4, valueCodec: VALUE_CODEC_VERSION, finiteNumbers: "binary64-le-or-safe-integer",
      source, referenceSha256, databases: planned.length ? [] : databases, cases: next,
    };
    const text = JSON.stringify(data);
    const compressed = Buffer.byteLength(text) < RAW_SHARD_MAX ? gzipSync(text, { level: 9 }) : null;
    // Leave room in the first chunk for the continuation list.
    if (compressed && compressed.length < FILE_BYTES_MAX - 1024) {
      planned.push({ data, compressed });
      continue;
    }
    const [left, right] = splitCases(next);
    stack.push(right, left);
  }
  return planned;
}

export function writeOracle(source, referenceSha256, databases, cases) {
  const base = basename(source, ".test.ts");
  const shards = planShards(source, referenceSha256, databases, cases);
  const names = shards.map((_, index) => base + (index ? "-" + (index + 1) : "") + ".json.gz");
  if (names.length > 1) {
    shards[0].data.continuations = names.slice(1);
    shards[0].compressed = gzipSync(JSON.stringify(shards[0].data), { level: 9 });
  }
  const retained = readdirSync(OUTPUT).filter(file => file.endsWith(".json.gz") && !names.includes(file));
  const bytes = shards.reduce((total, shard) => total + shard.compressed.length, 0);
  const retainedBytes = retained.reduce((total, file) => total + statSync(OUTPUT + "/" + file).size, 0);
  if (shards.some(shard => shard.compressed.length >= FILE_BYTES_MAX) || names.length + retained.length > ORACLE_FILES_MAX
      || bytes + retainedBytes > ORACLE_TOTAL_MAX) {
    throw new Error(source + " oracle exceeds file or total budget before write");
  }
  for (const [index, shard] of shards.entries()) writeFileSync(OUTPUT + "/" + names[index], shard.compressed);
  return bytes;
}
