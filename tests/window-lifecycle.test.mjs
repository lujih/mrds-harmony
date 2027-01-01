// EntryAbility lifecycle tests: execute the real ArkTS source with mocked WindowStage/Window.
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
  path.join(root, 'MrdsApp/entry/src/main/ets/entryability/EntryAbility.ets'),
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
  for (let i = 0; i < 4; i++) {
    await new Promise((resolve) => setImmediate(resolve));
  }
}

function avoidRect() {
  return {
    topRect: { height: 0, width: 0, left: 0, top: 0 },
    bottomRect: { height: 0, width: 0, left: 0, top: 0 },
    leftRect: { height: 0, width: 0, left: 0, top: 0 },
    rightRect: { height: 0, width: 0, left: 0, top: 0 }
  };
}

class MockWindow {
  constructor({ status = 1 } = {}) {
    this.status = status;
    this.privacyCalls = [];
    this.listeners = new Map();
    this.offCalls = [];
    this.failNextPrivacy = 0;
  }

  async setWindowPrivacyMode(enabled) {
    if (this.failNextPrivacy > 0) {
      this.failNextPrivacy--;
      throw new Error('privacy set failed');
    }
    this.privacyCalls.push(enabled);
  }

  getWindowStatus() {
    return this.status;
  }

  setWindowLayoutFullScreen() {
    return Promise.resolve();
  }

  setWindowSystemBarProperties() {
    return Promise.resolve();
  }

  setWindowBackgroundColor() {
  }

  getWindowAvoidArea() {
    return avoidRect();
  }

  on(type, callback) {
    this.listeners.set(type, callback);
  }

  off(type, callback) {
    if (this.listeners.has(type) && this.listeners.get(type) !== callback) {
      throw new Error('window off called with a different callback');
    }
    this.offCalls.push([type, callback]);
    this.listeners.delete(type);
  }
}

class MockWindowStage {
  constructor(options = {}) {
    this.window = options.window || new MockWindow();
    this.failWindowSync = options.failWindowSync || 0;
    this.loadHandler = options.loadHandler || (() => Promise.resolve());
    this.listeners = new Map();
    this.offCalls = [];
    this.loaded = [];
    this.loadCalls = [];
  }

  getMainWindowSync() {
    if (this.failWindowSync > 0) {
      this.failWindowSync--;
      throw new Error('window not ready');
    }
    return this.window;
  }

  loadContent(page) {
    this.loadCalls.push(page);
    return this.loadHandler(page, this).then((value) => {
      this.loaded.push(page);
      return value;
    });
  }

  on(type, callback) {
    this.listeners.set(type, callback);
  }

  off(type, callback) {
    if (this.listeners.has(type) && this.listeners.get(type) !== callback) {
      throw new Error('stage off called with a different callback');
    }
    this.offCalls.push([type, callback]);
    this.listeners.delete(type);
  }

  emit(event) {
    const callback = this.listeners.get('windowStageLifecycleEvent');
    if (callback) {
      callback(event);
    }
  }
}

