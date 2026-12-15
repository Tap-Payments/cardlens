// Generates packages/cardlens/README.md, the README npm shows,
// from the root README.
//
//   node scripts/readme.mjs          write it
//   node scripts/readme.mjs --check  fail if it is out of date
//
// The root README is for the repository: the package's documentation plus how
// to work on it. The package README is the same documentation without the
// contributing part, which is everything between the repo-only markers (each
// on a line of its own). It also has to work on npm, where only the package
// folder exists, so links to repository files become GitHub links, and links
// to a heading that was cut point at the root README on GitHub.
//
// npm doesn't render Mermaid. A diagram goes between github-only markers,
// followed by an npm-only HTML comment holding a plain-text version:
//
//   <!-- github-only:start -->
//   ```mermaid … ```
//   <!-- github-only:end -->
//   <!-- npm-only
//   ```text … ```
//   -->
//
// GitHub shows the diagram and hides the comment; npm gets the text. A
// Mermaid block left anywhere else fails the generator.

import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const REPO = 'https://github.com/tap-payments/cardlens';
const root = fileURLToPath(new URL('..', import.meta.url));
const source = `${root}README.md`;
const target = `${root}packages/cardlens/README.md`;

const GITHUB_START = '<!-- github-only:start -->';
const GITHUB_END = '<!-- github-only:end -->';
const NPM_START = '<!-- npm-only';
const NPM_END = '-->';
const START = '<!-- repo-only:start -->';
const END = '<!-- repo-only:end -->';

const CONTRIBUTING = `## 🛠️ Contributing

Issues and pull requests are welcome. How to set up the repository, run the
example app and where each kind of change goes are in the
[repository README](${REPO}#-contributing).
`;

const GENERATED = `<!-- Generated from the repository's root README by scripts/readme.mjs. Edit that file, not this one. -->\n\n`;

function withoutRepoOnly(text) {
  const lines = text.split('\n');
  const out = [];
  let inside = false;
  for (const line of lines) {
    if (line.trim() === START) {
      if (inside) throw new Error(`Nested ${START}`);
      inside = true;
      out.push(CONTRIBUTING);
    } else if (line.trim() === END) {
      if (!inside) throw new Error(`${END} without ${START}`);
      inside = false;
    } else if (!inside) {
      out.push(line);
    }
  }
  if (inside) throw new Error(`${START} is never closed`);
  return out.join('\n');
}

function forNpm(text) {
  const out = [];
  let mode = 'both';
  for (const line of text.split('\n')) {
    const trimmed = line.trim();
    if (mode === 'both' && trimmed === GITHUB_START) mode = 'github';
    else if (mode === 'github' && trimmed === GITHUB_END) mode = 'both';
    else if (mode === 'both' && trimmed === NPM_START) mode = 'npm';
    else if (mode === 'npm' && trimmed === NPM_END) mode = 'both';
    else if (mode !== 'github') out.push(line);
  }
  if (mode !== 'both') throw new Error(`A ${mode}-only block is never closed`);
  if (out.some((line) => line.trim() === '```mermaid')) {
    throw new Error('A Mermaid block outside github-only markers would show as code on npm');
  }
  return out.join('\n');
}

// The id GitHub (and npm) give a heading.
function slug(heading) {
  return heading
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\- _]/gu, '')
    .replace(/ /g, '-');
}

function headingIds(text) {
  const ids = new Set();
  let fenced = false;
  for (const line of text.split('\n')) {
    if (line.startsWith('```')) fenced = !fenced;
    const match = !fenced && /^#{1,6} (.+)$/.exec(line);
    if (match) ids.add(slug(match[1]));
  }
  return ids;
}

function withAbsoluteLinks(text) {
  const ids = headingIds(text);
  return text.replace(/\]\(([^)\s]+)\)/g, (link, href) => {
    if (/^[a-z]+:/i.test(href)) return link;
    if (href.startsWith('#')) return ids.has(href.slice(1)) ? link : `](${REPO}${href})`;
    return `](${REPO}/blob/main/${href.replace(/^\.\//, '')})`;
  });
}

const readme =
  GENERATED +
  withAbsoluteLinks(forNpm(withoutRepoOnly(readFileSync(source, 'utf8')))).replace(
    /\n{3,}/g,
    '\n\n',
  );

if (process.argv.includes('--check')) {
  if (readFileSync(target, 'utf8') !== readme) {
    console.error('packages/cardlens/README.md is out of date. Run `yarn readme`.');
    process.exit(1);
  }
} else {
  writeFileSync(target, readme);
}
