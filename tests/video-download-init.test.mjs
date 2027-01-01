// VideoDownloadService.init async session guard: actual ArkTS source + mocked media manager.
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
  for (let i = 0; i < 8; i++) {
    await new Promise((resolve) => setImmediate(resolve));
  }
}

function loadService(managerPromise = null, api26 = true, managerFactory = null) {
  const appStorage = new Map();
  const logs = [];
  let managerCreateCalls = 0;
  const AppStorage = {
    setOrCreate(key, value) { appStorage.set(key, value); },
    get(key) { return appStorage.get(key); }
  };
  function createManager() {
    return {
      listeners: { progress: 0, status: 0 },
      handlers: { progress: null, status: null },
      offs: { progress: 0, status: 0 },
      addCalls: [],
      retainedProgress: null,
      setRequestTimeout() {},
      allowsCellularAccess() {},
      onProgressChange(cb) {
        this.listeners.progress++;
        this.handlers.progress = cb;
        this.retainedProgress = cb;
      },
      onStatusChange(cb) {
        this.listeners.status++;
        this.handlers.status = cb;
      },
      offProgressChange(cb) {
        if (this.handlers.progress === cb) {
          this.handlers.progress = null;
        }
        this.offs.progress++;
      },
      offStatusChange(cb) {
        if (this.handlers.status === cb) {
          this.handlers.status = null;
        }
        this.offs.status++;
      },
      addAVDownloadTask() {
        const id = 'task-' + (this.addCalls.length + 1);
        this.addCalls.push(id);
        return id;
      },
      getTaskCacheDirectory() { return ''; },
      getTaskStatus() { return 'running'; },
      getTaskProgress() { return 0; },
      pauseDownloadTask() {},
      resumeDownloadTask() {},
      removeDownloadTask() {}
    };
  }
  const manager = createManager();
  const resolvedManagerPromise = managerPromise || Promise.resolve(manager);
  const fileIo = {
    accessSync() { return false; },
    mkdirSync() {},
    readTextSync() { return '[]'; },
    writeTextSync() {},
    unlinkSync() {},
    async access() { throw new Error('missing'); },
    async readText() { return '[]'; },
    async open() { return { fd: 7 }; },
    async write() { return 0; },
    async close() {},
    async listFile() { return []; },
    async stat() { throw new Error('missing'); },
    async mkdir() {},
    async unlink() {},
    async rename() {},
    async copyFile() {},
    async rmdir() {}
  };
  const deps = {
    '@kit.MediaKit': {
      media: {
        createAVDownloaderManager: () => {
          managerCreateCalls++;
          return managerFactory ? managerFactory() : resolvedManagerPromise;
        },
        createMediaSourceWithUrl(url) {
          return { url };
        },
        AVDownloadTaskState: {}
      }
    },
    '@kit.CoreFileKit': { fileIo },
    '@kit.AbilityKit': {},
    '@kit.BasicServicesKit': {
      deviceInfo: { sdkApiVersion: api26 ? 26 : 20 }
    },
    '../net/HttpClient': { HttpClient: {} },
    '../common/HtmlUtil': { HtmlUtil: {} }
  };
  const context = {
    exports: {},
    require: (name) => deps[name] ?? {},
    console: {
      warn: (...args) => logs.push(args.join(' ')),
      error: (...args) => logs.push(args.join(' ')),
      info: (...args) => logs.push(args.join(' ')),
      log: (...args) => logs.push(args.join(' '))
    },
    AppStorage,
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
    manager,
    makeManager: createManager,
    appStorage,
    logs,
    managerCreateCalls: () => managerCreateCalls
  };
}

const fakeContext = { filesDir: '/data' };

test('invalid session during manager creation does not register listeners or become ready', async () => {
  const gate = deferred();
  const { Service, manager, appStorage } = loadService(gate.promise);
  let active = true;
  const initializing = Service.init(fakeContext, () => active);
  active = false;
  gate.resolve();
  const result = await initializing;
  assert.equal(result, false);
  assert.equal(Service.isReady(), false);
  assert.equal(manager.listeners.progress, 0);
  assert.equal(manager.listeners.status, 0);
  assert.equal(appStorage.get('downloadRev'), undefined);
});

test('active session completes manager setup and reports ready', async () => {
  const { Service, manager, logs } = loadService();
  const result = await Service.init(fakeContext, () => true);
  assert.equal(result, true);
  assert.equal(Service.isReady(), true);
  assert.equal(manager.listeners.progress, 1);
  assert.equal(manager.listeners.status, 1);
});

test('API 26 unavailable completes as unsupported without touching manager', async () => {
  const { Service, managerCreateCalls } = loadService(Promise.resolve({}), false);
  const result = await Service.init(fakeContext, () => true);
  assert.equal(result, true);
  assert.equal(Service.isSupported(), false);
  assert.equal(Service.isReady(), false);
  assert.equal(managerCreateCalls(), 0);
});

