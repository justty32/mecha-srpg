import { AsyncLocalStorage } from "node:async_hooks";
import { spawnSync } from "node:child_process";
import { readdirSync } from "node:fs";
import { registerHooks } from "node:module";
import { resolve } from "node:path";
import test from "node:test";
import { fileURLToPath, pathToFileURL } from "node:url";
import { encode_oracle_value } from "../oracles/value_codec.mjs";
import { SOURCE_BYTES_MAX, databaseOverlay, makeReferenceCache, readReference, writeOracle } from "./source-oracle-storage.mjs";
const scopes = ["src/rules", "test/rules"];
const auraOrderSource = "tests/godot/rules/aura-order.test.ts";
const script = fileURLToPath(import.meta.url);
const callbackOps = new Set(["registerVerb", "registerCommand", "commandHandler", "onSignal", "deferBattleEnd"]);

function sourceFiles() {
  return scopes.flatMap(scope => readdirSync(scope)
    .filter(file => file.endsWith(".test.ts")).sort().map(file => scope + "/" + file));
}

function recordSuite(sourcePath, referencePath) {
  const reference = readReference(referencePath);
  let recordedBytes = 0;
  const storage = new AsyncLocalStorage();
  const databases = [];
  const databaseIndices = new WeakMap();
  const baselineTables = new WeakMap();
  const cases = [];
  const registered = [];
  const sideEffects = new Set(["hooks", "objectives", "turn", "layers", "control", "command", "morale", "injury", "will", "flow"]);
  const outsideCase = { name: "(setup)", calls: [], excluded: [] };
  const sourceURL = pathToFileURL(resolve(sourcePath)).href;

  function dbIndex(db) {
    const signature = Object.isFrozen(db) ? null : JSON.stringify(encode_oracle_value({
      packs: db.packs, registries: db.registries, rules: db.rules,
    }));
    const recorded = databaseIndices.get(db);
    if (recorded?.signature === signature) return recorded.index;
    const index = databases.length;
    const overlay = encode(databaseOverlay(db, reference.byKind));
    chargeBytes(overlay);
    databases.push(overlay);
    databaseIndices.set(db, { index, signature });
    return index;
  }

  function baselineDef(db, kind, id) {
    if (!baselineTables.has(db)) baselineTables.set(db, new Map());
    const kinds = baselineTables.get(db);
    if (!kinds.has(kind)) kinds.set(kind, new Map(db.all(kind).map(def => [def.id, def])));
    const defs = kinds.get(kind);
    if (id.includes(":")) return defs.get(id);
    for (let index = db.packs.length - 1; index >= 0; index--) {
      const found = defs.get(db.packs[index].id + ":" + id);
      if (found !== undefined) return found;
    }
    return undefined;
  }

  function chargeBytes(value) {
    recordedBytes += Buffer.byteLength(JSON.stringify(value));
    if (recordedBytes >= SOURCE_BYTES_MAX) {
      throw new Error(`${sourcePath} exceeds the recorded source memory budget`);
    }
  }

  function encode(value) {
    const containers = new WeakMap();
    function prepare(input) {
      if (input === null || typeof input !== "object") return input;
      if (typeof input.require === "function" && typeof input.all === "function") return { $rules: "db", index: dbIndex(input) };
      if (Object.hasOwn(input, "$rules")) throw new Error("reserved oracle key $rules");
      if (containers.has(input)) return containers.get(input);
      if (input instanceof Set) {
        const output = { $rules: "set", items: [] };
        containers.set(input, output);
        for (const item of input) output.items.push(prepare(item));
        return output;
      }
      const array = Array.isArray(input);
      const output = array ? new Array(input.length) : Object.create(Object.getPrototypeOf(input));
      containers.set(input, output);
      for (const key of Reflect.ownKeys(input)) {
        if (array && key === "length") continue;
        const descriptor = Object.getOwnPropertyDescriptor(input, key);
        if (Object.hasOwn(descriptor, "value")) descriptor.value = prepare(descriptor.value);
        Object.defineProperty(output, key, descriptor);
      }
      return output;
    }
    return encode_oracle_value(prepare(value));
  }

  function invoke(fn, args, overrides) {
    const first = args[0];
    const ctx = first?.s && first?.db ? first : null;
    const db = ctx?.db ?? first;
    if (!db || typeof db.require !== "function" || Object.isFrozen(db)) return fn(...args);

    const proxy = Object.create(db);
    for (const method of ["require", "get"]) {
      Object.defineProperty(proxy, method, { value(kind, id) {
        const key = [method, kind, id].join(":");
        let result;
        try {
          result = db[method](kind, id);
        } catch (error) {
          overrides.set(key, { method, kind, id, error: error.message });
          throw error;
        }
        if (result !== baselineDef(db, kind, id)) {
          overrides.set(key, { method, kind, id, value: result });
        }
        return result;
      } });
    }
    if (!ctx) return fn(proxy, ...args.slice(1));
    ctx.db = proxy;
    try {
      return fn(...args);
    } finally {
      ctx.db = db;
    }
  }

  function capture(module, operation, fn, args) {
    const active = storage.getStore() ?? outsideCase;
    const calls = active.calls;
    // External callbacks are verified by the direct Godot cases.
    if (callbackOps.has(operation) || active.excludeAfterCallback) {
      if (callbackOps.has(operation) && !active.excluded.includes(operation)) active.excluded.push(operation);
      if (sourcePath.endsWith("/hooks.test.ts") && ["registerVerb", "onSignal"].includes(operation)) {
        active.excludeAfterCallback = true;
      }
      if (sourcePath.endsWith("/turn.test.ts") && operation === "onSignal") active.excludeAfterCallback = true;
      return fn(...args);
    }
    // The independent Dijkstra reference invokes stepCost at every edge. The
    // whole result and the corresponding fixture state are recorded below.
    if (sourcePath.endsWith("/perf.test.ts") && operation === "stepCost") return fn(...args);
    const call = { module, operation, args: encode(args), registered: registered.slice() };
    const overrides = new Map();
    const output = { args };
    let result;
    try {
      result = invoke(fn, args, overrides);
      output.result = result;
    } catch (error) {
      call.error = error.message;
      throw error;
    } finally {
      if (args[0]?.s && args[0]?.db) output.state = args[0].s;
      else if (args[0]?.rt && args[0]?.rng) output.state = args[0];
      if (operation === "reachable" && result && typeof result === "object") call.keys = Object.keys(result);
      if (overrides.size) call.lookups = encode([...overrides.values()]);
      call.output = encode(output);
      chargeBytes(call);
      calls.push(call);
    }
    return result;
  }

  globalThis.__rulesOracleLoaded = name => registered.push(name);
  globalThis.__rulesOracleTest = (name, fn) => {
    const recorded = { name, calls: [], excluded: [] };
    cases.push(recorded);
    return test(name, () => storage.run(recorded, fn));
  };
  globalThis.__rulesOracleImports = async (module, exportsPromise) => {
    const exports = await exportsPromise;
    return Object.fromEntries(Object.entries(exports).map(([name, value]) =>
      [name, globalThis.__rulesOracleWrap(module, name, value)]));
  };
  globalThis.__rulesOracleWrap = (module, operation, fn) => {
    if (typeof fn !== "function") return fn;
    if (operation === "evalCtxFor") {
      return (...args) => {
        const bindings = fn(...args);
        return {
          ref: path => capture(module, "evalCtxRef", (_, __, ___, key) => bindings.ref(key),
            [args[0], args[1], args[2], path]),
          hasTag: tag => capture(module, "evalCtxHasTag", (_, __, ___, key) => bindings.hasTag(key),
            [args[0], args[1], args[2], tag]),
        };
      };
    }
    return (...args) => capture(module, operation, fn, args);
  };

  registerHooks({
    load(url, context, nextLoad) {
      const loaded = nextLoad(url, context);
      const module = /\/src\/rules\/([^/]+)\.ts$/.exec(new URL(url).pathname)?.[1];
      if (url !== sourceURL && !sideEffects.has(module)) return loaded;
      const contents = typeof loaded.source === "string" ? loaded.source : Buffer.from(loaded.source).toString("utf8");
      if (url !== sourceURL) return { ...loaded, source: contents + `\nglobalThis.__rulesOracleLoaded("${module}");\n` };
      let importIndex = 0;
      const source = contents
        .replace(/\bimport\("([^"]+)"\)/g, (original, relative) => {
          const match = /\/src\/rules\/([^/]+)\.ts$/.exec(new URL(relative, url).pathname);
          return match ? 'globalThis.__rulesOracleImports("' + match[1] + '", ' + original + ')' : original;
        })
        .replace(/^import (?:\{\s*test\s*\}|test) from "node:test";/m, "const test = globalThis.__rulesOracleTest;")
        .replace(/^import\s+\{([^}]+)\}\s+from\s+"([^"]+)";/gm, (original, items, relative) => {
          if (!relative.startsWith(".")) return original;
          const uri = new URL(relative, url);
          const match = /\/src\/rules\/([^/]+)\.ts$/.exec(uri.pathname);
          if (!match) {
            // A core clone has a direct Godot counterpart and is used in these tests.
            if (!/\/src\/core\/clone-state\.ts$/.test(uri.pathname)) return original;
          }
          const module = match?.[1] ?? "core:clone_state";
          const symbol = "__rulesSource" + importIndex++;
          return `import * as ${symbol} from "${relative}";\n` + items.split(",").map(item => {
            const [name, alias = name] = item.trim().split(/\s+as\s+/);
            if (!name) return "";
            return `const ${alias} = globalThis.__rulesOracleWrap("${module}", "${name}", ${symbol}.${name});`;
          }).join("\n");
        });
      return { ...loaded, source };
    },
  });

  process.once("beforeExit", () => {
    if (process.exitCode) return;
    const included = outsideCase.calls.length ? [outsideCase, ...cases] : cases;
    const records = included.map(({ name, calls, excluded }) => ({ name, calls, excluded }));
    const bytes = writeOracle(sourcePath, reference.sha256, databases, records);
    const calls = cases.reduce((sum, row) => sum + row.calls.length, 0);
    console.log(`RULES_ORACLE ${sourcePath} cases=${cases.length} calls=${calls} bytes=${bytes}`);
  });
  return import(sourceURL);
}

