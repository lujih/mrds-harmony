// AppRuntime tests: window-scoped consent, route refresh ordering/dedupe and delayed task compensation.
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
  path.join(root, 'MrdsApp/entry/src/main/ets/service/AppRuntime.ets'),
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

async function delay(ms = 20) {
  await new Promise((resolve) => setTimeout(resolve, ms));
}

const unchangedRoute = () => ({
  ok: true, changed: false, skipped: false, updateRequired: false, sequence: 1, source: 'test', message: ''
});

function loadRuntime(options = {}) {
  const calls = [];
  const validators = [];
  const guards = {};
  let watchers = 0;
  let accepted = options.accepted ?? true;
  let refreshImpl = options.refresh || (async () => unchangedRoute());
  let downloadImpl = options.download || (async () => true);
  const storeInit = options.storeInit || (async () => true);
  const domainInit = options.domainInit || (async () => undefined);
  const forceImpl = options.force || (async () => 'applied');
  const appStorage = new Map();
  const AppStorage = {
    get(key) { return appStorage.get(key); },
    setOrCreate(key, value) { appStorage.set(key, value); }
  };
  const deps = {
    '@kit.AbilityKit': {},
    '@kit.PerformanceAnalysisKit': {
      hilog: { info() {}, warn() {}, error() {} },
      hiAppEvent: {
        domain: { OS: 'OS' },
        event: { APP_CRASH: 'APP_CRASH', APP_FREEZE: 'APP_FREEZE' },
        addWatcher() {
          watchers++;
          return {};
        }
      }
    },
    '../common/SiteConfig': { SiteConfig: { DOWNLOAD_ENABLED: true } },
    '../net/HttpClient': {
      HttpClient: {
        setSessionGuard(guard) { guards.http = guard; calls.push('http-guard'); }
      }
    },
    './ConsentStore': { ConsentStore: { isAccepted: () => accepted } },
    './Diag': {
      Diag: {
        async init() { calls.push('diag-init'); },
        setColdStart() { calls.push('set-cold-start'); },
        setCrashNote() {}
      }
    },
    './DomainResolver': {
      DomainResolver: {
        setSessionGuard(guard) { guards.domain = guard; },
        async init() {
          calls.push('domain-init-start');
          await domainInit();
          calls.push('domain-init-end');
        },
        force() { calls.push('force'); return forceImpl(); }
      }
    },
    './HttpCache': { HttpCache: { init() { calls.push('http-cache-init'); } } },
    './ImageLoader': {
      ImageLoader: {
        setSessionGuard(guard) { guards.image = guard; calls.push('image-guard'); },
        init() { calls.push('image-init'); },
        scheduleStartupMaintenance() { calls.push('image-maintenance'); }
      }
    },
    './OfflineService': {
      OfflineService: {
        setAuthorizationGuard(guard) { guards.offline = guard; },
        async init() { calls.push('offline-init'); },
        resumePending() { calls.push('offline-resume'); }
      }
    },
    './ParserConfig': { ParserConfig: { async init() { calls.push('parser-init'); } } },
    './RouteConfig': {
      RouteConfig: {
        async init() { calls.push('route-init'); },
        refresh() { calls.push('route-refresh'); return refreshImpl(); }
      }
    },
    './SiteService': {
      SiteService: {
        setSessionGuard(guard) { guards.site = guard; calls.push('site-guard'); },
        resetActive() { calls.push('site-reset-active'); }
      }
    },
    './Store': {
      Store: {
        async init(ctx, isActive) {
          calls.push('store-init-start');
          validators.push(isActive);
          const ok = await storeInit(ctx, isActive);
          calls.push('store-init-end');
          return ok === undefined ? true : ok;
        }
      }
    },
    './VideoDownloadService': {
      VideoDownloadService: {
        setAuthorizationGuard(guard) { guards.video = guard; calls.push('video-guard'); },
        resumeQueue() { calls.push('download-resume'); },
        init(ctx, isActive) {
          calls.push('download-init');
          return downloadImpl(isActive);
        }
      }
    },
    './UpdateService': {
      UpdateService: {
        setSessionGuard(guard) { guards.update = guard; calls.push('update-guard'); }
      }
    }
  };
  const context = {
    exports: {},
    require: (name) => deps[name] ?? {},
    console: { info() {}, warn() {}, error() {} },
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
    Map
  };
  vm.createContext(context);
  const js = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }
  }).outputText;
  vm.runInContext(js, context);
  return {
    AppRuntime: context.exports.AppRuntime,
    calls,
    validators,
    guards,
    watchers: () => watchers,
    setAccepted: (value) => { accepted = value; },
    setRefresh: (fn) => { refreshImpl = fn; },
    count: (name) => calls.filter((entry) => entry === name).length
  };
}

