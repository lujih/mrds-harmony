// Store 行为测试：转译实际 Store.ets，仅替换 Preferences / AppStorage / SiteConfig。
// 覆盖串行事务：写盘失败回滚、失败后队列继续、并发写入顺序、批量删除单事务、反序列化过滤。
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
const source = fs.readFileSync(path.join(root, 'MrdsApp/entry/src/main/ets/service/Store.ets'), 'utf8')
  .replace(/\r\n/g, '\n');
const DEFAULT_BASE = 'https://base.example';

class MockPreferences {
  constructor(seed = {}) {
    this.data = new Map(Object.entries(seed));
    this.puts = [];
    this.putFailures = 0;
    this.flushFailures = 0;
    this.flushAttempts = 0;
    this.flushes = 0;
  }

  getSync(key, def) {
    return this.data.has(key) ? this.data.get(key) : def;
  }

  async put(key, value) {
    if (this.putFailures > 0) {
      this.putFailures--;
      throw new Error('put failed');
    }
    this.puts.push([key, value]);
    this.data.set(key, value);
  }

  async flush() {
    this.flushAttempts++;
    if (this.flushFailures > 0) {
      this.flushFailures--;
      throw new Error('flush failed');
    }
    this.flushes++;
  }
}

function makeAppStorage() {
  const map = new Map();
  return {
    map,
    get(key) {
      return map.get(key);
    },
    setOrCreate(key, value) {
      map.set(key, value);
    }
  };
}

function loadStore({ seed = {}, getPreferences } = {}) {
  const pref = new MockPreferences(seed);
  const appStorage = makeAppStorage();
  const logs = [];
  const deps = {
    '@kit.ArkData': {
      preferences: {
        getPreferences: getPreferences || (async () => pref)
      }
    },
    '@kit.AbilityKit': { common: {} },
    '@kit.BasicServicesKit': { BusinessError: class BusinessError extends Error {} },
    '../model/Models': {},
    '../common/SiteConfig': {
      SiteConfig: {
        DEFAULT_BASE,
        OFFICIAL_LINES: ['https://one.example', 'https://two.example']
      }
    }
  };
  const context = {
    exports: {},
    require: (name) => deps[name] ?? {},
    console: {
      info(...args) {
        logs.push(args.join(' '));
      },
      warn(...args) {
        logs.push(args.join(' '));
      },
      error(...args) {
        logs.push(args.join(' '));
      }
    },
    AppStorage: appStorage,
    Promise,
    Date,
    String,
    Number,
    Math,
    Object,
    Array,
    Set,
    Map,
    JSON,
    Error,
    TypeError,
    RegExp,
    isFinite
  };
  vm.createContext(context);
  const js = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }
  }).outputText;
  vm.runInContext(js, context);
  return { Store: context.exports.Store, pref, AppStorage: appStorage, logs };
}

function post(id, extra = {}) {
  return {
    id,
    url: 'u/' + id,
    title: 'T-' + id,
    cover: '',
    author: '',
    dateText: '',
    dateIso: '',
    categories: '',
    badge: '',
    ...extra
  };
}

function idsOf(records) {
  // vm 上下文内创建的数组与宿主数组原型不同，deepStrictEqual 前转成宿主数组。
  return Array.from(records, (r) => r.item.id);
}

test('init filters corrupt records, defaults missing fields and restores consent version', async () => {
  const mixedFavs = JSON.stringify([
    { item: { id: 'ok1', title: 'T1' }, savedAt: 111 },
    null,
    { savedAt: 2 },
    { item: null, savedAt: 3 },
    { item: { title: 'no id' } },
    { item: { id: 42 } },
    'garbage',
    { item: { id: 'ok2', url: 'u2', title: 5, cover: null }, savedAt: 'bad' }
  ]);
  const mixedHist = '[' + JSON.stringify({ item: { id: 'h1' }, viewedAt: 555 }) +
    ',{"item":{"id":""}},{"item":{"id":"h2"},"viewedAt":"x"},7]';
  const mixedSearches = JSON.stringify(['alpha', 5, null, 'alpha', '', 'beta']);
  const { Store, AppStorage } = loadStore({
    seed: {
      favorites: mixedFavs,
      history: mixedHist,
      searches: mixedSearches,
      privacyAcceptedVersion: 1,
      ageAccepted: true,
      baseUrl: 'https://old.example'
    }
  });
  await Store.init({});

  const favs = Store.favorites();
  assert.deepEqual(idsOf(favs), ['ok1', 'ok2']);
  assert.equal(favs[0].item.title, 'T1');
  assert.equal(favs[0].savedAt, 111);
  assert.equal(favs[0].item.url, '');
  assert.equal(favs[0].item.cover, '');
  assert.equal(favs[0].item.categories, '');
  assert.equal(favs[1].item.title, '');
  assert.equal(favs[1].item.cover, '');
  assert.equal(favs[1].savedAt, 0);

  const hist = Store.history();
  assert.deepEqual(idsOf(hist), ['h1', 'h2']);
  assert.equal(hist[0].viewedAt, 555);
  assert.equal(hist[1].viewedAt, 0);
  assert.deepEqual(Array.from(Store.searchHistory()), ['alpha', 'beta']);

  assert.equal(Store.privacyAcceptedVersion(), 1);
  assert.equal(AppStorage.get('ageAccepted'), true);
  assert.equal(AppStorage.get('baseUrl'), 'https://old.example');
  assert.equal(AppStorage.get('storeReady'), true);
});