async function main() {
  const [mode, ...args] = process.argv.slice(2);
  const files = [...sourceFiles(), auraOrderSource];
  if (mode && mode !== "--batch") {
    if (!files.includes(mode) || args.length > 1) throw new Error("unknown rules source test: " + mode);
    await recordSuite(mode, args[0]);
    return;
  }
  const selected = mode === "--batch" ? [...new Set(args)] : files;
  if (!selected.length || selected.some(file => !files.includes(file))) {
    throw new Error("--batch requires one or more known rules source tests");
  }
  const referencePath = makeReferenceCache();
  for (const [index, file] of selected.entries()) {
    console.log(`RULES_ORACLE_BEGIN ${index + 1}/${selected.length} ${file}`);
    const options = { encoding: "utf8", maxBuffer: 2 * 1024 * 1024, timeout: 180000, windowsHide: true };
    const argumentsForChild = ["--disable-warning=MODULE_TYPELESS_PACKAGE_JSON", "--max-old-space-size=512", script, file, referencePath];
    const run = spawnSync(process.execPath, argumentsForChild, options);
    if (run.status !== 0) {
      process.stderr.write((run.stdout ?? "") + (run.stderr ?? "") + String(run.error ?? ""));
      process.exitCode = 1;
      return;
    }
    const summary = run.stdout.split("\n").find(line => line.startsWith("RULES_ORACLE "));
    if (!summary) throw new Error(`missing recorder output: ${file}`);
    console.log(summary + " exit=0");
  }
}

await main();
