// 图片磁盘缓存维护行为测试：转译实际 ImageLoader.ets，用内存文件系统替代 fileIo，
// 验证“写入不再每次全目录扫描、超上限才单飞清理、降到低水位、失败不污染估算”。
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
const MB = 1024 * 1024;
const DIR = '/cache/img';
const PREFIX = DIR + '/';

async function flush() {
  for (let i = 0; i < 10; i++) {
    await new Promise((resolve) => setImmediate(resolve));
  }
}

function makeMemoryFs() {
  const files = new Map();
  const dirs = new Set([DIR]);
  const fds = new Map();
  let fdSeq = 0;
  let clock = 1000;
  const state = {
    files,
    listFileCalls: 0,
    statCalls: 0,
    unlinkCalls: [],
    openCalls: [],
    failOpen: false,
    listGate: null,
    nextMtime() {
      clock++;
      return clock;
    }
  };
  const api = {
    OpenMode: { READ_ONLY: 0, WRITE_ONLY: 1, READ_WRITE: 2, CREATE: 4, TRUNC: 8 },
    accessSync(target) {
      return dirs.has(target) || files.has(target);
    },
    mkdirSync(target) {
      dirs.add(target);
    },
    async listFile(dir) {
      state.listFileCalls++;
      if (state.listGate !== null) {
        const gate = state.listGate;
        state.listGate = null;
        await gate.promise;
      }
      const names = [];
      for (const filePath of files.keys()) {
        if (filePath.startsWith(dir + '/') && !filePath.slice(dir.length + 1).includes('/')) {
          names.push(filePath.slice(dir.length + 1));
        }
      }
      return names;
    },
    async stat(target) {
      state.statCalls++;
      const entry = files.get(target);
      if (entry === undefined) {
        throw new Error('stat failed');
      }
      return {
        size: entry.size,
        mtime: entry.mtime,
        isFile: () => true,
        isDirectory: () => false
      };
    },
    async unlink(target) {
      state.unlinkCalls.push(target);
      if (!files.has(target)) {
        throw new Error('unlink failed');
      }
      files.delete(target);
    },
    async open(target) {
      state.openCalls.push(target);
      if (state.failOpen) {
        throw new Error('open failed');
      }
      const fd = ++fdSeq;
      fds.set(fd, { path: target, size: 0 });
      files.set(target, { size: 0, mtime: state.nextMtime() });
      return { fd };
    },
    async write(fd, chunk) {
      const record = fds.get(fd);
      if (record === undefined) {
        throw new Error('bad fd');
      }
      const bytes = chunk.byteLength;
      record.size += bytes;
      files.get(record.path).size = record.size;
      return bytes;
    },
    async close(file) {
      fds.delete(file.fd);
    },
    async rename(from, to) {
      const entry = files.get(from);
      if (entry === undefined) {
        throw new Error('rename failed');
      }
      files.delete(from);
      files.set(to, { size: entry.size, mtime: state.nextMtime() });
    }
  };
  const mock = {
    api,
    state,
    seed(name, size, mtime) {
      files.set(PREFIX + name, { size, mtime });
    },
    holdNextList() {
      let release;
      const promise = new Promise((resolve) => {
        release = resolve;
      });
      state.listGate = { promise };
      return release;
    },
    names() {
      return Array.from(files.keys()).map((p) => p.slice(PREFIX.length)).sort();
    }
  };
  return mock;
}

function loadImageLoader(mock) {
  const deps = {
    '@kit.NetworkKit': { connection: {}, http: {} },
    '@kit.ImageKit': { image: {} },
    '@kit.CryptoArchitectureKit': { cryptoFramework: {} },
    '@kit.CoreFileKit': { fileIo: mock.api },
    '@kit.AbilityKit': { common: {} },
    '@kit.BasicServicesKit': { BusinessError: class BusinessError extends Error {} },
    '../common/SiteConfig': {
      SiteConfig: { IMAGE_KEY: new Uint8Array(16), IMAGE_IV: new Uint8Array(16) }
    },
    './Store': { Store: {} },
    './Diag': { Diag: {} }
  };
  const logs = [];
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
    ArrayBuffer,
    Uint8Array,
    setTimeout,
    clearTimeout
  };
  vm.createContext(context);
  const js = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }
  }).outputText;
  vm.runInContext(js, context);
  return { ImageLoader: context.exports.ImageLoader, logs };
}

test('init calibrates asynchronously and a below-high-water write does not scan the directory again', async () => {
  const mock = makeMemoryFs();
  mock.seed('a.img', 10, 1);
  mock.seed('b.img', 10, 2);
  mock.seed('c.img', 10, 3);
  mock.seed('writing.img.tmp.1', 5, 4);
  const { ImageLoader } = loadImageLoader(mock);

  ImageLoader.init({ cacheDir: '/cache' });
  await flush();
  assert.equal(mock.state.listFileCalls, 1);
  assert.equal(ImageLoader.diskBytes, 30);

  const target = ImageLoader.diskPath('https://img.example/a');
  await ImageLoader.writeDisk('https://img.example/a', new ArrayBuffer(100));
  await flush();
  // 关键回归：写入成功只累加估算，不再触发全目录 listFile/stat。
  assert.equal(mock.state.listFileCalls, 1);
  assert.equal(ImageLoader.diskBytes, 130);
  assert.equal(mock.state.files.get(target).size, 100);
});

