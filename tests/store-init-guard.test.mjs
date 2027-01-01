// Store.init: session guard, failure propagation, migration retry and preservation of user data.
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
  path.join(root, 'MrdsApp/entry/src/main/ets/service/Store.ets'),
  'utf8'
).replace(/\r\n/g, '\n');

function deferred() {
  let resolve;
  const promise = new Promise((res) => { resolve = res; });
  return { promise, resolve };
}

function loadStore(getPreferencesImpl) {
  const appStorage = new Map();
  const AppStorage = {
    setOrCreate(key, value) { appStorage.set(key, value); },
    get(key) { return appStorage.get(key); }
  };
  const deps = {
    '@kit.ArkData': { preferences: { getPreferences: getPreferencesImpl } },
    '@kit.AbilityKit': {},
    '@kit.BasicServicesKit': {},
    '../model/Models': {
      FavoriteRecord: class {},
      HistoryRecord: class {},
      PostItem: class {}
    },
    '../common/SiteConfig': {
      SiteConfig: { DEFAULT_BASE: 'https://example.invalid', OFFICIAL_LINES: [] }
    }
  };
  const context = {
    exports: {},
    require: (name) => deps[name] ?? {},
    console: { error() {}, warn() {}, info() {}, log() {} },
    AppStorage,
    Promise,
    JSON,
    Date,
    Map,
    Set,
    Array,
    Object,
    String,
    Number,
    Boolean,
    Math
  };
  vm.createContext(context);
  const js = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }
  }).outputText;
  vm.runInContext(js, context);
  return { Store: context.exports.Store, appStorage };
}

function createPrefStore(initial = {}) {
  const persistent = new Map(Object.entries(initial));
  let cached = null;
  let flushFailures = 0;
  let failReads = false;
  let failGet = false;

  function makePref() {
    const cache = new Map(persistent);
    return {
      getSync(key, fallback) {
        if (failReads && key === 'favorites') {
          throw new Error('read failed');
        }
        return cache.has(key) ? cache.get(key) : fallback;
      },
      async put(key, value) {
        cache.set(key, value);
      },
      async flush() {
        if (flushFailures > 0) {
          flushFailures--;
          throw new Error('flush failed');
        }
        persistent.clear();
        for (const [key, value] of cache.entries()) {
          persistent.set(key, value);
        }
      }
    };
  }

  return {
    persistent,
    getPreferences: async () => {
      if (failGet) {
        throw new Error('preferences unavailable');
      }
      if (cached === null) {
        cached = makePref();
      }
      return cached;
    },
    failNextFlushes(count = 1) { flushFailures = count; },
    setFailReads(value) { failReads = value; },
    setFailGet(value) { failGet = value; }
  };
}

test('Store.init returns false and does not publish when session expires before preferences resolve', async () => {
  const gate = deferred();
  const { Store, appStorage } = loadStore(() => gate.promise);
  let active = true;
  const initializing = Store.init({}, () => active);
  active = false;
  gate.resolve({ getSync: (k, d) => d, put: async () => undefined, flush: async () => undefined });
  assert.equal(await initializing, false);
  assert.equal(appStorage.get('storeReady'), undefined);
  assert.equal(appStorage.get('baseUrl'), undefined);
});

test('Store.init returns true and publishes storeReady for an active session', async () => {
  const pref = createPrefStore();
  const { Store, appStorage } = loadStore(pref.getPreferences);
  assert.equal(await Store.init({}, () => true), true);
  assert.equal(appStorage.get('storeReady'), true);
  assert.equal(appStorage.get('baseUrl'), 'https://example.invalid');
});

test('getPreferences failure propagates and recovers on retry', async () => {
  const pref = createPrefStore({ favorites: JSON.stringify([{ item: { id: 'a' }, savedAt: 1 }]) });
  pref.setFailGet(true);
  const { Store, appStorage } = loadStore(pref.getPreferences);
  assert.equal(await Store.init({}, () => true), false);
  assert.equal(appStorage.get('storeReady'), undefined);
  assert.equal(Store.favorites().length, 0);

  pref.setFailGet(false);
  assert.equal(await Store.init({}, () => true), true);
  assert.equal(appStorage.get('storeReady'), true);
  assert.equal(Store.favorites().length, 1);
});

test('migration flush failure aborts init and retry preserves existing favorites', async () => {
  const firstFavorite = { item: { id: 'a', title: 'A' }, savedAt: 1 };
  const persistentFavorites = JSON.stringify([firstFavorite]);
  const pref = createPrefStore({
    baseUrl: 'https://actual.example',
    favorites: persistentFavorites
  });
  pref.failNextFlushes(1);
  const { Store, appStorage } = loadStore(pref.getPreferences);

  assert.equal(await Store.init({}, () => true), false);
  assert.equal(appStorage.get('storeReady'), undefined);
  assert.equal(Store.favorites().length, 0);

  assert.equal(await Store.init({}, () => true), true);
  assert.equal(Store.favorites().length, 1);
  assert.equal(Store.favorites()[0].item.id, 'a');

  await Store.toggleFavorite({ id: 'b', title: 'B' });
  const saved = JSON.parse(pref.persistent.get('favorites'));
  assert.equal(saved.length, 2);
  assert.deepEqual(saved.map((entry) => entry.item.id).sort(), ['a', 'b']);
});

test('late read failure keeps previously loaded favorites in memory', async () => {
  const pref = createPrefStore({ favorites: JSON.stringify([{ item: { id: 'a' }, savedAt: 1 }]) });
  const { Store } = loadStore(pref.getPreferences);
  assert.equal(await Store.init({}, () => true), true);
  assert.equal(Store.favorites().length, 1);

  pref.setFailReads(true);
  assert.equal(await Store.init({}, () => true), false);
  assert.equal(Store.favorites().length, 1);
  assert.equal(Store.favorites()[0].item.id, 'a');
});
