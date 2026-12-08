// Reference-test filesystem adapter only; never imported by native runtime.
import fs from 'node:fs';
import { syncBuiltinESMExports } from 'node:module';
import { resolve, join } from 'node:path';

const root = resolve(import.meta.dirname, '../../..');
const target = join(root, '.godot-tools', 'mcp-source-files');
function redirected(value) {
  if (typeof value !== 'string') return value;
  const normalized = value.replaceAll('\\', '/');
  const match = /^(?:[A-Za-z]:)?\/tmp\/(cx-mcp-(?:core|ops))(?:\/(.*))?$/.exec(normalized);
  return match ? join(target, match[1], match[2] ?? '') : value;
}
for (const name of ['mkdirSync', 'readFileSync', 'writeFileSync']) {
  const original = fs[name];
  fs[name] = function (path, ...args) { return original(redirected(path), ...args); };
}
syncBuiltinESMExports();