test('init sweep evicts oldest images down to the low-water mark and skips tmp files', async () => {
  const mock = makeMemoryFs();
  for (let i = 0; i < 5; i++) {
    mock.seed('img-' + i + '.img', 20 * MB, i + 1);
  }
  mock.seed('big.img', 40 * MB, 6);
  mock.seed('junk.tmp.1', 5 * MB, 7);
  const { ImageLoader } = loadImageLoader(mock);

  ImageLoader.init({ cacheDir: '/cache' });
  await flush();
  // 140MB > 128MB：淘汰最旧两张 20MB 后降到 100MB（≤ 112MB 低水位）。
  assert.deepEqual(mock.names(), ['big.img', 'img-2.img', 'img-3.img', 'img-4.img', 'junk.tmp.1']);
  assert.equal(ImageLoader.diskBytes, 100 * MB);
  assert.equal(ImageLoader.diskSweep, null);
});

test('an estimate pushed above the high-water mark triggers a recalibrating sweep', async () => {
  const mock = makeMemoryFs();
  mock.seed('keep.img', 100 * MB, 1);
  const { ImageLoader } = loadImageLoader(mock);
  ImageLoader.init({ cacheDir: '/cache' });
  await flush();
  assert.equal(mock.state.listFileCalls, 1);
  assert.equal(ImageLoader.diskBytes, 100 * MB);

  // 模拟多次缓存写入累计后估算贴近上限（无需真的分配 128MB 缓冲）。
  ImageLoader.diskBytes = 128 * MB;
  const target = ImageLoader.diskPath('https://img.example/hot');
  await ImageLoader.writeDisk('https://img.example/hot', new ArrayBuffer(1024));
  await flush();
  assert.equal(mock.state.listFileCalls, 2);
  assert.equal(ImageLoader.diskBytes, 100 * MB + 1024);
  assert.equal(mock.state.files.has(target), true);
  assert.equal(mock.state.files.has(PREFIX + 'keep.img'), true);
});

test('a write-triggered sweep evicts down to the low-water mark when actual usage exceeds the high-water mark', async () => {
  const mock = makeMemoryFs();
  const { ImageLoader } = loadImageLoader(mock);
  ImageLoader.init({ cacheDir: '/cache' });
  await flush();
  assert.equal(ImageLoader.diskBytes, 0);

  // 绕过写入路径新增 7×20MB，再把估算伪装成刚到上限，验证“写后清理”的淘汰结果。
  for (let i = 0; i < 7; i++) {
    mock.seed('f' + i + '.img', 20 * MB, i + 1);
  }
  ImageLoader.diskBytes = 128 * MB;
  const target = ImageLoader.diskPath('https://img.example/new');
  await ImageLoader.writeDisk('https://img.example/new', new ArrayBuffer(1024));
  await flush();
  const remaining = mock.names();
  assert.equal(remaining.includes('f0.img'), false);
  assert.equal(remaining.includes('f1.img'), false);
  assert.equal(remaining.includes('f2.img'), true);
  assert.equal(remaining.includes('f6.img'), true);
  assert.equal(mock.state.files.has(target), true);
  assert.equal(ImageLoader.diskBytes, 100 * MB + 1024);
});

test('writes during a running sweep coalesce into one follow-up scan instead of parallel scans', async () => {
  const mock = makeMemoryFs();
  mock.seed('base.img', 60 * MB, 1);
  const release = mock.holdNextList();
  const { ImageLoader } = loadImageLoader(mock);

  ImageLoader.init({ cacheDir: '/cache' });
  assert.equal(mock.state.listFileCalls, 1);

  await ImageLoader.writeDisk('https://img.example/a', new ArrayBuffer(1024));
  await ImageLoader.writeDisk('https://img.example/b', new ArrayBuffer(1024));
  // 首次扫描仍被挂起：期间不得并发启动第二个扫描。
  assert.equal(mock.state.listFileCalls, 1);
  assert.notEqual(ImageLoader.diskSweep, null);

  release();
  await flush();
  assert.equal(mock.state.listFileCalls, 2);
  assert.equal(ImageLoader.diskSweep, null);
  assert.equal(ImageLoader.diskSweepPending, '');
  assert.equal(ImageLoader.diskBytes, 60 * MB + 2048);
  assert.equal(mock.state.files.has(ImageLoader.diskPath('https://img.example/a')), true);
  assert.equal(mock.state.files.has(ImageLoader.diskPath('https://img.example/b')), true);
});

test('failed writes leave the estimate and sweep scheduling untouched', async () => {
  const mock = makeMemoryFs();
  mock.seed('keep.img', 10 * MB, 1);
  const { ImageLoader } = loadImageLoader(mock);
  ImageLoader.init({ cacheDir: '/cache' });
  await flush();
  const bytes0 = ImageLoader.diskBytes;
  const scans0 = mock.state.listFileCalls;

  mock.state.failOpen = true;
  await ImageLoader.writeDisk('https://img.example/fail', new ArrayBuffer(1024));
  await flush();
  assert.equal(ImageLoader.diskBytes, bytes0);
  assert.equal(mock.state.listFileCalls, scans0);
  assert.equal(mock.state.files.has(ImageLoader.diskPath('https://img.example/fail')), false);
});
