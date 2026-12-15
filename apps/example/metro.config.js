// The example runs @tap-payments/cardlens from its TypeScript source, so an
// edit to the library reloads like an edit to the app, with no build step.
//
// The published package has no source entry: its `exports` point at build/,
// where cardlens-core is bundled in. Set CARDLENS_FROM_BUILD=1 to run the
// example against that instead, the way an app installing it from npm does
// (run `yarn build` first).

const path = require('node:path');
const { getDefaultConfig } = require('expo/metro-config');

const config = getDefaultConfig(__dirname);

if (process.env.CARDLENS_FROM_BUILD !== '1') {
  const source = path.resolve(__dirname, '../../packages/cardlens/src/index.ts');
  const resolveRequest = config.resolver.resolveRequest;
  config.resolver.resolveRequest = (context, moduleName, platform) =>
    moduleName === '@tap-payments/cardlens'
      ? { type: 'sourceFile', filePath: source }
      : (resolveRequest ?? context.resolveRequest)(context, moduleName, platform);
}

module.exports = config;
