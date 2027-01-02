// 下载策略行为测试：转译实际 VideoDownloadService.ets（仅剥离 ArkUI 装饰器），
// 只 mock MediaKit / CoreFileKit / deviceInfo / 网络与解析依赖，验证 setWifiOnly 的
// “先应用系统策略、成功才提交并持久化；失败回滚旧策略并按需暂停任务”语义。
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
const rawSource = fs.readFileSync(
  path.join(root, 'MrdsApp/entry/src/main/ets/service/VideoDownloadService.ets'),
  'utf8'
).replace(/\r\n/g, '\n');
// 仅去掉装饰器 token，保留同一行的字段声明（如 `@Trace status: string = 'queued';`）。
const source = rawSource.replace(
  /^(\s*)@(ObservedV2|Trace|ComponentV2|Param|Require|Local|Monitor|Watch|Prop|State|StorageProp|Reusable)\b/gm,
  '$1'
);
assert.ok(!/@(ObservedV2|Trace)\b/.test(source), 'decorators should be stripped before transpile');

async function flush() {
  for (let i = 0; i < 6; i++) {
    await new Promise((resolve) => setImmediate(resolve));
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

function loadService() {
  const appStorage = makeAppStorage();
  const logs = [];
  const files = { opens: [], writes: [], closes: 0, failOpen: false, store: new Map() };
  const fsMock = {
    OpenMode: { READ_WRITE: 1, CREATE: 2, TRUNC: 4 },
    async access(filePath) {
      if (!files.store.has(filePath)) {
        throw new Error('access failed');
      }
      return true;
    },
    async readText(filePath) {
      if (!files.store.has(filePath)) {
        throw new Error('read failed');
      }
      return files.store.get(filePath);
    },
    async open(filePath, mode) {
      if (files.failOpen) {
        throw new Error('open failed');
      }
      files.opens.push([filePath, mode]);
      return { fd: 7 };
    },
    async write(fd, data) {
      files.writes.push([fd, data]);
    },
    async close() {
      files.closes++;
    }
  };
  const deps = {
    '@kit.MediaKit': { media: { AVDownloaderManager: class AVDownloaderManager {} } },
    '@kit.CoreFileKit': { fileIo: fsMock },
    '@kit.AbilityKit': { common: {} },
    '@kit.BasicServicesKit': {
      deviceInfo: { sdkApiVersion: 26, apiAvailable: () => true }
    },
    '../net/HttpClient': { Fetched: class Fetched {}, HttpClient: {} },
    '../common/HtmlUtil': { HtmlUtil: {} }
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
    isFinite,
    setTimeout,
    clearTimeout
  };
  vm.createContext(context);
  const js = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }
  }).outputText;
  vm.runInContext(js, context);
  const Service = context.exports.VideoDownloadService;
  Service.rootDir = 'vdlroot';
  return { Service, Download: context.exports.VideoDownload, appStorage, logs, files };
}

function makeManager() {
  const manager = {
    calls: [],
    failCount: 0,
    allowsCellularAccess(allow) {
      manager.calls.push(allow);
      if (manager.failCount > 0) {
        manager.failCount--;
        throw new Error('allowsCellularAccess failed');
      }
    }
  };
  return manager;
}

test('default policy is wifi-only and turning it off applies cellular access before committing', async () => {
  const { Service, appStorage, files } = loadService();
  const manager = makeManager();
  Service.manager = manager;
  assert.equal(Service.getWifiOnly(), true);
  const rev0 = Service.rev;

  const ok = Service.setWifiOnly(false);
  assert.equal(ok, true);
  assert.deepEqual(manager.calls, [true]);
  assert.equal(Service.getWifiOnly(), false);
  assert.equal(Service.getLastMessage(), '已允许蜂窝网络下载');
  assert.equal(Service.rev, rev0 + 1);
  assert.equal(appStorage.get('downloadWifiOnly'), false);
  assert.equal(appStorage.get('downloadRev'), rev0 + 1);

  await flush();
  assert.equal(files.opens.length, 1);
  assert.ok(files.opens[0][0].endsWith('settings.json'));
  assert.deepEqual(JSON.parse(files.writes[0][1]), { wifiOnly: false });
  assert.equal(files.closes, 1);
});

test('re-enabling wifi-only calls allowsCellularAccess(false) and persists the new state', async () => {
  const { Service, appStorage, files } = loadService();
  const manager = makeManager();
  Service.manager = manager;
  assert.equal(Service.setWifiOnly(false), true);
  assert.equal(Service.setWifiOnly(true), true);
  assert.deepEqual(manager.calls, [true, false]);
  assert.equal(Service.getWifiOnly(), true);
  assert.equal(Service.getLastMessage(), '已开启仅 Wi-Fi 下载');
  assert.equal(appStorage.get('downloadWifiOnly'), true);
  await flush();
  assert.equal(files.opens.length, 2);
  assert.deepEqual(JSON.parse(files.writes[files.writes.length - 1][1]), { wifiOnly: true });
});

test('failed wifi-only enforcement rolls back, keeps previous state and pauses downloads', async () => {
  const { Service, appStorage, files } = loadService();
  const manager = makeManager();
  Service.manager = manager;
  assert.equal(Service.setWifiOnly(false), true);
  await flush();
  const opensBefore = files.opens.length;
  const revBefore = Service.rev;

  manager.failCount = 1;
  const ok = Service.setWifiOnly(true);
  assert.equal(ok, false);
  // 目标值 true（不允许蜂窝）失败 → 回滚调用 allowsCellularAccess(!previous)=true。
  assert.deepEqual(manager.calls, [true, false, true]);
  assert.equal(Service.getWifiOnly(), false);
  assert.equal(Service.batchPaused, true);
  assert.equal(Service.getLastMessage(), '仅 Wi-Fi 策略应用失败，已暂停下载任务');
  assert.equal(Service.rev, revBefore + 1);
  assert.equal(appStorage.get('downloadWifiOnly'), false);
  await flush();
  assert.equal(files.opens.length, opensBefore);
});

