import { strict as assert } from "node:assert";
import { mkdirSync, writeFileSync } from "node:fs";
import { hashLog } from "../../../../src/core/eventlog.ts";
import { main } from "../../../../src/sim/cli.ts";
import { formatProbe, probe } from "../../../../src/sim/probe.ts";
import { runBattle, scenarioToSetup } from "../../../../src/sim/run.ts";
import { db, trajectories } from "../../../../test/sim/helpers.ts";

import { encode_oracle_value } from "../value_codec.mjs";

const directory = new URL("./vectors/", import.meta.url);
mkdirSync(directory, { recursive: true });
const cli: string[] = [];
assert.equal(main(["--scenario", "scenario/skirmish-whitegloves", "--seed", "1", "--rounds", "3"], line => cli.push(line)), 0);
const opts = { n: 1, jobs: 1, rounds: 2 };
const probeOutput = await probe(db, ["frame/longspear-v4"], opts);
const measured: string[] = [];
const previousLog = console.log;
const previousArguments = process.argv.slice();
try {
  process.argv.splice(2, Infinity, "scenario/quarry-duel", "1");
  console.log = (line: string) => measured.push(line);
  await import("../../../../src/sim/measure.ts");
} finally {
  console.log = previousLog;
  process.argv.splice(0, Infinity, ...previousArguments);
}
const rift = "scenario/rift-edge-nest";
const run = runBattle({ db, sim: scenarioToSetup(db, rift, 1, { rounds: 3 }), seed: 1 });
const invariants = trajectories().map(({ seed, commands, states }) => ({ seed, commands, hash: hashLog(states.at(-1)!.log) }));
const outputs = {
  tools: { cli, probe: probeOutput, probeJson: JSON.stringify(probeOutput, null, 2), probeText: formatProbe(probeOutput), measured },
  "other-run": { rift: { commands: run.commands, hash: run.hash, stopped: run.stopped, rejected: run.rejected } },
  invariants,
};
for (const [name, value] of Object.entries(outputs)) {
  const text = JSON.stringify(encode_oracle_value(value), null, 2) + "\n";
  assert.ok(Buffer.byteLength(text) < 900_000, name);
  writeFileSync(new URL(name + ".json", directory), text);
}
console.log("sim supplement oracle: CLI / measure / probe / rift / 20 invariant command and hash trajectories");
