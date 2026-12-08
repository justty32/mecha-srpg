import test from "node:test";
import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import { writeFileSync } from "node:fs";
import { CONTENT_KINDS } from "../../../src/core/ids.ts";
import { canonicalJson, fnv1a64 } from "../../../src/core/eventlog.ts";
import { loadContentDirs, loadPacks, readPackDir } from "../../../src/content/loader.ts";
import type { LoadResult, PackFiles } from "../../../src/content/loader.ts";
import { validateAgainst } from "../../../src/content/schema.ts";
import { lintContent } from "../../../src/content/lint.ts";

const base = readPackDir("content/base");
assert.deepEqual(base.errors, []);
const original = new Map(Object.entries(base.files).map(([path, value]) => [path, JSON.stringify(value)]));
const baseLoad = loadPacks([base]);
assert.deepEqual(baseLoad.errors, []);

function hash(value: unknown): string {
  return fnv1a64(canonicalJson(value));
}

function view(db: LoadResult["db"]) {
  const defs = Object.fromEntries(CONTENT_KINDS.map(kind => [kind, db.all(kind)]));
  return { packs: db.packs, registries: db.registries, rules: db.rules, defs };
}

type RecordedPack = PackFiles | { root: string; fromBase: true; changed: PackFiles["files"]; removed: string[] };
function recordPacks(packs: readonly PackFiles[]): RecordedPack[] {
  return packs.map(pack => {
    if (pack.root !== base.root) return structuredClone({ root: pack.root, files: pack.files });
    const changed = Object.fromEntries(Object.entries(pack.files).filter(([path, value]) =>
      JSON.stringify(value) !== original.get(path)));
    const removed = Object.keys(base.files).filter(path => !Object.hasOwn(pack.files, path));
    return structuredClone({ root: pack.root, fromBase: true, changed, removed });
  });
}

const cases: Record<string, unknown>[] = [];
const seen = new Set<string>();
let label = "legacy module setup";
function record(data: Record<string, unknown>) {
  const key = JSON.stringify(data);
  if (seen.has(key)) return;
  seen.add(key);
  cases.push({ label, ...data });
}

const pending: Promise<unknown>[] = [];
const wrapped = {
  test(name: string, run: () => void) {
    const promise = test(name, () => {
      label = name;
      run();
    });
    pending.push(promise);
    return promise;
  },
  readPackDir(dir: string) {
    return dir === base.root ? structuredClone(base) : readPackDir(dir);
  },
  loadContentDirs(dirs: string[]) {
    // 這些舊測試會重複掃描 base。每例仍拿到可修改的獨立快照。
    return dirs.length === 1 && dirs[0] === base.root
      ? loadPacks([structuredClone(base)])
      : loadContentDirs(dirs);
  },
  loadPacks(packs: PackFiles[]) {
    const result = loadPacks(packs);
    const baseInput = packs.some(pack => pack.root === base.root);
    record({
      op: "load", packs: recordPacks(packs), errors: result.errors.slice(), warningHash: hash(result.warnings),
      dbHash: baseInput ? null : hash(view(result.db)),
    });
    return result;
  },
  validateAgainst(...args: Parameters<typeof validateAgainst>) {
    const errors = validateAgainst(...args);
    record({ op: "schema", name: args[0], value: structuredClone(args[1]), errors });
    return errors;
  },
  lintContent(...args: Parameters<typeof lintContent>) {
    const packs = args[1] ?? [];
    const result = lintContent(...args);
    record({ op: "lint", packs: recordPacks(packs), errors: result.errors.slice(), warnings: result.warnings.slice() });
    return result;
  },
};

// Observe the real source tests without copying their fixtures or changing their files.
const captureKey = Symbol.for("mecha-srpg.content-oracle");
const captureState = globalThis as unknown as Record<symbol, typeof wrapped>;
captureState[captureKey] = wrapped;
const legacyTests = new Set(["content", "schema", "lint"].map(name =>
  new URL(`../../../src/content/${name}.test.ts`, import.meta.url).href));
const replacements: Record<string, string> = {
  "node:test": "export default capture.test;",
  "./loader.ts": "export const {loadContentDirs, readPackDir, loadPacks} = capture;",
  "./schema.ts": "export const {validateAgainst} = capture;",
  "./lint.ts": "export const {lintContent} = capture;",
};
const hooks = registerHooks({
  resolve(specifier, context, next) {
    if (context.parentURL && legacyTests.has(context.parentURL) && Object.hasOwn(replacements, specifier)) {
      const prefix = 'const capture = globalThis[Symbol.for("mecha-srpg.content-oracle")];';
      const source = prefix + replacements[specifier];
      return { url: `data:text/javascript,${encodeURIComponent(source)}`, shortCircuit: true };
    }
    return next(specifier, context);
  },
});
try {
  for (const url of legacyTests) await import(url);
  await Promise.all(pending);
} finally {
  hooks.deregister();
  delete captureState[captureKey];
}

