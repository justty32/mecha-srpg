// Source-oracle filesystem adapter: correct URL pathname on Windows, select fixture root.
// Never loaded by native gameplay or CLI tools.
import fs from 'node:fs';
import { syncBuiltinESMExports } from 'node:module';
import { resolve, join } from 'node:path';
import { pathToFileURL } from 'node:url';

const repo = resolve(import.meta.dirname, '../../..');
const source = join(repo, 'content/lore/check.ts');
const originalRoot = new URL(pathToFileURL(source)).pathname.replace(/\/check\.ts$/, '');
const target = resolve(process.env.MECHA_LORE_REFERENCE_ROOT ?? join(repo, 'content/lore'));
if (target !== repo && !target.startsWith(repo + '\\') && !target.startsWith(repo + '/')) {
  throw new Error('Lore source fixture root must stay inside repository');
}
for (const name of ['existsSync', 'readdirSync', 'readFileSync']) {
  const original = fs[name];
  fs[name] = function (path, ...args) {
    const normalized = typeof path === 'string' ? path.replaceAll('\\', '/') : path;
    const mapped = typeof normalized === 'string' && normalized.startsWith(originalRoot + '/')
      ? join(target, normalized.slice(originalRoot.length + 1)) : path;
    return original(mapped, ...args);
  };
}
syncBuiltinESMExports();
await import(pathToFileURL(source));