test('legacy business version never overwrites ConsentStore string privacy version', async () => {
  for (const seed of [{ privacyAcceptedVersion: 0 }, { privacyAcceptedVersion: 1 }]) {
    const { Store, AppStorage } = loadStore({ seed });
    AppStorage.setOrCreate('privacyAcceptedVersion', '2026-12-29.1');
    assert.equal(await Store.init({}), true);
    assert.equal(AppStorage.get('privacyAcceptedVersion'), '2026-12-29.1');
    assert.equal(typeof AppStorage.get('privacyAcceptedVersion'), 'string');
    assert.equal(Store.privacyAcceptedVersion(), seed.privacyAcceptedVersion);
    assert.equal(AppStorage.get('legacyPrivacyAcceptedVersion'), seed.privacyAcceptedVersion);
    await Store.acceptPrivacy(seed.privacyAcceptedVersion);
    assert.equal(AppStorage.get('privacyAcceptedVersion'), '2026-12-29.1');
  }
});

test('malformed persisted JSON falls back to empty collections without throwing', async () => {
  const { Store, AppStorage } = loadStore({
    seed: { favorites: '{bad', history: '{"not":"array"}', later: 'null', searches: '42' }
  });
  await Store.init({});
  assert.deepEqual(Array.from(Store.favorites()), []);
  assert.deepEqual(Array.from(Store.history()), []);
  assert.deepEqual(Array.from(Store.laterList()), []);
  assert.deepEqual(Array.from(Store.searchHistory()), []);
  assert.equal(AppStorage.get('storeReady'), true);
});

test('preferences open failure returns false without publishing storeReady or overwriting data', async () => {
  const { Store, AppStorage, logs } = loadStore({
    getPreferences: async () => {
      throw new Error('open failed');
    }
  });
  assert.equal(await Store.init({}), false);
  assert.equal(AppStorage.get('storeReady'), undefined);
  assert.equal(AppStorage.get('baseUrl'), undefined);
  assert.equal(AppStorage.get('ageAccepted'), undefined);
  assert.equal(Store.privacyAcceptedVersion(), 0);
  assert.equal(logs.some((line) => line.includes('Store.init failed')), true);
});

test('toggleFavorite commits memory and storeRev only after a successful flush', async () => {
  const { Store, pref, AppStorage } = loadStore();
  await Store.init({});
  const rev0 = AppStorage.get('storeRev');
  const added = await Store.toggleFavorite(post('a'));
  assert.equal(added, true);
  assert.equal(Store.isFavorite('a'), true);
  assert.equal(AppStorage.get('storeRev'), rev0 + 1);
  const saved = JSON.parse(pref.getSync('favorites', '[]'));
  assert.equal(saved.length, 1);
  assert.equal(saved[0].item.id, 'a');

  const removed = await Store.toggleFavorite(post('a'));
  assert.equal(removed, false);
  assert.equal(Store.isFavorite('a'), false);
  assert.equal(AppStorage.get('storeRev'), rev0 + 2);
  assert.equal(pref.getSync('favorites', ''), '[]');
});

test('flush failure rolls back favorites snapshot, memory and storeRev', async () => {
  const { Store, pref, AppStorage } = loadStore();
  await Store.init({});
  await Store.toggleFavorite(post('keep'));
  const rev0 = AppStorage.get('storeRev');
  const raw0 = pref.getSync('favorites', '');
  pref.flushFailures = 1;
  await assert.rejects(() => Store.toggleFavorite(post('drop')), /flush failed/);
  assert.equal(Store.isFavorite('drop'), false);
  assert.equal(Store.isFavorite('keep'), true);
  assert.equal(AppStorage.get('storeRev'), rev0);
  assert.equal(pref.getSync('favorites', ''), raw0);

  // 队列未被失败的写入毒化，后续事务照常执行。
  await Store.toggleFavorite(post('after'));
  assert.equal(Store.isFavorite('after'), true);
  assert.equal(AppStorage.get('storeRev'), rev0 + 1);
});

