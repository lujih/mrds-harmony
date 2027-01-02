// P1-02: stale VideoDownloadService restore must not overwrite newer window tasks.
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
const source = rawSource.replace(
  /^(\s*)@(ObservedV2|Trace|ComponentV2|Param|Require|Local|Monitor|Watch|Prop|State|StorageProp|Reusable)\b/gm,
  '$1'
);

function deferred() {
  let resolve;
  let reject;
  const promise = new Promise((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
}

async function flush() {
  for (let i = 0; i < 12; i++) {
    await new Promise((resolve) => setImmediate(resolve));
  }
}

function createManager() {
  return {
    listeners: { progress: 0, status: 0 },
    handlers: { progress: null, status: null },
    addCalls: [],
    setRequestTimeout() {},
    allowsCellularAccess() {},
    onProgressChange(cb) { this.listeners.progress++; this.handlers.progress = cb; },
    onStatusChange(cb) { this.listeners.status++; this.handlers.status = cb; },
    offProgressChange() {},
    offStatusChange() {},
    addAVDownloadTask() {
      const id = 'task-' + (this.addCalls.length + 1);
      this.addCalls.push(id);
      return id;
    },
    getTaskCacheDirectory() { return ''; },
    getTaskStatus() { throw new Error('unknown task'); },
    getTaskProgress() { return 0; },
    pauseDownloadTask() {},
    resumeDownloadTask() {},
    removeDownloadTask() {}
  };
}

function loadService({ initialTasks = [], accessHook = null, readTextHook = null } = {}) {
  const files = new Map();
  files.set('/data/videos/tasks.json', JSON.stringify(initialTasks));
  const fds = new Map();
  let nextFd = 1;
  const managers = [];
  const appStorage = new Map();
  const fsMock = {
    OpenMode: { READ_WRITE: 1, CREATE: 2, TRUNC: 4 },
    accessSync() { return false; },
    mkdirSync() {},
    async access(target) {
      if (accessHook) {
        return await accessHook(target, files);
      }
      if (files.has(target)) {
        return true;
      }
      throw new Error('missing');
    },
    async readText(target) {
      if (readTextHook) {
        const custom = await readTextHook(target, files);
        if (custom !== undefined) {
          return custom;
        }
      }
      if (!files.has(target)) {
        throw new Error('missing');
      }
      return files.get(target);
    },
    async open(target) {
      const fd = nextFd++;
      fds.set(fd, target);
      return { fd };
    },
    async write(fd, data) {
      files.set(fds.get(fd), String(data));
      return String(data).length;
    },
    async close() {},
    async listFile() { return []; },
    async stat() { throw new Error('missing'); },
    async mkdir() {},
    async unlink(target) { files.delete(target); },
    async rename() {},
    async copyFile() {},
    async rmdir() {}
  };
  const deps = {
    '@kit.MediaKit': {
      media: {
        AVDownloaderManager: class {},
        createAVDownloaderManager: async () => {
          const mgr = createManager();
          managers.push(mgr);
          return mgr;
        },
        createMediaSourceWithUrl(url) { return { url }; },
        AVDownloadTaskState: {}
      }
    },
    '@kit.CoreFileKit': { fileIo: fsMock },
    '@kit.AbilityKit': { common: {} },
    '@kit.BasicServicesKit': { deviceInfo: { sdkApiVersion: 26 } },
    '../net/HttpClient': { Fetched: class {}, HttpClient: {} },
    '../common/HtmlUtil': { HtmlUtil: {} }
  };
  const context = {
    exports: {},
    require: (name) => deps[name] ?? {},
    console: { warn() {}, error() {}, info() {}, log() {} },
    AppStorage: {
      setOrCreate(key, value) { appStorage.set(key, value); },
      get(key) { return appStorage.get(key); }
    },
    Promise,
    setTimeout,
    clearTimeout,
    setInterval,
    clearInterval,
    Date,
    Math,
    String,
    Number,
    Object,
    Array,
    Map,
    Set,
    JSON
  };
  vm.createContext(context);
  const js = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }
  }).outputText;
  vm.runInContext(js, context);
  return {
    Service: context.exports.VideoDownloadService,
    files,
    managers
  };
}