function loadAbility({
  consentInit = () => Promise.resolve(),
  privacyProtectEnabled = true
} = {}) {
  const appStorage = new Map([
    ['showPrivacyMask', false]
  ]);
  const logs = [];
  const imageCalls = [];
  const runtimeCalls = [];
  let runtimeSeq = 0;
  const AppStorage = {
    setOrCreate(key, value) {
      appStorage.set(key, value);
    },
    get(key) {
      return appStorage.get(key);
    }
  };
  class MockUIAbility {
    constructor() {
      this.context = {
        getApplicationContext() {
          return { setColorMode() {} };
        }
      };
    }
  }
  const window = {
    WindowStageLifecycleEventType: {
      SHOWN: 'shown',
      RESUMED: 'resumed',
      PAUSED: 'paused',
      HIDDEN: 'hidden'
    },
    WindowStatusType: {
      UNDEFINED: 0,
      FULL_SCREEN: 1,
      MAXIMIZE: 2,
      MINIMIZE: 3,
      FLOATING: 4,
      SPLIT_SCREEN: 5
    },
    AvoidAreaType: {
      TYPE_SYSTEM: 0,
      TYPE_CUTOUT: 1,
      TYPE_NAVIGATION_INDICATOR: 2
    }
  };
  const deps = {
    '@kit.AbilityKit': {
      AbilityConstant: {
        MemoryLevel: { MEMORY_LEVEL_MODERATE: 0, MEMORY_LEVEL_LOW: 1, MEMORY_LEVEL_CRITICAL: 2 }
      },
      ConfigurationConstant: { ColorMode: { COLOR_MODE_DARK: 0 } },
      UIAbility: MockUIAbility
    },
    '@kit.PerformanceAnalysisKit': {
      hilog: {
        info: (...args) => logs.push(['info', ...args]),
        warn: (...args) => logs.push(['warn', ...args]),
        error: (...args) => logs.push(['error', ...args])
      }
    },
    '@kit.ArkUI': { window },
    '../common/ApiCapabilities': { ApiCapabilities: { isApi24Available: () => true } },
    '../common/MemoryPolicy': {
      MemoryCacheAction: { TRIM_16MB: 'trim16', TRIM_8MB: 'trim8', RELEASE_ALL: 'release' },
      MemoryPolicy: { decide: () => 'trim16' }
    },
    '../service/ConsentStore': { ConsentStore: { init: consentInit } },
    '../service/AppRuntime': {
      AppRuntime: {
        isReady: () => false,
        beginWindowSession: (ctx) => {
          const id = ++runtimeSeq;
          runtimeCalls.push(['begin', id]);
          return id;
        },
        completeWindowConsent: (id) => runtimeCalls.push(['consent', id]),
        endWindowSession: (id) => runtimeCalls.push(['end', id])
      }
    },
    '../service/Diag': { Diag: { markLaunchStart() {}, flush() { return Promise.resolve(); } } },
    '../service/ImageLoader': {
      ImageLoader: {
        releaseAll: () => imageCalls.push('releaseAll'),
        trimToBytes: (value) => imageCalls.push(['trim', value])
      }
    },
    '../service/Store': { Store: { privacyProtectEnabled: () => privacyProtectEnabled } }
  };
  const context = {
    exports: {},
    require: (name) => deps[name] ?? {},
    console: { warn() {}, error() {}, info() {} },
    AppStorage,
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
    setTimeout,
    clearTimeout
  };
  vm.createContext(context);
  const js = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }
  }).outputText;
  vm.runInContext(js, context);
  return {
    EntryAbility: context.exports.default,
    AppStorage,
    appStorage,
    logs,
    imageCalls,
    runtimeCalls,
    window
  };
}

test('first window capture failure recovers when background mask was requested', async () => {
  const load = deferred();
  const stage = new MockWindowStage({
    failWindowSync: 1,
    loadHandler: () => load.promise
  });
  const { EntryAbility, window } = loadAbility();
  const ability = new EntryAbility();
  ability.onCreate({}, {});
  ability.onWindowStageCreate(stage);
  await flush();
  stage.emit(window.WindowStageLifecycleEventType.HIDDEN);
  await flush();
  assert.deepEqual(stage.window.privacyCalls, []);

  load.resolve();
  await flush();
  assert.deepEqual(stage.window.privacyCalls, [true]);
  assert.deepEqual(stage.loaded, ['pages/Index']);
});

