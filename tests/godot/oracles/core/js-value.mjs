import { writeFileSync } from "node:fs";
import { encode_oracle_value } from "../value_codec.mjs";

const object = { n: 1 };
const array = [1];
const values = [undefined, null, false, true, 0, -0, 1, -1, 0.5, NaN,
  Infinity, -Infinity, 9007199254740992, "1", "", object, object, { n: 1 }, array, array, [1]];
const matches = values.map(a => values.map(b => [a].includes(b)));
if (!matches[9][9] || !matches[4][5] || matches[15][17] || matches[3][6])
  throw new Error("SameValueZero source controls failed");
const output = { node: process.version, values: encode_oracle_value(values), matches };
writeFileSync(new URL("./js-value.json", import.meta.url), JSON.stringify(output) + "\n");
console.log("JS_VALUE_SOURCE", values.length, "values", values.length ** 2, "pairs");