function openAuthorizedSession(rt, ctx) {
  const id = rt.AppRuntime.beginWindowSession(ctx);
  rt.AppRuntime.completeWindowConsent(id);
  return id;
}

test('business boot requires active window session and completed consent read', async () => {
  const rt = loadRuntime({ accepted: true });
  const ctx = { id: 'ctx' };
  assert.equal(await rt.AppRuntime.startAfterConsent(ctx), false);
  const id = rt.AppRuntime.beginWindowSession(ctx);
  // Consent read is not finished yet: inherited accepted state must not open the gate.
  assert.equal(await rt.AppRuntime.startAfterConsent(ctx), false);
  rt.AppRuntime.onForeground();
  assert.equal(rt.count('route-refresh'), 0);

  rt.AppRuntime.completeWindowConsent(id);
  rt.setAccepted(false);
  assert.equal(await rt.AppRuntime.startAfterConsent(ctx), false);
  rt.AppRuntime.onForeground();
  assert.equal(rt.count('route-refresh'), 0);

  rt.setAccepted(true);
  assert.equal(await rt.AppRuntime.startAfterConsent(ctx), true);
  assert.equal(rt.AppRuntime.isReady(), true);
});

test('foreground refresh never runs while new window consent read failed', async () => {
  const rt = loadRuntime({ accepted: true });
  const ctx1 = { id: 'ctx1' };
  const id1 = openAuthorizedSession(rt, ctx1);
  assert.equal(await rt.AppRuntime.startAfterConsent(ctx1), true);
  rt.AppRuntime.endWindowSession(id1);
  const before = rt.count('route-refresh');

  const ctx2 = { id: 'ctx2' };
  const id2 = rt.AppRuntime.beginWindowSession(ctx2);
  // Simulate a failed current-window consent read while static/process state was previously accepted/ready.
  rt.setAccepted(false);
  rt.AppRuntime.completeWindowConsent(id2);
  rt.AppRuntime.onForeground();
  assert.equal(rt.count('route-refresh'), before);
  assert.equal(rt.AppRuntime.isReady(), true);

  // User accepts again in the same window: foreground can resume network activity.
  rt.setAccepted(true);
  rt.AppRuntime.onForeground();
  assert.equal(rt.count('route-refresh'), before + 1);
});

test('new window calls startAfterConsent even when runtime is ready and recovers delayed tasks', async () => {
  const rt = loadRuntime();
  const id1 = openAuthorizedSession(rt, { id: 'ctx1' });
  assert.equal(await rt.AppRuntime.startAfterConsent({ id: 'ctx1' }), true);
  rt.AppRuntime.endWindowSession(id1);
  await delay();

  const ctx2 = { id: 'ctx2' };
  openAuthorizedSession(rt, ctx2);
  // Page entry must call startAfterConsent even though isReady() remains true.
  assert.equal(await rt.AppRuntime.startAfterConsent(ctx2), true);
  await delay();
  assert.equal(rt.count('image-maintenance'), 1);
  assert.equal(rt.count('offline-resume'), 1);
  assert.equal(rt.count('download-init'), 1);
});

