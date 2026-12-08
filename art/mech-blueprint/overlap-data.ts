import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { loadBlueprint } from './build.ts';
import { planOverlapRules } from './layout.ts';
import type { OverlapIntent, OverlapRule } from './schema.ts';

const dataDirectory = new URL('./data/', import.meta.url);
const manifestName = 'overlaps.json';
const partName = /^[a-z]+$/;

type RuleRun = { part: string; count: number };
type OverlapData = {
  version?: string;
  revision?: string;
  provenance?: string;
  intents?: OverlapIntent[];
  rules: OverlapRule[];
};

async function readJson(directory: URL, file: string) {
  return JSON.parse(await readFile(new URL(file, directory), 'utf8'));
}

function rulePart(rule: OverlapRule): string {
  return rule.a.split('-', 1)[0]!;
}

function shardName(part: string): string {
  return `overlaps/${part}.json`;
}

export async function loadOverlapData(directory = dataDirectory): Promise<OverlapData> {
  const manifest = await readJson(directory, manifestName);
  if (Array.isArray(manifest)) return { rules: manifest };
  const { ruleRuns, ruleCount, ...data } = manifest;
  if (ruleRuns === undefined) {
    const rules = data.rules ?? data.overlaps;
    if (!Array.isArray(rules)) throw new Error('overlaps must be an array');
    return { ...data, rules };
  }
  if (!Array.isArray(ruleRuns) || !Number.isSafeInteger(ruleCount) || ruleCount < 0)
    throw new Error('Invalid overlap rule index');

  const shards = new Map<string, { rules: OverlapRule[]; offset: number }>();
  const rules: OverlapRule[] = [];
  const ids = new Set<string>();
  for (const run of ruleRuns as RuleRun[]) {
    if (typeof run?.part !== 'string' || !partName.test(run.part) ||
        !Number.isSafeInteger(run.count) || run.count <= 0)
      throw new Error('Invalid overlap rule run');
    let shard = shards.get(run.part);
    if (!shard) {
      const entries: OverlapRule[] = await readJson(directory, shardName(run.part));
      if (!Array.isArray(entries)) throw new Error(`Invalid overlap rule shard: ${run.part}`);
      shard = { rules: entries, offset: 0 };
      shards.set(run.part, shard);
    }
    const end = shard.offset + run.count;
    if (end > shard.rules.length) throw new Error(`Overlap rule shard is too short: ${run.part}`);
    for (const rule of shard.rules.slice(shard.offset, end)) {
      if (typeof rule?.id !== 'string' || typeof rule.a !== 'string' || rulePart(rule) !== run.part)
        throw new Error(`Invalid rule in overlap shard: ${run.part}`);
      if (ids.has(rule.id)) throw new Error(`Duplicate overlap rule: ${rule.id}`);
      ids.add(rule.id);
      rules.push(rule);
    }
    shard.offset = end;
  }
  if (rules.length !== ruleCount || [...shards.values()].some((s) => s.offset !== s.rules.length))
    throw new Error('Overlap rule index does not account for every rule');
  return { ...data, rules };
}

async function rebuildOverlapData(check: boolean) {
  const { version, revision, provenance, intents } = await readJson(dataDirectory, manifestName);
  const blueprint = await loadBlueprint();
  if (!Array.isArray(intents) || revision !== blueprint.design.revision)
    throw new Error('Overlap intents are missing or have a different blueprint revision');
  const generated = planOverlapRules(blueprint, intents);
  const shards = new Map<string, OverlapRule[]>();
  const ruleRuns: RuleRun[] = [];
  for (const rule of generated) {
    const part = rulePart(rule);
    if (!partName.test(part)) throw new Error(`Invalid overlap rule part: ${part}`);
    let shard = shards.get(part);
    if (!shard) {
      shard = [];
      shards.set(part, shard);
    }
    shard.push(rule);
    const previous = ruleRuns.at(-1);
    if (previous?.part === part) previous.count++;
    else ruleRuns.push({ part, count: 1 });
  }
  const outputs: [string, unknown][] = [...shards].map(([part, rules]) => [shardName(part), rules]);
  outputs.push([manifestName, { version, revision, provenance, intents, ruleCount: generated.length, ruleRuns }]);
  const serialized = outputs.map(([file, value]) => {
    const text = JSON.stringify(value, null, 2) + '\n';
    if (Buffer.byteLength(text) >= 1_000_000) throw new Error(`Overlap data file is too large: ${file}`);
    return [file, text] as const;
  });
  if (!check) await mkdir(new URL('overlaps/', dataDirectory), { recursive: true });
  for (const [file, text] of serialized) {
    const path = new URL(file, dataDirectory);
    if (!check) await writeFile(path, text);
    else if ((await readFile(path, 'utf8')).replaceAll('\r\n', '\n') !== text)
      throw new Error(`Regenerated overlap data differs: ${file}`);
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const mode = process.argv[2];
  if (mode !== '--write' && mode !== '--check')
    throw new Error('Pass --write to rebuild overlap data or --check to verify it');
  await rebuildOverlapData(mode === '--check');
}
