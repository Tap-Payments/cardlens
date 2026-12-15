// Builds @tap-payments/cardlens and publishes it to npm, then commits, tags
// and pushes the release.
//
// The pushed tag is also the release of CardlensKit, the same version's Swift
// library for plain iOS apps: Swift Package Manager installs it from the tag.
// Nothing is published to CocoaPods trunk: it became read-only on 2 December
// 2026 and takes no new pods.
//
//   yarn release patch            0.2.0 → 0.2.1
//   yarn release minor            0.2.0 → 0.3.0
//   yarn release major            0.2.0 → 1.0.0
//   yarn release 0.3.0-beta.0     an exact version (a prerelease is published
//                                 under the `next` tag, not `latest`)
//   yarn release minor --dry-run  every step except publishing, committing
//                                 and pushing; the version bump is undone
//
// In order, stopping at the first failure:
//
//   1. Preflight: on main, nothing uncommitted, level with origin/main,
//      signed in to npm, the version not yet on npm, the tag not yet taken.
//   2. The checks every commit runs (format, lint, typecheck, test, README),
//      and CardlensKit's Swift tests on an iOS simulator.
//   3. The version goes into package.json (the podspec reads it from there)
//      and android/build.gradle (version, versionName, and versionCode + 1).
//      The package LICENSE is refreshed from the root one.
//   4. `npm pack --dry-run` builds the package (prepack) and lists the
//      tarball; the release stops if a required file is missing, a source
//      map or test slipped in, or a built file still imports cardlens-core.
//   5. `pod lib lint` on CardlensKit.podspec, so a podspec CocoaPods could
//      not install from the tag stops the release before anything is
//      published.
//   6. `npm publish`. npm asks for a one-time password here if your account
//      has two-factor authentication.
//   7. Commit "Package: <version>", tag v<version>, push both.
//
// If anything fails before the publish, the version bump is undone, so the
// tree is as it was. If the commit or push fails after a successful publish,
// the script says which commands are left to run by hand.

