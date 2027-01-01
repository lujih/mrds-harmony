// OfflineService authorization guard: pause before each image and resume only after re-authorization.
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
  path.join(root, 'MrdsApp/entry/src/main/ets/service/OfflineService.ets'),
  'utf8'
).replace(/\r\n/g, '\n');

function deferred() {
  let resolve;
  const promise = new Promise((res) => { resolve = res; });
  return { promise, resolve };
}

async function flush() {
  for (let i = 0; i < 8; i++) {
    await new Promise((resolve) => setImmediate(resolve));
  }
}

function loadOffline() {
  const appStorage = new Map();
  const savedUrls = [];
  let firstSave = deferred();
  const saveTo = (url) => {
    savedUrls.push(url);
    if (savedUrls.length === 1) {
      return firstSave.promise;
    }
    return Promise.resolve(true);
  };
  const ImageLoader = { saveTo };
  const AppStorage = {
    setOrCreate(key, value) { appStorage.set(key, value); },
    get(key) { return appStorage.get(key); }
  };
  const fileIo = {
    accessSync() { return false; },
    mkdirSync() {},
    openSync() { return { fd: 1 }; },
    writeSync() {},
    closeSync() {},
    unlinkSync() {},
    renameSync() {},
    listDirSync() { return []; }
  };
  const deps = {
    '@kit.CoreFileKit': { fileIo },
    '@kit.AbilityKit': {},
    '../model/Models': {
      ContentBlock: class {},
      PostDetail: class {},
      PostItem: class {}
    },
    './ImageLoader': { ImageLoader }
  };
  const context = {
    exports: {},
    require: (name) => deps[name] ?? {},
    console: { warn() {}, error() {}, info() {}, log() {} },
    AppStorage,
    Promise,
    setTimeout,
    clearTimeout,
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
  const Service = context.exports.OfflineService;
  Service.dir = '/offline';
  Service.cleanupJobDir = () => {};
  Service.writeText = () => {};
  Service.persist = () => {};
  Service.removeDir = () => {};
  return {
    Service,
    savedUrls,
    resolveFirstSave: () => firstSave.resolve(true),
    resetFirstSave: () => { firstSave = deferred(); }
  };
}

test('authorization loss after first image pauses before second and resumes from clean attempt', async () => {
  const env = loadOffline();
  let authorized = true;
  env.Service.setAuthorizationGuard(() => authorized);
  const job = {
    item: { id: 'post-1', title: 'Post', cover: 'https://img/a' },
    detail: {
      cover: 'https://img/a',
      blocks: [{ kind: 'image', src: 'https://img/b' }]
    },
    status: 'queued',
    done: 0,
    total: 2,
    attempts: 0,
    token: 1
  };
  env.Service.queue = [job];
  env.Service.tokenSeq = 1;
  env.Service.resumePending();
  await flush();
  assert.deepEqual(env.savedUrls, ['https://img/a']);

  // Window/session became unauthorized while the first image was in flight.
  authorized = false;
  env.resolveFirstSave();
  await flush();
  assert.equal(env.Service.queue.length, 1);
  assert.equal(job.status, 'queued');
  assert.deepEqual(env.savedUrls, ['https://img/a']);

  // Re-authorization resumes the same queued job and reaches the second image.
  authorized = true;
  env.Service.resumePending();
  await flush();
  assert.equal(env.Service.queue.length, 0);
  assert.equal(job.status, 'done');
  assert.deepEqual(env.savedUrls, ['https://img/a', 'https://img/a', 'https://img/b']);
});