test('put failure does not commit favorites and restores previous snapshot', async () => {
  const { Store, pref, AppStorage } = loadStore();
  await Store.init({});
  await Store.toggleFavorite(post('keep'));
  const rev0 = AppStorage.get('storeRev');
  const raw0 = pref.getSync('favorites', '');
  pref.putFailures = 1;
  await assert.rejects(() => Store.toggleFavorite(post('drop')), /put failed/);
  assert.equal(Store.isFavorite('drop'), false);
  assert.deepEqual(idsOf(Store.favorites()), ['keep']);
  assert.equal(AppStorage.get('storeRev'), rev0);
  assert.equal(pref.getSync('favorites', ''), raw0);
});

test('concurrent favorite writes serialize and keep every item', async () => {
  const { Store, pref, AppStorage } = loadStore();
  await Store.init({});
  const rev0 = AppStorage.get('storeRev');
  const results = await Promise.all([
    Store.toggleFavorite(post('a')),
    Store.toggleFavorite(post('b')),
    Store.toggleFavorite(post('c'))
  ]);
  assert.deepEqual(results, [true, true, true]);
  assert.deepEqual(idsOf(Store.favorites()).sort(), ['a', 'b', 'c']);
  assert.equal(AppStorage.get('storeRev'), rev0 + 3);
  const saved = JSON.parse(pref.getSync('favorites', '[]'));
  assert.equal(saved.length, 3);
});

test('a failed queued write does not block the next queued favorite write', async () => {
  const { Store, pref } = loadStore();
  await Store.init({});
  pref.flushFailures = 1;
  const first = Store.toggleFavorite(post('a'));
  const second = Store.toggleFavorite(post('b'));
  await assert.rejects(first, /flush failed/);
  await second;
  assert.equal(Store.isFavorite('a'), false);
  assert.equal(Store.isFavorite('b'), true);
  assert.deepEqual(idsOf(Store.favorites()), ['b']);
  assert.deepEqual(idsOf(JSON.parse(pref.getSync('favorites', '[]'))), ['b']);
});

test('removeFavorites and clearFavorites are single transactions with rollback', async () => {
  const { Store, pref, AppStorage } = loadStore();
  await Store.init({});
  await Store.toggleFavorite(post('a'));
  await Store.toggleFavorite(post('b'));
  await Store.toggleFavorite(post('c'));
  const rev0 = AppStorage.get('storeRev');

  const attempts0 = pref.flushAttempts;
  await Store.removeFavorites(['a', 'c']);
  assert.equal(pref.flushAttempts - attempts0, 1);
  assert.deepEqual(idsOf(Store.favorites()), ['b']);
  assert.equal(AppStorage.get('storeRev'), rev0 + 1);

  const raw0 = pref.getSync('favorites', '');
  pref.flushFailures = 1;
  await assert.rejects(() => Store.clearFavorites(), /flush failed/);
  assert.deepEqual(idsOf(Store.favorites()), ['b']);
  assert.equal(pref.getSync('favorites', ''), raw0);
  assert.equal(AppStorage.get('storeRev'), rev0 + 1);

  await Store.clearFavorites();
  assert.deepEqual(Array.from(Store.favorites()), []);
  assert.equal(pref.getSync('favorites', ''), '[]');
  assert.equal(AppStorage.get('storeRev'), rev0 + 2);
});

test('addHistory dedupes, moves to front and caps at 200 entries', async () => {
  const seedHist = [];
  for (let i = 0; i < 200; i++) {
    seedHist.push({ item: { id: 'h' + i }, viewedAt: i });
  }
  const { Store, pref } = loadStore({ seed: { history: JSON.stringify(seedHist) } });
  await Store.init({});
  assert.equal(Store.history().length, 200);

  await Store.addHistory(post('new'));
  assert.equal(Store.history().length, 200);
  assert.equal(Store.history()[0].item.id, 'new');
  assert.equal(Store.history()[199].item.id, 'h198');

  await Store.addHistory(post('h100'));
  assert.equal(Store.history().length, 200);
  assert.equal(Store.history()[0].item.id, 'h100');
  assert.equal(Store.history().filter((r) => r.item.id === 'h100').length, 1);
  assert.equal(JSON.parse(pref.getSync('history', '[]')).length, 200);
});

