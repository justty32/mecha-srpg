// 一次性測試期望值，以固定版本的原 Node localeCompare 生成。
import { readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
const location = new URL("./", import.meta.url);
const root = new URL("../../../../", location);
const frames = ["brinemother", "chainbreaker", "lotus", "plumed", "psychopomp",
  "rearguard", "riastrad", "serpenteater", "skybearer", "stormblade", "sunsnarer", "thunderoak"];
const names = frames.map(id => JSON.parse(readFileSync(
  new URL(`content/base/frames/ancient-${id}.json`, root), "utf8")).name);
const pairs = [["下","上"],["大","小"],["中","A"],["é","e\u0301"],["a","A"],
  ["éa","eb"],["Æ","AE"],["unit_2","unit-2"],["u2","u10"],["😀","中"],["\u00ad",""],
  ["a\u0301b", "a\u0300a"],["α","a"],["\u{2a700}","\u{31350}"]];
const advanced = [["e\u0301\u0327","e\u0327\u0301"],["각","각"],["Å","A\u030a"],
  ["l·","L·"],["เก","กเ"],["中2","中10"],["02","٢"],["a\u200db","ab"],
  ["😀","🫠"],["\u{323b0}","\u{323af}"],["０２","02"],["\u0378","\u0379"],
  ["2".repeat(255),"2".repeat(254)],["0".repeat(300)+"1","1"]];
const modes = [
  ["default", (a,b) => a.localeCompare(b)],
  ["zh_hant", (a,b) => a.localeCompare(b,"zh-Hant")],
  ["en_numeric", (a,b) => a.localeCompare(b,"en",{numeric:true})],
];
if (process.versions.icu !== "78.3" || Intl.Collator().resolvedOptions().locale !== "zh-TW")
  throw Error("需要原 Windows Node ICU 78.3 / zh-TW");
const out = {node:process.version, icu:process.versions.icu, unicode:process.versions.unicode,
  cldr:process.versions.cldr, locale:Intl.Collator().resolvedOptions().locale, names, modes:{}};
for (const [mode, cmp] of modes) {
  const signs = list => list.map(([a,b]) => [a,b,Math.sign(cmp(a,b))]);
  const input = ["é","e\u0301","a","A","2","02","２","２","a\u200d","a"];
  out.modes[mode] = {pairs:signs(pairs), advanced:signs(advanced), names:names.slice().sort(cmp),
    stable:input.map((s,i)=>({s,i})).sort((a,b)=>cmp(a.s,b.s)).map(x=>x.i), stableInput:input};
}
const output = fileURLToPath(new URL("vectors.json", location));
writeFileSync(output, JSON.stringify(out) + "\n");
console.log("COLLATION", process.version, process.versions.icu, names.length, pairs.length, advanced.length);