test('failed disabling survives rollback failure and keeps the wifi-only policy', async () => {
  const { Service } = loadService();
  const manager = makeManager();
  Service.manager = manager;
  manager.failCount = 2;
  const ok = Service.setWifiOnly(false);
  assert.equal(ok, false);
  assert.deepEqual(manager.calls, [true, false]);
  assert.equal(Service.getWifiOnly(), true);
  assert.equal(Service.batchPaused, false);
  assert.equal(Service.getLastMessage(), '网络下载策略应用失败，已保留原设置');
});

test('without a manager the preference still commits and persists', async () => {
  const { Service, files } = loadService();
  const ok = Service.setWifiOnly(false);
  assert.equal(ok, true);
  assert.equal(Service.getWifiOnly(), false);
  assert.equal(Service.getLastMessage(), '已允许蜂窝网络下载');
  await flush();
  assert.equal(files.opens.length, 1);
  assert.deepEqual(JSON.parse(files.writes[0][1]), { wifiOnly: false });
});

test('settings write failure is logged without breaking the applied policy', async () => {
  const { Service, logs, files } = loadService();
  const manager = makeManager();
  Service.manager = manager;
  files.failOpen = true;
  const ok = Service.setWifiOnly(false);
  assert.equal(ok, true);
  assert.equal(Service.getWifiOnly(), false);
  await flush();
  assert.equal(logs.some((line) => line.includes('[VDL] settings persist failed')), true);
});

test('task snapshots contain plain persisted fields and no V2 proxy __ob_* keys', async () => {
  const { Service, Download } = loadService();
  const t = new Download();
  t.itemId = 'item-1';
  t.videoIndex = 0;
  t.videoTotal = 1;
  t.url = 'https://cdn.example/v.m3u8';
  t.title = 'demo';
  t.status = 'completed';
  t.progress = 1;
  t.size = 1234;
  t.error = '';
  t.keyReady = true;
  t.createdAt = 100;
  t.updatedAt = 200;
  Service.tasks = [t];

  const parsed = JSON.parse(Service.serializeTasks());
  assert.equal(parsed.length, 1);
  const row = parsed[0];
  const expected = ['itemId', 'videoIndex', 'videoTotal', 'url', 'title', 'taskId', 'dir', 'cache',
    'status', 'progress', 'size', 'speedBps', 'error', 'keyReady', 'createdAt', 'updatedAt',
    'sampleBytes', 'sampleAt'];
  for (const key of expected) {
    assert.equal(key in row, true, 'missing field ' + key);
  }
  assert.equal(row.status, 'completed');
  assert.equal(row.progress, 1);
  assert.equal(row.size, 1234);
  assert.equal(row.keyReady, true);
  assert.equal(Object.keys(row).some((key) => key.startsWith('__ob_')), false);
});

test('load restores a well-formed task row with its status, progress and keyReady', async () => {
  const { Service, files } = loadService();
  const row = {
    itemId: 'ok-1', videoIndex: 1, videoTotal: 2, url: 'https://cdn.example/v.m3u8', title: 'ok',
    taskId: '', dir: 'vdlroot/ok-1-v2', cache: '', status: 'completed', progress: 1, size: 2048,
    speedBps: 0, error: '', keyReady: true, createdAt: 10, updatedAt: 20, sampleBytes: 2048, sampleAt: 15
  };
  files.store.set('vdlroot/tasks.json', JSON.stringify([row]));
  Service.tasks = await Service.load(() => true, 0);
  assert.equal(Service.tasks.length, 1);
  const t = Service.tasks[0];
  assert.equal(t.status, 'completed');
  assert.equal(t.videoIndex, 1);
  assert.equal(t.videoTotal, 2);
  assert.equal(t.size, 2048);
  assert.equal(t.progress, 1);
  assert.equal(t.keyReady, true);
});

test('rows written with V2 proxy keys are healed from their persisted directory instead of being dropped', async () => {
  const { Service, files } = loadService();
  const proxyRow = {
    itemId: 'legacy-1', videoIndex: 0, videoTotal: 1, url: 'https://cdn.example/v.m3u8', title: 'legacy',
    taskId: '1', dir: 'vdlroot/legacy-1', cache: '',
    __ob_status: 'failed', __ob_progress: 1, __ob_size: 0, __ob_error: 'x',
    createdAt: 100, updatedAt: 200
  };
  const emptyRow = { itemId: 'legacy-2', url: 'https://cdn.example/other.m3u8', dir: '' };
  files.store.set('vdlroot/tasks.json', JSON.stringify([proxyRow, emptyRow]));
  Service.tasks = await Service.load(() => true, 0);
  assert.equal(Service.tasks.length, 2);
  const healed = Service.tasks[0];
  assert.equal(healed.itemId, 'legacy-1');
  assert.equal(healed.status, 'completed');
  assert.equal(healed.dir, 'vdlroot/legacy-1');
  assert.equal(healed.progress, 0);
  assert.equal(healed.keyReady, false);
  // 没有持久目录、也没有可识别状态的旧记录回到排队态，由 recover/pump 决定重试或失败。
  assert.equal(Service.tasks[1].status, 'queued');
});