test('partial listener registration failure rolls back and old manager callbacks are ignored', async () => {
  const managers = [];
  const makeManager = (failStatus) => {
    const state = {
      listeners: { progress: 0, status: 0 },
      handlers: { progress: null, status: null },
      offs: { progress: 0, status: 0 },
      retainedProgress: null,
      setRequestTimeout() {},
      allowsCellularAccess() {},
      onProgressChange(cb) {
        this.listeners.progress++;
        this.handlers.progress = cb;
        this.retainedProgress = cb;
      },
      onStatusChange(cb) {
        if (failStatus) {
          throw new Error('status register failed');
        }
        this.listeners.status++;
        this.handlers.status = cb;
      },
      offProgressChange(cb) {
        if (this.handlers.progress === cb) {
          this.handlers.progress = null;
        }
        this.offs.progress++;
      },
      offStatusChange(cb) {
        if (this.handlers.status === cb) {
          this.handlers.status = null;
        }
        this.offs.status++;
      },
      pauseDownloadTask() {},
      resumeDownloadTask() {},
      removeDownloadTask() {}
    };
    managers.push(state);
    return state;
  };
  let attempt = 0;
  const { Service } = loadService(null, true, () => {
    attempt++;
    return Promise.resolve(makeManager(attempt === 1));
  });

  assert.equal(await Service.init(fakeContext, () => true), false);
  assert.equal(managers[0].listeners.progress, 1);
  assert.equal(managers[0].handlers.progress, null);
  assert.equal(managers[0].offs.progress, 1);

  assert.equal(await Service.init(fakeContext, () => true), true);
  const oldProgress = managers[0].retainedProgress;
  // Old handler was rolled back; even if the platform retained and invoked it, it must be ignored.
  const seen = [];
  Service.onProgress = (taskId, progress) => seen.push(['progress', taskId, progress]);
  oldProgress('task-1', 85);
  assert.deepEqual(seen, []);
  managers[1].handlers.progress('task-1', 85);
  assert.deepEqual(seen, [['progress', 'task-1', 85]]);
});

test('pump does not submit next video while unauthorized and resumeQueue continues after reauth', async () => {
  const env = loadService();
  let authorized = true;
  try {
    assert.equal(await env.Service.init(fakeContext, () => authorized), true);
    assert.equal(await env.Service.enqueue('v1', 'https://cdn.test/1.m3u8', 'One'), true);
    assert.equal(await env.Service.enqueue('v2', 'https://cdn.test/2.m3u8', 'Two'), true);
    const first = env.Service.taskOf('v1', 0);
    const second = env.Service.taskOf('v2', 0);
    assert.equal(first.status, 'running');
    assert.equal(second.status, 'queued');
    assert.equal(env.manager.addCalls.length, 1);

    authorized = false;
    env.manager.handlers.status(first.taskId, 'error');
    assert.equal(first.status, 'failed');
    assert.equal(second.status, 'queued');
    assert.equal(env.manager.addCalls.length, 1);

    authorized = true;
    env.Service.resumeQueue();
    assert.equal(second.status, 'running');
    assert.equal(env.manager.addCalls.length, 2);
  } finally {
    if (env.Service.timer >= 0) {
      clearInterval(env.Service.timer);
      env.Service.timer = -1;
    }
  }
});

test('late rejection from stale manager creation cannot clear newer ready manager', async () => {
  const oldGate = deferred();
  let calls = 0;
  let newerManager = null;
  let env = null;
  env = loadService(null, true, () => {
    calls++;
    if (calls === 1) {
      return oldGate.promise;
    }
    newerManager = env.makeManager();
    return Promise.resolve(newerManager);
  });
  try {
    const oldInit = env.Service.init(fakeContext, () => true);
    await flush();
    const newInit = env.Service.init(fakeContext, () => true);
    assert.equal(await newInit, true);
    assert.equal(env.Service.isReady(), true);
    assert.equal(env.Service.manager, newerManager);

    oldGate.reject(new Error('old manager creation failed'));
    assert.equal(await oldInit, false);
    assert.equal(env.Service.isReady(), true);
    assert.equal(env.Service.manager, newerManager);

    const seen = [];
    env.Service.onProgress = (taskId, progress) => seen.push([taskId, progress]);
    newerManager.retainedProgress('task-new', 85);
    assert.deepEqual(seen, [['task-new', 85]]);
    assert.equal(await env.Service.enqueue('after', 'https://cdn.test/after.m3u8', 'After'), true);
    assert.equal(newerManager.addCalls.length, 1);
  } finally {
    if (env.Service.timer >= 0) {
      clearInterval(env.Service.timer);
      env.Service.timer = -1;
    }
  }
});
