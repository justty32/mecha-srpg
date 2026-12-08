// 原版 Node 的成對比較及穩定次序，在有界 Unicode 樣本上交叉驗證。
import {writeFileSync} from "node:fs";

if (process.versions.icu !== "78.3" || Intl.Collator().resolvedOptions().locale !== "zh-TW") {
  throw Error("需要原 Windows Node ICU 78.3 / zh-TW");
}
const marks = ["\u0334","\u0327","\u0300","\u0301","\u0308","\u0345","\u0315","\u030c"];
const pairs = [];
const input = [];
for (const starter of ["a","u","e","\u03b1","\u0438","\u30ab","\u0f71","l·"]) {
  for (let i = 0; i < marks.length; i++) {
    const a = starter + marks[i] + marks[(i+3) % marks.length];
    const b = starter + marks[(i+3) % marks.length] + marks[i];
    const c = starter + marks[(i+5) % marks.length];
    pairs.push([a,b], [a,c]);
    input.push(a,b,c);
  }
}
const special = ["เก","กเ","ก่เ","เอก","ເກ","ກເ","\u0f73","\u0f71\u0f72","\u0f75",
  "\u00b7","l·","L·","l\u0387","i","I","İ","ı","Å","Æ","Ǻ","푹","𐐀","𐐨","豈","豈","嗌",
  "𫠝","𱍐","𲎰","\u{11f41}","\u{1e4ec}","\u{10d69}","\u{11383}","\u{1d15e}",
  "\u{10ffff}","\ufffe","\uffff","㏍","½","ﬃ","Ⓐ","a-A","a_A","a⁃A","aꟂ","a\u200cb"];
input.push(...special);
for (const a of special) {
  pairs.push([a,a.normalize("NFD")], [a,a+"\u200d"], [a+"α",a+"a"]);
}
for (const a of ["0","00","1","2","73","74","75","10233","10234","10235",
  "1042489","1042490","1042491","12000000","100000000","12345670000",
  "0".repeat(254)+"2", "1".repeat(254)+"09","8".repeat(255),"9".repeat(508)]) {
  const arabic = a.replace(/[0-9]/g, c=>String.fromCodePoint(0x660 + Number(c)));
  const neighbour = a.length < 19 ? (BigInt(a) + 1n).toString() : a+"1";
  pairs.push([a,arabic],[a,neighbour],[a,"0"+a],[a,a+"\u200d0"]);
  input.push(a,arabic,neighbour);
}
const modes = {};
for (const [name,compare] of Object.entries({
  default:(a,b)=>a.localeCompare(b),
  zh_hant:(a,b)=>a.localeCompare(b,"zh-Hant"),
  en_numeric:(a,b)=>a.localeCompare(b,"en",{numeric:true})
})) {
  modes[name] = {signs:pairs.map(([a,b])=>Math.sign(compare(a,b))),
    order:input.map((_,i)=>i).sort((a,b)=>compare(input[a],input[b]))};
}
writeFileSync(new URL("edge_vectors.json", import.meta.url), JSON.stringify({pairs,input,modes})+"\n");
console.log("COLLATION EDGE", pairs.length, input.length, Object.keys(modes).length);