test('window session ids are process-monotonic and old end does not invalidate new session', async () => {
  const oldStore = deferred();
  const oldCtx = { id: 'old' };
  const runtime = loadRuntime({ storeInit: () => oldStore.promise });
  const id1 = openAuthorizedSession(runtime, oldCtx);
  const boot1 = runtime.AppRuntime.startAfterConsent(oldCtx);
  await flush();

  const newCtx = { id: 'new' };
  const id2 = openAuthorizedSession(runtime, newCtx);
  assert.ok(id2 > id1, `expected monotonic ids, got ${id1} then ${id2}`);
  const boot2 = runtime.AppRuntime.startAfterConsent(newCtx);
  await flush();
  oldStore.resolve();
  assert.equal(await boot1, false);
  assert.equal(await boot2, true);
  runtime.AppRuntime.endWindowSession(id1);
  // Ending the stale session cannot deactivate the current one.
  assert.equal(await runtime.AppRuntime.startAfterConsent(newCtx), true);
  await delay();
  assert.equal(runtime.count('image-maintenance'), 1);
  assert.equal(runtime.count('download-init'), 1);
});

test('initial and foreground refresh consumers dedupe the same changed snapshot', async () => {
  const route = deferred();
  const domain = deferred();
  const rt = loadRuntime({
    refresh: () => route.promise,
    domainInit: () => domain.promise
  });
  const ctx = { id: 'ctx' };
  openAuthorizedSession(rt, ctx);
  const booting = rt.AppRuntime.startAfterConsent(ctx);
  await flush();
  assert.equal(rt.count('route-refresh'), 1);
  domain.resolve();
  assert.equal(await booting, true);
  // Runtime now ready while the initial route refresh is still in flight.
  rt.AppRuntime.onForeground();
  assert.equal(rt.count('route-refresh'), 2);

  route.resolve({
    ok: true, changed: true, skipped: false, updateRequired: false, sequence: 7, source: 'test', message: ''
  });
  await flush();
  assert.equal(rt.count('force'), 1);
  assert.equal(rt.count('site-reset-active'), 1);
  assert.ok(rt.calls.indexOf('domain-init-end') < rt.calls.indexOf('force'));
});

test('failed or unchanged route refresh never creates a phantom pending probe', async () => {
  for (const refreshResult of [
    { ok: false, changed: false, skipped: false, updateRequired: false, sequence: 0, source: '', message: 'fail' },
    { ok: true, changed: false, skipped: true, updateRequired: false, sequence: 1, source: 'cache', message: '' }
  ]) {
    const rt = loadRuntime({ refresh: async () => refreshResult });
    const ctx = { id: 'ctx' };
    openAuthorizedSession(rt, ctx);
    assert.equal(await rt.AppRuntime.startAfterConsent(ctx), true);
    await flush();
    rt.AppRuntime.onForeground();
    await flush();
    assert.equal(rt.count('force'), 0);
    assert.equal(rt.count('site-reset-active'), 0);
    assert.equal(rt.AppRuntime.pendingRouteSequence, 0);
  }
});

test('store initialization failure keeps runtime not ready and prevents later stages', async () => {
  const rt = loadRuntime({ storeInit: async () => false });
  const ctx = { id: 'ctx' };
  openAuthorizedSession(rt, ctx);
  assert.equal(await rt.AppRuntime.startAfterConsent(ctx), false);
  assert.equal(rt.AppRuntime.isReady(), false);
  assert.equal(rt.count('domain-init-start'), 0);
  assert.equal(rt.watchers(), 0);
  assert.equal(rt.count('image-maintenance'), 0);
});

