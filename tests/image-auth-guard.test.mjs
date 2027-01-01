// ImageLoader offline download authorization guard: disk read and internal retry stop after consent loss.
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
  path.join(root, 'MrdsApp/entry/src/main/ets/service/ImageLoader.ets'),
  'utf8'
).replace(/\r\n/g, '\n');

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

function loadImageLoader() {
  const calls = [];
  let requestImpl = async () => ({ responseCode: 500, result: '' });
  const http = {
    HttpDataType: { ARRAY_BUFFER: 0, STRING: 1 },
    AddressFamily: { ONLY_V4: 0 },
    RequestMethod: { GET: 'GET' },
    createHttp() {
      return {
        request(url) {
          calls.push(url);
          return requestImpl(url);
        },
        destroy() {}
      };
    }
  };
  const fileIo = {
    OpenMode: { READ_ONLY: 0, READ_WRITE: 2, CREATE: 4, TRUNC: 8 },
    async open() { throw new Error('not available in this test'); },
    async stat() { throw new Error('not available in this test'); },
    async read() { throw new Error('not available in this test'); },
    async close() {},
    async unlink() {},
    async write() { return 0; },
    async rename() {},
    accessSync() { return true; },
    mkdirSync() {}
  };
  const deps = {
    '@kit.NetworkKit': { connection: {}, http },
    '@kit.ImageKit': { image: {} },
    '@kit.CryptoArchitectureKit': { cryptoFramework: {} },
    '@kit.CoreFileKit': { fileIo },
    '@kit.AbilityKit': {},
    '@kit.BasicServicesKit': {},
    '../common/SiteConfig': {
      SiteConfig: {
        IMAGE_KEY: new Uint8Array(16),
        IMAGE_IV: new Uint8Array(16)
      }
    },
    './Store': {
      Store: {
        baseUrl: () => 'https://site.test',
        proxyEnabled: () => false
      }
    },
    './Diag': {
      Diag: {
        imageDownloadDone() {},
        imageLoadDone() {},
        imagePreloadDone() {},
        imageDecodeDone() {},
        imageNormalizeDone() {},
        imageMemHit() {},
        imageDiskHit() {},
        imageInflightJoin() {},
        imageNetworkLoad() {}
      }
    }
  };
  const context = {
    exports: {},
    require: (name) => deps[name] ?? {},
    console: { warn() {}, error() {}, info() {}, log() {} },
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
    Uint8Array,
    ArrayBuffer,
    JSON
  };
  vm.createContext(context);
  const js = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }
  }).outputText;
  vm.runInContext(js, context);
  const ImageLoader = context.exports.ImageLoader;
  ImageLoader.diskDir = '/cache';
  return {
    ImageLoader,
    calls,
    setRequestImpl(fn) {
      requestImpl = fn;
    }
  };
}

test('saveTo stops before download when authorization is lost while disk read is pending', async () => {
  const env = loadImageLoader();
  const diskGate = deferred();
  let readStarted = false;
  env.ImageLoader.readDisk = async () => {
    readStarted = true;
    return diskGate.promise;
  };
  let downloadCalls = 0;
  env.ImageLoader.download = async () => {
    downloadCalls++;
    return undefined;
  };
  let active = true;
  const saving = env.ImageLoader.saveTo('https://img.test/a', '/offline/a', () => active);
  await flush();
  assert.equal(readStarted, true);
  active = false;
  diskGate.resolve(undefined);
  assert.equal(await saving, false);
  assert.equal(downloadCalls, 0);
  assert.equal(env.calls.length, 0);
});

test('download internal retry stops after authorization loss on a failed attempt', async () => {
  const env = loadImageLoader();
  const gate = deferred();
  env.setRequestImpl(() => gate.promise);
  let active = true;
  const downloading = env.ImageLoader.download('https://img.test/retry', () => active);
  await flush();
  assert.equal(env.calls.length, 1);
  active = false;
  gate.reject(new Error('network failed'));
  assert.equal(await downloading, undefined);
  await new Promise((resolve) => setTimeout(resolve, 200));
  assert.equal(env.calls.length, 1);
});

test('download still retries normally while authorization remains valid', async () => {
  const env = loadImageLoader();
  let attempt = 0;
  env.setRequestImpl(async () => {
    attempt++;
    if (attempt === 1) {
      throw new Error('temporary failure');
    }
    return { responseCode: 200, result: new Uint8Array(700).buffer };
  });
  const result = await env.ImageLoader.download('https://img.test/ok', () => true);
  assert.ok(result instanceof ArrayBuffer);
  assert.equal(result.byteLength, 700);
  assert.equal(env.calls.length, 2);
});

test('cover load stops before download when authorization is lost while disk read is pending', async () => {
  const env = loadImageLoader();
  const diskGate = deferred();
  let readStarted = false;
  env.ImageLoader.readDisk = async () => {
    readStarted = true;
    return diskGate.promise;
  };
  let active = true;
  env.ImageLoader.setSessionGuard(() => active);
  const loading = env.ImageLoader.load('https://img.test/cover', 320);
  await flush();
  assert.equal(readStarted, true);
  active = false;
  diskGate.resolve(undefined);
  assert.equal(await loading, undefined);
  assert.equal(env.calls.length, 0);
});

test('cover load stops retries when old session expires during backoff after another window opens', async () => {
  const env = loadImageLoader();
  env.ImageLoader.readDisk = async () => undefined;
  let activeA = true;
  env.ImageLoader.setSessionGuard(() => activeA);
  env.setRequestImpl(async () => {
    throw new Error('temporary image failure');
  });
  const loading = env.ImageLoader.load('https://img.test/backoff', 320);
  await flush();
  assert.equal(env.calls.length, 1);
  // 窗口 B 已授权并替换全局 guard；旧请求捕获的 guardA 仍必须保持失效。
  activeA = false;
  env.ImageLoader.setSessionGuard(() => true);
  assert.equal(await loading, undefined);
  await new Promise((resolve) => setTimeout(resolve, 520));
  assert.equal(env.calls.length, 1);
});

test('new window does not join an old-window in-flight image load', async () => {
  const env = loadImageLoader();
  const oldRead = deferred();
  let readCalls = 0;
  env.ImageLoader.readDisk = async () => {
    readCalls++;
    return readCalls === 1 ? oldRead.promise : undefined;
  };
  let activeA = true;
  env.ImageLoader.setSessionGuard(() => activeA);
  env.setRequestImpl(async () => ({ responseCode: 200, result: new Uint8Array(700).buffer }));

  const loadingA = env.ImageLoader.load('https://img.test/shared', 320);
  await flush();
  assert.equal(env.calls.length, 0);

  activeA = false;
  const activeB = true;
  env.ImageLoader.setSessionGuard(() => activeB);
  const loadingB = env.ImageLoader.load('https://img.test/shared', 320);
  await flush();
  assert.equal(env.calls.length, 1);

  oldRead.resolve(undefined);
  await loadingA;
  await loadingB;
  assert.equal(env.calls.length, 1);
});
