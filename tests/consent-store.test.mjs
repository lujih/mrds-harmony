// ConsentStore tests: execute the real ArkTS source with a cache-aware Preferences mock.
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
const source = fs.readFileSync(
  path.join(root, 'MrdsApp/entry/src/main/ets/service/ConsentStore.ets'),
  'utf8'
).replace(/\r\n/g, '\n');
const CURRENT = 'policy-current';

function loadConsentStore({ storedVersion = '', flushError = false, removeError = false } = {}) {
  const appStorage = new Map();
  const persistent = new Map([['privacyAcceptedVersion', storedVersion]]);
  const writes = [];
  let cachedPref = null;
  let flushCount = 0;
  let flushGate = null;

  function makePref() {
    const cache = new Map(persistent);
    return {
      getSync(key, fallback) {
        return cache.has(key) ? cache.get(key) : fallback;
      },
      async put(key, value) {
        writes.push([key, value]);
        cache.set(key, value);
      },
      async flush() {
        flushCount++;
        if (flushGate) {
          await flushGate.promise;
        }
        if (flushError) {
          throw new Error('flush failed');
        }
        persistent.clear();
        for (const [key, value] of cache.entries()) {
          persistent.set(key, value);
        }
      }
    };
  }

  const preferences = {
    async getPreferences() {
      if (cachedPref === null) {
        cachedPref = makePref();
      }
      return cachedPref;
    },
    async removePreferencesFromCache() {
      if (removeError) {
        throw new Error('remove cache failed');
      }
      cachedPref = null;
    }
  };
  const AppStorage = {
    setOrCreate(key, value) {
      appStorage.set(key, value);
    },
    get(key) {
      return appStorage.get(key);
    }
  };
  const deps = {
    '@kit.ArkData': { preferences },
    '@kit.AbilityKit': {},
    '../common/PrivacyPolicy': { PRIVACY_POLICY_VERSION: CURRENT }
  };
  const context = {
    exports: {},
    require: (name) => deps[name] ?? {},
    console: { warn() {}, error() {}, info() {} },
    AppStorage,
    Promise,
    setTimeout,
    clearTimeout
  };
  vm.createContext(context);
  const js = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }
  }).outputText;
  vm.runInContext(js, context);
  return {
    ConsentStore: context.exports.ConsentStore,
    appStorage,
    persistent,
    writes,
    flushCount: () => flushCount,
    setFlushGate(gate) {
      flushGate = gate;
    }
  };
}

const fakeContext = {};

test('matching stored version publishes accepted state', async () => {
  const { ConsentStore, appStorage } = loadConsentStore({ storedVersion: CURRENT });
  await ConsentStore.init(fakeContext);
  assert.equal(ConsentStore.isAccepted(), true);
  assert.equal(ConsentStore.acceptedPolicyVersion(), CURRENT);
  assert.equal(appStorage.get('privacyAccepted'), true);
});

test('missing or old version stays unaccepted after init', async () => {
  for (const version of ['', 'policy-old']) {
    const { ConsentStore, appStorage } = loadConsentStore({ storedVersion: version });
    await ConsentStore.init(fakeContext);
    assert.equal(ConsentStore.isAccepted(), false);
    assert.equal(appStorage.get('privacyAccepted'), false);
    assert.equal(appStorage.get('privacyAcceptedVersion'), '');
  }
});

test('accept persists before publishing current consent', async () => {
  const { ConsentStore, appStorage, writes, flushCount } = loadConsentStore();
  await ConsentStore.init(fakeContext);
  const ok = await ConsentStore.accept(fakeContext, CURRENT);
  assert.equal(ok, true);
  assert.equal(ConsentStore.isAccepted(), true);
  assert.deepEqual(writes, [['privacyAcceptedVersion', CURRENT]]);
  assert.equal(flushCount(), 1);
  assert.equal(appStorage.get('privacyAccepted'), true);
  assert.equal(appStorage.get('privacyAcceptedVersion'), CURRENT);
});

test('flush failure invalidates the cached instance and re-init stays unaccepted', async () => {
  const { ConsentStore, appStorage, persistent } = loadConsentStore({ storedVersion: '', flushError: true });
  await ConsentStore.init(fakeContext);
  const ok = await ConsentStore.accept(fakeContext, CURRENT);
  assert.equal(ok, false);
  assert.equal(ConsentStore.isAccepted(), false);
  assert.equal(appStorage.get('privacyAccepted'), false);
  assert.equal(persistent.get('privacyAcceptedVersion'), '');

  // Same process re-init: the failed put must not leak from the Preferences cache.
  await ConsentStore.init(fakeContext);
  assert.equal(ConsentStore.isAccepted(), false);
  assert.equal(appStorage.get('privacyAccepted'), false);
  assert.equal(persistent.get('privacyAcceptedVersion'), '');
});

test('init waits for in-flight accept and observes only the final persisted state', async () => {
  const { ConsentStore, appStorage, setFlushGate } = loadConsentStore();
  await ConsentStore.init(fakeContext);
  let release;
  setFlushGate({ promise: new Promise((resolve) => { release = resolve; }) });
  const accepting = ConsentStore.accept(fakeContext, CURRENT);
  const reiniting = ConsentStore.init(fakeContext);
  await Promise.resolve();
  assert.equal(appStorage.get('privacyAccepted'), false);
  release();
  const [ok] = await Promise.all([accepting, reiniting]);
  assert.equal(ok, true);
  assert.equal(ConsentStore.isAccepted(), true);
  assert.equal(appStorage.get('privacyAccepted'), true);
});

test('failed cache invalidation never trusts the stale in-memory value', async () => {
  const { ConsentStore, appStorage, persistent } = loadConsentStore({
    storedVersion: '',
    flushError: true,
    removeError: true
  });
  await ConsentStore.init(fakeContext);
  assert.equal(await ConsentStore.accept(fakeContext, CURRENT), false);
  assert.equal(ConsentStore.isAccepted(), false);
  assert.equal(appStorage.get('privacyAccepted'), false);

  await ConsentStore.init(fakeContext);
  assert.equal(ConsentStore.isAccepted(), false);
  assert.equal(appStorage.get('privacyAccepted'), false);
  assert.equal(persistent.get('privacyAcceptedVersion'), '');
});

test('wrong policy version is rejected without persistence', async () => {
  const { ConsentStore, writes } = loadConsentStore({ storedVersion: '' });
  await ConsentStore.init(fakeContext);
  const ok = await ConsentStore.accept(fakeContext, 'policy-other');
  assert.equal(ok, false);
  assert.equal(writes.length, 0);
  assert.equal(ConsentStore.isAccepted(), false);
});