test('changed snapshot from dead session is deferred until a new authorized session opens', async () => {
  const route = deferred();
  const rt = loadRuntime({ refresh: () => route.promise });
  const ctx1 = { id: 'ctx1' };
  const id1 = openAuthorizedSession(rt, ctx1);
  const boot = rt.AppRuntime.startAfterConsent(ctx1);
  await flush();
  // Let boot finish before route resolves, then foreground refresh joins the same in-flight promise.
  await flush();
  rt.AppRuntime.onForeground();
  rt.AppRuntime.endWindowSession(id1);
  assert.equal(await boot, true);
  route.resolve({
    ok: true, changed: true, skipped: false, updateRequired: false, sequence: 9, source: 'test', message: ''
  });
  await flush();
  assert.equal(rt.count('force'), 0);

  const ctx2 = { id: 'ctx2' };
  openAuthorizedSession(rt, ctx2);
  assert.equal(await rt.AppRuntime.startAfterConsent(ctx2), true);
  await flush();
  assert.equal(rt.count('force'), 1);
});

test('download init checks session during async creation and retries after failure', async () => {
  const first = deferred();
  let attempts = 0;
  const seenValidators = [];
  const rt = loadRuntime({
    download: (isActive) => {
      attempts++;
      seenValidators.push(isActive);
      if (attempts === 1) {
        return first.promise;
      }
      return Promise.resolve(true);
    }
  });
  const ctx1 = { id: 'ctx1' };
  const id1 = openAuthorizedSession(rt, ctx1);
  assert.equal(await rt.AppRuntime.startAfterConsent(ctx1), true);
  await delay();
  assert.equal(rt.count('download-init'), 1);
  assert.equal(rt.AppRuntime.downloadState, 'starting');
  assert.equal(seenValidators[0](), true);
  rt.AppRuntime.endWindowSession(id1);
  assert.equal(seenValidators[0](), false);
  first.resolve(false);
  await flush();
  assert.equal(rt.AppRuntime.downloadState, 'idle');

  const ctx2 = { id: 'ctx2' };
  openAuthorizedSession(rt, ctx2);
  assert.equal(await rt.AppRuntime.startAfterConsent(ctx2), true);
  await delay();
  assert.equal(rt.count('download-init'), 2);
  assert.equal(rt.AppRuntime.downloadState, 'ready');
});

test('download init failure remains retryable without rerunning completed maintenance', async () => {
  let attempts = 0;
  const rt = loadRuntime({
    download: async () => {
      attempts++;
      return attempts > 1;
    }
  });
  const ctx = { id: 'ctx' };
  openAuthorizedSession(rt, ctx);
  assert.equal(await rt.AppRuntime.startAfterConsent(ctx), true);
  await delay();
  assert.equal(rt.AppRuntime.downloadState, 'failed');
  assert.equal(rt.count('image-maintenance'), 1);
  assert.equal(await rt.AppRuntime.startAfterConsent(ctx), true);
  await delay();
  assert.equal(rt.AppRuntime.downloadState, 'ready');
  assert.equal(rt.count('image-maintenance'), 1);
  assert.equal(rt.count('offline-resume'), 1);
  assert.equal(rt.count('download-init'), 2);
});

test('late route snapshot is not consumed while business initialization is not ready', async () => {
  const route = deferred();
  const domain = deferred();
  let storeAttempts = 0;
  const rt = loadRuntime({
    refresh: () => route.promise,
    domainInit: () => domain.promise,
    storeInit: async () => {
      storeAttempts++;
      return storeAttempts === 1;
    }
  });
  const ctx1 = { id: 'ctx1' };
  const id1 = openAuthorizedSession(rt, ctx1);
  const boot1 = rt.AppRuntime.startAfterConsent(ctx1);
  await flush();
  assert.equal(rt.count('route-refresh'), 1);
  // Old window dies after its route refresh started but before business ready.
  rt.AppRuntime.endWindowSession(id1);
  domain.resolve();
  await flush();
  assert.equal(await boot1, false);

  // New window is authorized but Store.init fails, so business is still not ready.
  const ctx2 = { id: 'ctx2' };
  openAuthorizedSession(rt, ctx2);
  assert.equal(await rt.AppRuntime.startAfterConsent(ctx2), false);
  assert.equal(rt.AppRuntime.isReady(), false);

  route.resolve({
    ok: true, changed: true, skipped: false, updateRequired: false, sequence: 2, source: 'test', message: ''
  });
  await flush();
  assert.equal(rt.count('force'), 0);
  assert.equal(rt.count('site-reset-active'), 0);
  assert.equal(rt.AppRuntime.pendingRouteSequence, 2);
});

