// Public API roots named by the original source tests; constructors retain full graphs.
export const CAPTURE_POLICY = "natural-domain-constructor-and-direct-api/1";
const DIRECT = {
  "crew/crew": {
    "content/instantiate": ["instantiateMech"],
    "state/clock": ["clock"],
    "state/events": ["eventRef"],
    "state/ledger": ["checkLedger", "post"],
    "world/move": ["isDocked"],
  },
  "crew/debt": {
    "world/places": ["requirePlace"],
    "war/loc": ["placeAt", "placeLoc"],
    "state/clock": ["clock"],
    "state/events": ["eventRef"],
    "state/ledger": ["checkLedger", "foldBalances", "post"],
    "world/market": ["cmdTrade"],
    "time/commands": ["applyCommand"],
  },
  "crew/restraint": {
    "world/blight": ["rebuildBlightIndex"],
    "war/loc": ["placeAt"],
    "content/instantiate": ["instantiateMech"],
    "content/opseffect": ["applyOpsEffects", "stiffen"],
    "state/clock": ["clock"],
    "state/ledger": ["checkLedger", "post"],
    "state/events": ["eventRef"],
    "sortie/apply": ["applyBattleResult"],
    "time/commands": ["applyCommand"],
    "content/check": ["checkWorld"],
  },
  "crew/cockpit-growth": {
    "sortie/apply": ["applyBattleResult"],
    "content/instantiate": ["instantiateMech", "instantiatePerson"],
    "sortie/run": ["sortieBattleSetup"],
  },
  "contracts/contracts": {
    "state/ledger": ["checkLedger", "post"],
    "state/events": ["eventRef"],
    "world/actions": ["actionsDaily2"],
  },
  "contracts/board": {
    "world/places": ["requirePlace"],
    "text/render": ["render"],
  },
  "war/war": {
    "world/actors": ["actorsDaily2c", "actorsDaily3"],
    "world/blight": ["blightAt"],
    "world/patches": ["ensureCore"],
    "state/clock": ["clock"],
    "content/check": ["checkWorld"],
    "content/opseffect": ["applyOpsEffect"],
    "world/grid": ["findPath", "gridOf", "neighbors", "terrainAt"],
    "world/places": ["requirePlace", "worldRules"],
  },
  "war/rnd": {
    "world/places": ["requirePlace"],
    "content/check": ["checkWorld"],
    "content/opseffect": ["applyOpsEffect"],
    "content/instantiate": ["instantiateMech"],
    "state/clock": ["clock"],
    "world/market": ["cmdTrade"],
  },
  "war/merc": {
    "contracts/lifecycle": ["cmdAccept"],
    "content/instantiate": ["instantiateMech"],
    "state/ledger": ["checkLedger"],
    "sim/invariants": ["checkInvariants"],
    "sortie/validate": ["validateSortie"],
    "sortie/apply": ["applyBattleResult"],
    "sim/policies": ["merc"],
  },
};

export function capture_scope(key) {
  if (!Object.hasOwn(DIRECT,key)) throw new Error("unknown source capture scope "+key);
  const natural=key.split("/")[0];
  const direct=new Map(Object.entries(DIRECT[key]).map(([module,names])=>[module,new Set(names)]));
  direct.set("content/start",new Set(["newCampaign"]));
  return {area:natural, accepts(module,name) {
    return module.startsWith(natural+"/") || direct.get(module)?.has(name)===true;
  }, has_module(module) { return module.startsWith(natural+"/") || direct.has(module); }};
}