const fakeContext = { filesDir: '/data' };
const oldCompleted = {
  itemId: 'old-done', videoIndex: 0, videoTotal: 1, url: 'https://cdn/old.m3u8', title: 'Old',
  taskId: '', dir: '/data/videos/old-done', cache: '', status: 'completed', progress: 1, size: 2048,
  speedBps: 0, error: '', keyReady: true, createdAt: 10, updatedAt: 20, sampleBytes: 2048, sampleAt: 15
};

function stopTimer(Service) {
  if (Service.timer >= 0) {
    clearInterval(Service.timer);
    Service.timer = -1;
  }
}

test('stale completed-task recovery cannot delete a task saved by the new window', async () => {
  const accessStarted = deferred();
  const accessGate = deferred();
  let oldCheckSeen = false;
  const env = loadService({
    initialTasks: [oldCompleted],
    accessHook: async (target, files) => {
      if (target === '/data/videos/old-done' && !oldCheckSeen) {
        oldCheckSeen = true;
        accessStarted.resolve();
        await accessGate.promise;
        throw new Error('old directory missing');
      }
      if (files.has(target)) {
        return true;
      }
      throw new Error('missing');
    }
  });
  const { Service, files } = env;
  try {
    let activeA = true;
    const initA = Service.init(fakeContext, () => activeA);
    await accessStarted.promise;
    activeA = false;

    let activeB = true;
    assert.equal(await Service.init(fakeContext, () => activeB), true);
    await flush();
    assert.equal(Service.isReady(), true);
    assert.equal(Service.tasks.length, 0);
    assert.equal(await Service.enqueue('new-task', 'https://cdn/new.m3u8', 'New'), true);
    await flush();
    assert.equal(Service.tasks.length, 1);
    assert.equal(Service.tasks[0].itemId, 'new-task');
    assert.equal(JSON.parse(files.get('/data/videos/tasks.json')).length, 1);

    accessGate.resolve();
    assert.equal(await initA, false);
    await flush();
    assert.equal(Service.isReady(), true);
    assert.equal(Service.tasks.length, 1);
    assert.equal(Service.tasks[0].itemId, 'new-task');
    const persisted = JSON.parse(files.get('/data/videos/tasks.json'));
    assert.equal(persisted.length, 1);
    assert.equal(persisted[0].itemId, 'new-task');
  } finally {
    stopTimer(Service);
  }
});

test('stale task-index read cannot overwrite a task saved by the new window', async () => {
  const readStarted = deferred();
  const readGate = deferred();
  let firstTasksRead = true;
  const env = loadService({
    initialTasks: [],
    readTextHook: async (target, files) => {
      if (target === '/data/videos/tasks.json' && firstTasksRead) {
        firstTasksRead = false;
        const stale = files.get(target);
        readStarted.resolve();
        await readGate.promise;
        return stale;
      }
      return undefined;
    }
  });
  const { Service, files } = env;
  try {
    let activeA = true;
    const initA = Service.init(fakeContext, () => activeA);
    await readStarted.promise;
    activeA = false;

    let activeB = true;
    assert.equal(await Service.init(fakeContext, () => activeB), true);
    await flush();
    assert.equal(await Service.enqueue('fresh', 'https://cdn/fresh.m3u8', 'Fresh'), true);
    await flush();
    assert.equal(Service.tasks.length, 1);
    assert.equal(JSON.parse(files.get('/data/videos/tasks.json'))[0].itemId, 'fresh');

    readGate.resolve();
    assert.equal(await initA, false);
    await flush();
    assert.equal(Service.tasks.length, 1);
    assert.equal(Service.tasks[0].itemId, 'fresh');
    const persisted = JSON.parse(files.get('/data/videos/tasks.json'));
    assert.equal(persisted.length, 1);
    assert.equal(persisted[0].itemId, 'fresh');
  } finally {
    stopTimer(Service);
  }
});