function pack(id: string, depends: string[], files: PackFiles["files"] = {}): PackFiles {
  return { root: id, files: { "pack.json": { id, version: "1", depends }, ...files } };
}

label = "依賴拓樸、字典序、同 id 覆蓋和未限定 id 優先序";
wrapped.loadPacks([
  pack("z", ["b"], { "curves/test.json": { id: "curve/test", name: "同名", points: [30] } }),
  pack("b", ["a"], { "curves/test.json": { id: "a:curve/test", name: "覆蓋", points: [20] } }),
  pack("a", [], { "curves/test.json": { id: "curve/test", name: "原值", points: [10] } }),
]);
label = "重複與非法 pack、缺依賴、循環、無 manifest";
wrapped.loadPacks([
  pack("a", ["b"]), pack("b", ["a"]), pack("c", ["missing"]), pack("c", []), pack("Invalid", []),
  { root: "manifest-missing", files: {} },
]);
label = "路徑驗證、規則表、registry 誤放與略過 world";
wrapped.loadPacks([pack("a", [], {
  "world/nested/anything.json": { bad: true }, "extra.json": {}, "frames/deep/a.json": {},
  "arbitrary/a.json": {}, "rules/unknown.json": {},
  "registries/tactics.json": { kind: "attrs", entries: [] },
})]);
label = "規則常數與 registry 後包覆寫";
wrapped.loadPacks([
  pack("a", [], {
    "rules/constants.json": { constants: { keep: 1, overlap: 2 } },
    "registries/attrs.json": { kind: "attrs", entries: [{ id: "evasion", name: "old", role: "evasion" }] },
  }),
  pack("b", ["a"], {
    "rules/constants.json": { constants: { overlap: 3 } },
    "registries/attrs.json": { kind: "attrs", entries: [{ id: "evasion", name: "new", role: "evasion" }] },
  }),
]);
label = "配裝槽不存在、類型不符與非機甲 spawn";
const loadoutFiles = structuredClone(base.files);
const target = baseLoad.db.require("frame", "base:frame/hound-mk2");
const body = baseLoad.db.require("bodyplan", target.bodyPlan);
const slot = body.parts.flatMap(part => part.slots)[0]!;
const component = baseLoad.db.all("component").find(entry => entry.slot !== slot.type)!;
(loadoutFiles["frames/hound-mk2.json"] as Record<string, unknown>).defaultLoadout = {
  [slot.id]: component.id, "unknown-slot": component.id,
};
loadoutFiles["scenarios/loader-loadout-test.json"] = {
  id: "scenario/loader-loadout-test", map: baseLoad.db.ids("map")[0],
  slots: { a: { faction: baseLoad.db.ids("faction")[0],
    units: [{ monster: baseLoad.db.ids("monster")[0], at: "zone", components: {} }] } },
  objectives: [],
};
const loadout = wrapped.loadPacks([{ root: base.root, files: loadoutFiles }]);
assert(loadout.errors.some(issue => issue.message.includes("unknown slot")));
assert(loadout.errors.some(issue => issue.message.includes("does not accept")));
assert(loadout.errors.some(issue => issue.message.includes("only allowed on mech")));
label = "怪獸覆寫缺少 schema 選填的 id，在合併驗證拒絕";
const missingPart = wrapped.loadPacks([{ root: base.root, files: {
  ...base.files,
  "monsters/loader-missing-part.json": { id: "monster/loader-missing-part",
    species: baseLoad.db.ids("species")[0], grade: "C", tags: [], partsOverride: [{}] },
} }]);
assert(missingPart.errors.some(issue => issue.message === "unknown monster part undefined"));

const baseLint = lintContent(baseLoad.db, [base], [], baseLoad.warnings.slice());
const vectors = {
  base: {
    fileCount: Object.keys(base.files).length, counts: baseLoad.db.counts(),
    ids: Object.fromEntries(CONTENT_KINDS.map(kind => [kind, baseLoad.db.ids(kind)])),
    hashes: Object.fromEntries(Object.entries(view(baseLoad.db)).map(([section, data]) => [section, hash(data)])),
    kindHashes: Object.fromEntries(CONTENT_KINDS.map(kind => [kind, hash(baseLoad.db.all(kind))])),
    warningHash: hash(baseLoad.warnings),
    lintErrors: baseLint.errors, lintWarningHash: hash(baseLint.warnings),
  },
  cases,
};
const encoded = JSON.stringify(vectors) + "\n";
assert(Buffer.byteLength(encoded) < 700_000, "content oracle file exceeds its capacity");
writeFileSync(new URL("../content/vectors.json", import.meta.url), encoded);
console.log(`Content oracle: ${cases.length} cases, ${vectors.base.fileCount} base files, ${Buffer.byteLength(encoded)} bytes`);
