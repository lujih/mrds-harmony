// MemoryPolicy tests: execute the real ArkTS source via TypeScript transpile.
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const root = process.env.MRDS_PROJECT_ROOT || fileURLToPath(new URL('../', import.meta.url));
const sdkRoot = process.env.DEVECO_SDK_HOME ||
  path.join(process.env.DEVECO_STUDIO_HOME || 'D:\\DevEco Studio', 'sdk');
const tsCandidates = [
  process.env.DEVECO_TS_PATH,
  path.join(sdkRoot, 'default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'),
  'D:/DevEco Studio/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'
].filter(Boolean);
const tsPath = tsCandidates.find((candidate) => fs.existsSync(candidate));
if (!tsPath) {
  throw new Error('DevEco SDK TypeScript not found; set DEVECO_SDK_HOME or DEVECO_TS_PATH');
}
const ts = require(tsPath);
const source = fs.readFileSync(path.join(root, 'MrdsApp/entry/src/main/ets/common/MemoryPolicy.ets'), 'utf8')
  .replace(/\r\n/g, '\n');

function loadModule() {
  const context = { exports: {} };
  vm.createContext(context);
  const js = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }
  }).outputText;
  vm.runInContext(js, context);
  return context.exports;
}

const { MemoryCacheAction, MemoryPolicy } = loadModule();

test('API 24+ maps every known level explicitly', () => {
  const cases = [
    [0, MemoryCacheAction.TRIM_16MB],
    [1, MemoryCacheAction.TRIM_16MB],
    [2, MemoryCacheAction.RELEASE_ALL],
    [3, MemoryCacheAction.TRIM_16MB],
    [4, MemoryCacheAction.TRIM_16MB],
    [5, MemoryCacheAction.TRIM_8MB],
    [6, MemoryCacheAction.RELEASE_ALL]
  ];
  for (const [level, expected] of cases) {
    assert.equal(
      MemoryPolicy.decide(level, true),
      expected,
      `API 24+ level ${level} should map to ${expected}`
    );
  }
});

test('pre-API 24 only releases all at CRITICAL level 2', () => {
  for (const level of [0, 1, 2, 3, 4, 5, 6]) {
    const expected = level === 2 ? MemoryCacheAction.RELEASE_ALL : MemoryCacheAction.TRIM_16MB;
    assert.equal(
      MemoryPolicy.decide(level, false),
      expected,
      `pre-API 24 level ${level} should map to ${expected}`
    );
  }
});

test('unknown levels never release all on either system capability', () => {
  for (const api24Available of [true, false]) {
    for (const level of [7, 99]) {
      assert.equal(
        MemoryPolicy.decide(level, api24Available),
        MemoryCacheAction.TRIM_16MB,
        `level ${level}, api24Available=${api24Available} should trim 16MB`
      );
    }
  }
});