test('pending route snapshots are serialized and only the highest queued sequence is probed', async () => {
  const route2 = deferred();
  const route3 = deferred();
  const force1 = deferred();
  const force2 = deferred();
  let refreshCalls = 0;
  let forceCalls = 0;
  const rt = loadRuntime({
    refresh: () => {
      refreshCalls++;
      if (refreshCalls === 1) {
        return Promise.resolve(unchangedRoute());
      }
      return refreshCalls === 2 ? route2.promise : route3.promise;
    },
    force: () => {
      forceCalls++;
      return forceCalls === 1 ? force1.promise : force2.promise;
    }
  });
  const ctx = { id: 'ctx' };
  openAuthorizedSession(rt, ctx);
  assert.equal(await rt.AppRuntime.startAfterConsent(ctx), true);
  await flush();

  rt.AppRuntime.onForeground();
  rt.AppRuntime.onForeground();
  route2.resolve({
    ok: true, changed: true, skipped: false, updateRequired: false, sequence: 2, source: 'test', message: ''
  });
  await flush();
  assert.equal(forceCalls, 1);
  assert.equal(rt.AppRuntime.inFlightRouteSequence, 2);

  route3.resolve({
    ok: true, changed: true, skipped: false, updateRequired: false, sequence: 3, source: 'test', message: ''
  });
  await flush();
  assert.equal(forceCalls, 1);
  assert.equal(rt.AppRuntime.pendingRouteSequence, 3);

  force1.resolve('applied');
  await flush();
  assert.equal(forceCalls, 2);
  assert.equal(rt.AppRuntime.inFlightRouteSequence, 3);

  force2.resolve('failed');
  await flush();
  assert.equal(forceCalls, 2);
  assert.equal(rt.AppRuntime.pendingRouteSequence, 0);
  assert.equal(rt.AppRuntime.inFlightRouteSequence, 0);
  assert.equal(rt.AppRuntime.lastRouteProbeSequence, 3);
});

test('window guard closures stay bound to their own window after another window opens', async () => {
  const rt = loadRuntime();
  const keys = ['domain', 'offline', 'http', 'site', 'image', 'video', 'update'];
  const ctxA = { id: 'ctxA' };
  const idA = rt.AppRuntime.beginWindowSession(ctxA);
  rt.AppRuntime.completeWindowConsent(idA);
  const guardsA = {};
  for (const key of keys) {
    assert.equal(typeof rt.guards[key], 'function', key + ' guard registered');
    guardsA[key] = rt.guards[key];
    assert.equal(guardsA[key](), true, key + ' guard active for window A');
  }
  assert.equal(await rt.AppRuntime.startAfterConsent(ctxA), true);

  const ctxB = { id: 'ctxB' };
  const idB = rt.AppRuntime.beginWindowSession(ctxB);
  rt.AppRuntime.completeWindowConsent(idB);
  for (const key of keys) {
    assert.equal(guardsA[key](), false, key + ' guard from window A must stay false');
    assert.equal(rt.guards[key](), true, key + ' guard active for window B');
  }
  rt.AppRuntime.endWindowSession(idB);
  for (const key of keys) {
    assert.equal(rt.guards[key](), false, key + ' guard false after window B ends');
  }
});
