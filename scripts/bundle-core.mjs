// Puts cardlens-core inside @tap-payments/cardlens's build, so the published
// package stands alone.
//
// cardlens-core is a private workspace: it is never published, and an npm
// install of @tap-payments/cardlens could not fetch it. So after `tsc` has
// built the package, this copies core's compiled output into build/core and
// points the package's imports of `cardlens-core` at it:
//
//   build/index.js     from 'cardlens-core'  →  from './core'
//   build/index.d.ts   (the same, so the published types resolve too)
//
// Run from packages/cardlens, after cardlens-core is built
// (turbo's `^build` guarantees that). Test files are left out.

import { cpSync, existsSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { join, relative } from 'node:path';

const BUILD = 'build';
const CORE_DIST = join('..', 'core', 'dist');
const TARGET = join(BUILD, 'core');
const SPECIFIER = /(from\s+|import\s*\(\s*|require\s*\(\s*)(['"])cardlens-core\2/g;

if (!existsSync(join(CORE_DIST, 'index.js'))) {
  console.error(`bundle-core: ${CORE_DIST} is missing. Build cardlens-core first.`);
  process.exit(1);
}

rmSync(TARGET, { recursive: true, force: true });
cpSync(CORE_DIST, TARGET, {
  recursive: true,
  filter: (source) => !/\.test\./.test(source),
});

let rewritten = 0;
for (const file of walk(BUILD)) {
  if (file.startsWith(TARGET) || !/\.(js|d\.ts)$/.test(file)) continue;
  const before = readFileSync(file, 'utf8');
  const after = before.replace(SPECIFIER, (_match, lead, quote) => {
    const path = relative(join(file, '..'), TARGET) || '.';
    return `${lead}${quote}${path.startsWith('.') ? path : `./${path}`}${quote}`;
  });
  if (after !== before) {
    writeFileSync(file, after);
    rewritten += 1;
  }
}

const left = walk(BUILD).filter(
  (file) => /\.(js|d\.ts)$/.test(file) && /['"]cardlens-core['"]/.test(readFileSync(file, 'utf8')),
);
if (left.length > 0) {
  console.error(`bundle-core: still importing cardlens-core:\n  ${left.join('\n  ')}`);
  process.exit(1);
}
console.log(`bundle-core: copied cardlens-core into ${TARGET}, rewrote ${rewritten} files`);

function walk(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    return entry.isDirectory() ? walk(path) : [path];
  });
}