test('window destruction during async startup prevents loading and removes listeners', async () => {
  const consent = deferred();
  const stage = new MockWindowStage();
  const { EntryAbility } = loadAbility({ consentInit: () => consent.promise });
  const ability = new EntryAbility();
  ability.onCreate({}, {});
  ability.onWindowStageCreate(stage);
  await flush();
  assert.equal(stage.listeners.size, 1);
  assert.equal(stage.window.listeners.size, 1);

  ability.onWindowStageWillDestroy(stage);
  consent.resolve();
  await flush();

  assert.equal(stage.loadCalls.length, 0);
  assert.equal(stage.listeners.size, 0);
  assert.equal(stage.window.listeners.size, 0);
  assert.equal(stage.offCalls.length, 1);
  assert.equal(stage.window.offCalls.length, 1);
  ability.onWindowStageDestroy();
  await flush();
  assert.equal(stage.offCalls.length, 1);
});

test('Index load rejection falls back to StartupError without unhandled rejection', async () => {
  const stage = new MockWindowStage({
    loadHandler(page) {
      if (page === 'pages/Index') {
        return Promise.reject(new Error('load failed'));
      }
      return Promise.resolve();
    }
  });
  const { EntryAbility, appStorage } = loadAbility();
  const ability = new EntryAbility();
  let unhandled = 0;
  const onUnhandled = () => {
    unhandled++;
  };
  process.on('unhandledRejection', onUnhandled);
  try {
    ability.onCreate({}, {});
    ability.onWindowStageCreate(stage);
    await flush();
    await flush();
    assert.deepEqual(stage.loaded, ['pages/StartupError']);
    assert.equal(unhandled, 0);
    assert.equal(appStorage.get('launchElapsedMs'), undefined);
  } finally {
    process.off('unhandledRejection', onUnhandled);
  }
});

test('normal startup binds avoid-area and lifecycle listeners and removes them on willDestroy', async () => {
  const stage = new MockWindowStage();
  const { EntryAbility } = loadAbility();
  const ability = new EntryAbility();
  ability.onCreate({}, {});
  ability.onWindowStageCreate(stage);
  await flush();
  assert.deepEqual(stage.loaded, ['pages/Index']);
  const stageHandler = stage.listeners.get('windowStageLifecycleEvent');
  const avoidHandler = stage.window.listeners.get('avoidAreaChange');
  assert.equal(stageHandler !== undefined, true);
  assert.equal(avoidHandler !== undefined, true);

  ability.onWindowStageWillDestroy(stage);
  assert.equal(stage.listeners.size, 0);
  assert.equal(stage.window.listeners.size, 0);
  assert.equal(stage.offCalls[0][1], stageHandler);
  assert.equal(stage.window.offCalls[0][1], avoidHandler);
});

test('old avoid-area callback cannot overwrite a new session window', async () => {
  const { EntryAbility, appStorage, runtimeCalls } = loadAbility();
  const ability = new EntryAbility();
  ability.onCreate({}, {});
  const oldStage = new MockWindowStage();
  ability.onWindowStageCreate(oldStage);
  await flush();
  const oldAvoid = oldStage.window.listeners.get('avoidAreaChange');
  assert.equal(typeof oldAvoid, 'function');

  ability.onWindowStageWillDestroy(oldStage);
  const newStage = new MockWindowStage();
  ability.onWindowStageCreate(newStage);
  await flush();

  oldAvoid({
    type: 0,
    area: {
      topRect: { height: 121 },
      bottomRect: { height: 0 },
      leftRect: { width: 0 },
      rightRect: { width: 0 }
    }
  });
  assert.equal(appStorage.get('topAvoid'), 0);

  const newAvoid = newStage.window.listeners.get('avoidAreaChange');
  newAvoid({
    type: 0,
    area: {
      topRect: { height: 33 },
      bottomRect: { height: 0 },
      leftRect: { width: 0 },
      rightRect: { width: 0 }
    }
  });
  assert.equal(appStorage.get('topAvoid'), 33);
  assert.deepEqual(
    runtimeCalls.filter((entry) => entry[0] === 'begin' || entry[0] === 'end').map((entry) => entry[0]),
    ['begin', 'end', 'begin']
  );
});