import { execFileSync } from 'node:child_process';
import { copyFileSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = fileURLToPath(new URL('..', import.meta.url));
const PACKAGE_DIR = join(ROOT, 'packages', 'cardlens');
const PACKAGE_JSON = join(PACKAGE_DIR, 'package.json');
const BUILD_GRADLE = join(PACKAGE_DIR, 'android', 'build.gradle');
const PACKAGE_LICENSE = join(PACKAGE_DIR, 'LICENSE');
const REPO = 'https://github.com/tap-payments/cardlens';
const KIT = 'CardlensKit';
const KIT_PODSPEC = `${KIT}.podspec`;
const BRANCH = 'main';

const REQUIRED_FILES = [
  'package.json',
  'README.md',
  'LICENSE',
  'Cardlens.podspec',
  'expo-module.config.json',
  'build/index.js',
  'build/index.d.ts',
  'build/core/index.js',
  'android/build.gradle',
  'models/ssd_ocr.tflite',
];

const args = process.argv.slice(2);
const dryRun = args.includes('--dry-run');
const bump = args.find((arg) => !arg.startsWith('--'));

if (bump == null) {
  fail('Say which version to release: yarn release <patch|minor|major|x.y.z> [--dry-run]');
}

const pkg = JSON.parse(readFileSync(PACKAGE_JSON, 'utf8'));

// `yarn release` runs this with npm_config_registry set to Yarn's mirror
// (registry.yarnpkg.com), which npm then uses for whoami, view and publish:
// whoami fails there and a publish would go to the wrong place. Every npm
// call below inherits the registry the package publishes to instead.
process.env.npm_config_registry = pkg.publishConfig?.registry ?? 'https://registry.npmjs.org/';
// CocoaPods (`pod lib lint`) warns on every call, and can fail, outside a
// UTF-8 locale.
process.env.LANG = 'en_US.UTF-8';
process.env.LC_ALL = 'en_US.UTF-8';
const current = pkg.version;
const next = nextVersion(current, bump);
const tag = `v${next}`;
const distTag = next.includes('-') ? 'next' : 'latest';

console.log(`\nReleasing ${pkg.name} ${current} → ${next}${dryRun ? ' (dry run)' : ''}\n`);

step('Preflight');
preflight();

step('Checks');
run('yarn', ['format:check']);
run('yarn', ['lint']);
run('yarn', ['typecheck']);
run('yarn', ['test']);
run('yarn', ['readme:check']);
runSwiftTests();

step(`Version ${next}`);
const originals = new Map([PACKAGE_JSON, BUILD_GRADLE, PACKAGE_LICENSE].map((f) => [f, read(f)]));
try {
  setVersion(next);
  copyFileSync(join(ROOT, 'LICENSE'), PACKAGE_LICENSE);
  run('yarn', ['format']);

  step('Build and check the tarball');
  checkTarball();

  step(`Lint ${KIT_PODSPEC}`);
  run('pod', ['lib', 'lint', KIT_PODSPEC]);

  if (dryRun) {
    step('Dry run: stopping before publish');
    run('npm', ['publish', '--dry-run', '--tag', distTag], { cwd: PACKAGE_DIR });
    restore(originals);
    console.log(`\n✅ Dry run passed. Nothing was published, committed or pushed.\n`);
    process.exit(0);
  }

  step(`Publish to npm (${distTag})`);
  run('npm', ['publish', '--tag', distTag], { cwd: PACKAGE_DIR });
} catch (error) {
  restore(originals);
  fail(`${error.message}\nThe version bump was undone; nothing was published.`);
}

step('Commit, tag and push');
const commitFiles = [PACKAGE_JSON, BUILD_GRADLE, PACKAGE_LICENSE].map((f) => f.slice(ROOT.length));
const leftover = [
  `git add ${commitFiles.join(' ')}`,
  `git commit -m "Package: ${next}"`,
  `git tag ${tag}`,
  `git push origin ${BRANCH} ${tag}`,
];
try {
  run('git', ['add', ...commitFiles]);
  run('git', ['commit', '-m', `Package: ${next}`]);
  run('git', ['tag', tag]);
  run('git', ['push', 'origin', BRANCH, tag]);
} catch (error) {
  fail(
    `${error.message}\n${pkg.name}@${next} IS published, but the release isn't recorded in git.` +
      `\nFinish it by hand (skip the steps that already ran):\n  ${leftover.join('\n  ')}`,
  );
}

console.log(`\n✅ Released ${pkg.name}@${next} and ${KIT} ${next}`);
console.log(`   npm:         https://www.npmjs.com/package/${pkg.name}/v/${next}`);
console.log(`   ${KIT}: ${REPO}, tag ${tag} (Swift Package Manager)\n`);

// --- Steps ------------------------------------------------------------------

function preflight() {
  // A dry run reports these as warnings, so a release can be tried before its
  // changes are committed. A real release stops on each.
  const problem = dryRun ? (message) => console.warn(`⚠️  ${message}`) : fail;

  const branch = output('git', ['rev-parse', '--abbrev-ref', 'HEAD']);
  if (branch !== BRANCH) problem(`Release from ${BRANCH}, not ${branch}.`);

  if (output('git', ['status', '--porcelain']) !== '') {
    problem('There are uncommitted changes. Commit or stash them first.');
  }

  run('git', ['fetch', '--quiet', 'origin', BRANCH, '--tags']);
  const local = output('git', ['rev-parse', 'HEAD']);
  const remote = output('git', ['rev-parse', `origin/${BRANCH}`]);
  if (local !== remote) problem(`${BRANCH} isn't level with origin/${BRANCH}. Pull or push first.`);

  if (output('git', ['tag', '--list', tag]) !== '') fail(`The tag ${tag} already exists.`);

  try {
    console.log(`npm user: ${output('npm', ['whoami'])}`);
  } catch {
    problem('Not signed in to npm. Run `npm login` first.');
  }

  const published = publishedVersions();
  if (published.includes(next)) fail(`${pkg.name}@${next} is already on npm.`);
}

// The versions of the package already on npm. A package that has never been
// published (the first release under a new name) makes `npm view` exit with
// E404, which means none, not a failure.
function publishedVersions() {
  try {
    return [JSON.parse(output('npm', ['view', pkg.name, 'versions', '--json']) || '[]')].flat();
  } catch (error) {
    if (`${error.stdout}${error.stderr}`.includes('E404')) return [];
    throw error;
  }
}

function runSwiftTests() {
  step('Swift tests');
  // CardlensKit uses UIKit, so its tests run on an iOS simulator, not with
  // `swift test` on the Mac. Any available iPhone will do; xcodebuild boots
  // it if it is off.
  const { devices } = JSON.parse(
    output('xcrun', ['simctl', 'list', 'devices', 'available', 'iPhone', '--json']),
  );
  const iPhone = Object.entries(devices)
    .filter(([runtime]) => runtime.includes('iOS'))
    .flatMap(([, list]) => list)
    .at(-1);
  if (iPhone == null) fail('No iPhone simulator is available for the Swift tests.');
  run('xcodebuild', ['test', '-scheme', KIT, '-destination', `id=${iPhone.udid}`, '-quiet']);
}

function setVersion(version) {
  pkg.version = version;
  writeFileSync(PACKAGE_JSON, `${JSON.stringify(pkg, null, 2)}\n`);

  let gradle = read(BUILD_GRADLE);
  const versionCode = Number(/versionCode (\d+)/.exec(gradle)?.[1]);
  if (!Number.isInteger(versionCode)) throw new Error('No versionCode in android/build.gradle.');
  gradle = replaceOnce(gradle, /^version = '[^']*'$/m, `version = '${version}'`);
  gradle = replaceOnce(gradle, /versionCode \d+/, `versionCode ${versionCode + 1}`);
  gradle = replaceOnce(gradle, /versionName "[^"]*"/, `versionName "${version}"`);
  writeFileSync(BUILD_GRADLE, gradle);
}

function checkTarball() {
  // prepack runs the build, so this builds the package as well as listing it.
  const json = output('npm', ['pack', '--dry-run', '--json'], { cwd: PACKAGE_DIR, stdio: 'pipe' });
  // npm prints the build's output first, then the JSON on its own lines.
  const start = json.search(/^\[\s*\{/m);
  if (start < 0) throw new Error('npm pack printed no file list.');
  const [packed] = JSON.parse(json.slice(start));
  const files = packed.files.map((file) => file.path);

  const missing = REQUIRED_FILES.filter((file) => !files.includes(file));
  if (missing.length > 0) throw new Error(`The tarball is missing: ${missing.join(', ')}`);

  const stray = files.filter((file) => /\.map$|\.test\./.test(file));
  if (stray.length > 0) throw new Error(`The tarball has files it shouldn't: ${stray.join(', ')}`);

  const importsCore = files.filter(
    (file) =>
      /^build\/.*\.(js|d\.ts)$/.test(file) &&
      /['"]cardlens-core['"]/.test(read(join(PACKAGE_DIR, file))),
  );
  if (importsCore.length > 0) {
    throw new Error(`These still import the private cardlens-core: ${importsCore.join(', ')}`);
  }

  console.log(
    `${packed.name}@${packed.version}: ${files.length} files, ` +
      `${(packed.size / 1024 / 1024).toFixed(1)} MB packed`,
  );
}

// --- Helpers ----------------------------------------------------------------

function nextVersion(version, how) {
  const [major, minor, patch] = version.split('-')[0].split('.').map(Number);
  if (how === 'patch') return `${major}.${minor}.${patch + 1}`;
  if (how === 'minor') return `${major}.${minor + 1}.0`;
  if (how === 'major') return `${major + 1}.0.0`;
  if (/^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$/.test(how)) return how;
  fail(`"${how}" isn't patch, minor, major or a version like 1.2.3.`);
}

function replaceOnce(text, pattern, replacement) {
  if (!pattern.test(text)) throw new Error(`No match for ${pattern} in android/build.gradle.`);
  return text.replace(pattern, replacement);
}

function restore(files) {
  for (const [file, content] of files) writeFileSync(file, content);
}

function read(file) {
  return readFileSync(file, 'utf8');
}

function run(command, commandArgs, options = {}) {
  console.log(`$ ${command} ${commandArgs.join(' ')}`);
  execFileSync(command, commandArgs, { cwd: ROOT, stdio: 'inherit', ...options });
}

function output(command, commandArgs, options = {}) {
  return execFileSync(command, commandArgs, {
    cwd: ROOT,
    stdio: ['ignore', 'pipe', 'pipe'],
    encoding: 'utf8',
    ...options,
  }).trim();
}

function step(title) {
  console.log(`\n▸ ${title}`);
}

function fail(message) {
  console.error(`\n❌ ${message}\n`);
  process.exit(1);
}