test('addSearch trims, dedupes and caps at 12 entries; blank input is ignored', async () => {
  const { Store, pref } = loadStore({ seed: { searches: JSON.stringify(['alpha', 'beta']) } });
  await Store.init({});
  const puts0 = pref.puts.length;
  await Store.addSearch('   ');
  assert.equal(pref.puts.length, puts0);

  await Store.addSearch('  beta ');
  assert.deepEqual(Array.from(Store.searchHistory()), ['beta', 'alpha']);

  for (let i = 0; i < 15; i++) {
    await Store.addSearch('w' + i);
  }
  const searches = Store.searchHistory();
  assert.equal(searches.length, 12);
  assert.equal(searches[0], 'w14');
  assert.equal(new Set(searches).size, 12);
  assert.deepEqual(JSON.parse(pref.getSync('searches', '[]')), Array.from(searches));
});

test('applyResolvedRoute commits baseUrl and customBase together and rolls both back', async () => {
  const { Store, pref, AppStorage } = loadStore({
    seed: { baseUrl: 'https://old.example', customBase: 'https://custom.example' }
  });
  await Store.init({});
  assert.equal(Store.customLine(), 'https://custom.example');

  await Store.applyResolvedRoute('https://new.example', true);
  assert.equal(AppStorage.get('baseUrl'), 'https://new.example');
  assert.equal(Store.customLine(), '');
  assert.equal(pref.getSync('baseUrl', ''), 'https://new.example');
  assert.equal(pref.getSync('customBase', 'x'), '');

  await Store.setCustomLine('https://custom2.example');
  const rev0 = AppStorage.get('storeRev');
  pref.flushFailures = 1;
  await assert.rejects(() => Store.applyResolvedRoute('https://bad.example', true), /flush failed/);
  assert.equal(AppStorage.get('baseUrl'), 'https://new.example');
  assert.equal(Store.customLine(), 'https://custom2.example');
  assert.equal(pref.getSync('baseUrl', ''), 'https://new.example');
  assert.equal(pref.getSync('customBase', ''), 'https://custom2.example');
  assert.equal(AppStorage.get('storeRev'), rev0);
});

test('setProxy writes all three fields atomically and restores them on flush failure', async () => {
  const { Store, pref, AppStorage } = loadStore();
  await Store.init({});
  await Store.setProxy(true, '10.0.0.2', 8080);
  assert.equal(AppStorage.get('proxyEnabled'), true);
  assert.equal(AppStorage.get('proxyHost'), '10.0.0.2');
  assert.equal(AppStorage.get('proxyPort'), 8080);
  assert.equal(pref.getSync('proxyHost', ''), '10.0.0.2');

  pref.flushFailures = 1;
  await assert.rejects(() => Store.setProxy(false, '10.0.0.9', 9999), /flush failed/);
  assert.equal(AppStorage.get('proxyEnabled'), true);
  assert.equal(AppStorage.get('proxyHost'), '10.0.0.2');
  assert.equal(AppStorage.get('proxyPort'), 8080);
  assert.equal(pref.getSync('proxyEnabled', null), true);
  assert.equal(pref.getSync('proxyHost', ''), '10.0.0.2');
  assert.equal(pref.getSync('proxyPort', 0), 8080);
});

test('preference setters publish to AppStorage only after persistence succeeds', async () => {
  const { Store, pref, AppStorage } = loadStore();
  await Store.init({});

  pref.flushFailures = 1;
  await assert.rejects(() => Store.setBase('https://never.example'), /flush failed/);
  assert.equal(AppStorage.get('baseUrl'), DEFAULT_BASE);
  assert.equal(Store.baseUrl(), DEFAULT_BASE);
  await Store.setBase('https://next.example');
  assert.equal(AppStorage.get('baseUrl'), 'https://next.example');

  pref.putFailures = 1;
  await assert.rejects(() => Store.acceptPrivacy(1), /put failed/);
  assert.equal(Store.privacyAcceptedVersion(), 0);
  await Store.acceptPrivacy(1);
  assert.equal(Store.privacyAcceptedVersion(), 1);
  assert.equal(pref.getSync('privacyAcceptedVersion', 0), 1);

  pref.flushFailures = 1;
  await assert.rejects(() => Store.setPrivacyProtect(false), /flush failed/);
  assert.equal(Store.privacyProtectEnabled(), true);
  await Store.setPrivacyProtect(false);
  assert.equal(Store.privacyProtectEnabled(), false);
});
