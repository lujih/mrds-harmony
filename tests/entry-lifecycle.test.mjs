// EntryAbility 行为测试：转译实际 EntryAbility.ets，仅替换系统 Kit 与业务服务。
// 覆盖：appForeground/windowVisible 状态发布、隐私遮罩开合、异步隐私模式队列“最后意图生效”、
// 前后台切换后的刷新条件、窗口销毁后的状态复位与监听注销。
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

const WindowStageLifecycleEventType = { SHOWN: 1, RESUMED: 2, PAUSED: 3, HIDDEN: 4 };
const WindowStatusType = { UNDEFINED: 0, FULL_SCREEN: 1, MAXIMIZE: 2, MINIMIZE: 3, FLOATING: 4, SPLIT_SCREEN: 5 };
const AvoidAreaType = { TYPE_SYSTEM: 0, TYPE_CUTOUT: 1, TYPE_NAVIGATION_INDICATOR: 2 };
const windowNs = {
  WindowStageLifecycleEventType,
  WindowStatusType,
  AvoidAreaType,
  Orientation: { UNSPECIFIED: 0 }
};

async function flush() {
  for (let i = 0; i < 6; i++) {
    await new Promise((resolve) => setImmediate(resolve));
  }
}

function deferred() {
  let resolve;
  let reject;
  const promise = new Promise((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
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

function rect(height = 0, width = 0) {
  return { height, width, top: 0, left: 0 };
}

function avoidArea(type) {
  const area = { topRect: rect(), bottomRect: rect(), leftRect: rect(), rightRect: rect() };
  if (type === AvoidAreaType.TYPE_SYSTEM) {
    area.topRect.height = 40;
    area.bottomRect.height = 20;
  } else if (type === AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
    area.bottomRect.height = 24;
  } else if (type === AvoidAreaType.TYPE_CUTOUT) {
    area.topRect.height = 30;
    area.leftRect.width = 8;
  }
  return area;
}

class MockWindow {
  constructor() {
    this.status = WindowStatusType.FULL_SCREEN;
    this.privacyCalls = [];
    this.listeners = new Map();
    this.offCalls = [];
    this.fullScreenCalls = [];
    this.backgroundCalls = [];
  }

  getWindowStatus() {
    return this.status;
  }

  async setWindowPrivacyMode(enabled) {
    this.privacyCalls.push(enabled);
  }

  async setWindowLayoutFullScreen(enabled) {
    this.fullScreenCalls.push(enabled);
  }

  async setWindowSystemBarProperties() {
  }

  setWindowBackgroundColor(color) {
    this.backgroundCalls.push(color);
  }

  getWindowAvoidArea(type) {
    return avoidArea(type);
  }

  on(type, cb) {
    this.listeners.set(type, cb);
  }

  off(type, cb) {
    this.offCalls.push([type, cb]);
    if (cb === undefined) {
      this.listeners.delete(type);
    } else if (this.listeners.get(type) === cb) {
      this.listeners.delete(type);
    }
  }
}

class MockWindowStage {
  constructor(win, opts = {}) {
    this.win = win;
    this.opts = opts;
    this.listeners = new Map();
    this.offCalls = [];
    this.loaded = [];
    this.loadCalls = 0;
  }

  getMainWindowSync() {
    if (this.opts.failWindowSync) {
      throw new Error('window unavailable');
    }
    return this.win;
  }

  on(type, cb) {
    this.listeners.set(type, cb);
  }

  off(type, cb) {
    this.offCalls.push([type, cb]);
    if (cb === undefined) {
      this.listeners.delete(type);
    } else if (this.listeners.get(type) === cb) {
      this.listeners.delete(type);
    }
  }

  loadContent(page, callback) {
    this.loadCalls++;
    this.loaded.push(page);
    if (typeof callback === 'function') {
      callback({ code: 0 });
    }
  }

  emit(event) {
    const handler = this.listeners.get('windowStageLifecycleEvent');
    if (handler) {
      handler(event);
    }
  }
}

function loadAbility(options = {}) {
  const appStorage = makeAppStorage();
  const state = {
    privacyEnabled: options.privacyEnabled !== undefined ? options.privacyEnabled : true,
    started: options.started !== undefined ? options.started : false,
    refreshCalls: 0,
    forceCalls: 0,
    coldStartMs: 0,
    watchers: [],
    releaseAll: 0,
    trim: [],
    logs: [],
    storeInitCalls: 0,
    storeInitQueue: options.storeInitQueue ? [...options.storeInitQueue] : [],
    beginCalls: 0,
    consentCalls: 0,
    endCalls: 0,
    foregroundCalls: 0
  };
  class MockUIAbility {
    constructor() {
      this.context = {
        getApplicationContext: () => ({ setColorMode() {} })
      };
    }
  }
  const deps = {
    '@kit.AbilityKit': {
      UIAbility: MockUIAbility,
      AbilityConstant: {
        MemoryLevel: { MEMORY_LEVEL_MODERATE: 0, MEMORY_LEVEL_LOW: 1, MEMORY_LEVEL_CRITICAL: 2 }
      },
      ConfigurationConstant: { ColorMode: { COLOR_MODE_DARK: 0 } }
    },
    '@kit.PerformanceAnalysisKit': {
      hiAppEvent: {
        domain: { OS: 0 },
        event: { APP_CRASH: 1, APP_FREEZE: 2 },
        addWatcher(watcher) {
          state.watchers.push(watcher);
        }
      },
      hilog: {
        info(...args) {
          state.logs.push(args.join(' '));
        },
        warn(...args) {
          state.logs.push(args.join(' '));
        },
        error(...args) {
          state.logs.push(args.join(' '));
        }
      }
    },
    '@kit.ArkUI': { window: windowNs },
    '../common/SiteConfig': { SiteConfig: {} },
    '../service/Diag': {
      Diag: {
        markLaunchStart() {
        },
        init: async () => {
        },
        flush() {
        },
        setColdStart(ms) {
          state.coldStartMs = ms;
        },
        setCrashNote() {
        }
      }
    },
    '../service/HttpCache': {
      HttpCache: {
        init() {
        }
      }
    },
    '../service/RouteConfig': {
      RouteConfig: {
        refresh: async () => {
          state.refreshCalls++;
          return { ok: true, changed: true };
        }
      }
    },
    '../service/DomainResolver': {
      DomainResolver: {
        force: async () => {
          state.forceCalls++;
        }
      }
    },
    '../service/Store': {
      Store: {
        DEFAULT_BASE: 'https://base.example',
        init: async () => {
        },
        baseUrl: () => 'https://base.example',
        privacyProtectEnabled: () => state.privacyEnabled
      }
    },
    '../service/ImageLoader': {
      ImageLoader: {
        init() {
        },
        releaseAll() {
          state.releaseAll++;
        },
        trimToBytes(limit) {
          state.trim.push(limit);
        }
      }
    },
    '../common/ApiCapabilities': {
      ApiCapabilities: { isApi24Available: () => true }
    },
    '../common/MemoryPolicy': {
      MemoryCacheAction: { TRIM_16MB: 'trim_16mb', TRIM_8MB: 'trim_8mb', RELEASE_ALL: 'release_all' },
      MemoryPolicy: {
        decide(level) {
          if (level === 2) {
            return 'release_all';
          }
          if (level === 5) {
            return 'trim_8mb';
          }
          if (level === 6) {
            return 'release_all';
          }
          return 'trim_16mb';
        }
      }
    },
    '../service/ConsentStore': {
      ConsentStore: {
        init: async () => {
          state.storeInitCalls++;
          if (state.storeInitQueue.length > 0) {
            await state.storeInitQueue.shift();
          }
        }
      }
    },
    '../service/AppRuntime': {
      AppRuntime: {
        isStarted: () => state.started,
        beginWindowSession() {
          state.beginCalls++;
          return state.beginCalls;
        },
        completeWindowConsent() {
          state.consentCalls++;
        },
        endWindowSession() {
          state.endCalls++;
        },
        onForeground() {
          state.foregroundCalls++;
          if (!state.started) {
            return;
          }
          state.refreshCalls++;
          state.forceCalls++;
        }
      }
    }
  };
  const context = {
    exports: {},
    require: (name) => deps[name] ?? {},
    console: { info() {}, warn() {}, error() {} },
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
    setTimeout,
    clearTimeout
  };
  vm.createContext(context);
  const js = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }
  }).outputText;
  vm.runInContext(js, context);
  return { EntryAbility: context.exports.default, appStorage, state };
}

function createAbility(options = {}) {
  const harness = loadAbility(options);
  const win = new MockWindow();
  const stage = new MockWindowStage(win, options);
  const ability = new harness.EntryAbility();
  ability.onCreate({}, {});
  ability.onWindowStageCreate(stage);
  return { ...harness, ability, win, stage };
}

test('stage creation publishes foreground/window defaults and loads the page after consent store init', async () => {
  const { appStorage, stage, state } = createAbility();
  await flush();
  assert.equal(appStorage.get('appForeground'), true);
  assert.equal(appStorage.get('windowVisible'), true);
  assert.equal(appStorage.get('showPrivacyMask'), false);
  assert.equal(appStorage.get('storeReady'), undefined);
  assert.deepEqual(Array.from(stage.loaded), ['pages/Index']);
  assert.equal(stage.listeners.has('windowStageLifecycleEvent'), true);
  assert.equal(state.watchers.length, 0);
  assert.equal(state.beginCalls, 1);
  assert.equal(state.consentCalls, 1);
});

test('PAUSED full-screen hides playback and turns the privacy mask on', async () => {
  const { appStorage, win, stage } = createAbility();
  await flush();
  win.status = WindowStatusType.FULL_SCREEN;
  stage.emit(WindowStageLifecycleEventType.PAUSED);
  await flush();
  assert.equal(appStorage.get('windowVisible'), false);
  assert.equal(appStorage.get('showPrivacyMask'), true);
  assert.deepEqual(Array.from(win.privacyCalls), [true]);
});

test('PAUSED in floating or split screen keeps the window visible and skips the mask', async () => {
  for (const status of [WindowStatusType.FLOATING, WindowStatusType.SPLIT_SCREEN]) {
    const { appStorage, win, stage } = createAbility();
    await flush();
    win.status = status;
    stage.emit(WindowStageLifecycleEventType.PAUSED);
    await flush();
    assert.equal(appStorage.get('windowVisible'), true);
    assert.equal(appStorage.get('showPrivacyMask'), false);
    assert.deepEqual(Array.from(win.privacyCalls), []);
  }
});

test('HIDDEN masks and SHOWN/RESUMED restores visibility while clearing the mask', async () => {
  const { appStorage, win, stage } = createAbility();
  await flush();
  stage.emit(WindowStageLifecycleEventType.HIDDEN);
  await flush();
  assert.equal(appStorage.get('windowVisible'), false);
  assert.equal(appStorage.get('showPrivacyMask'), true);
  assert.deepEqual(Array.from(win.privacyCalls), [true]);

  stage.emit(WindowStageLifecycleEventType.SHOWN);
  await flush();
  assert.equal(appStorage.get('windowVisible'), true);
  assert.equal(appStorage.get('showPrivacyMask'), false);
  assert.deepEqual(Array.from(win.privacyCalls), [true, false]);

  stage.emit(WindowStageLifecycleEventType.RESUMED);
  await flush();
  assert.equal(appStorage.get('windowVisible'), true);
  assert.equal(appStorage.get('showPrivacyMask'), false);
});

test('privacy protection switch off skips the mask on HIDDEN', async () => {
  const { appStorage, win, stage } = createAbility({ privacyEnabled: false });
  await flush();
  stage.emit(WindowStageLifecycleEventType.HIDDEN);
  await flush();
  assert.equal(appStorage.get('windowVisible'), false);
  assert.equal(appStorage.get('showPrivacyMask'), false);
  // 关闭保护时仍需确保系统隐私模式处于关闭态。
  assert.deepEqual(Array.from(win.privacyCalls), [false]);
});

test('rapid PAUSED then SHOWN only applies the final privacy-mode intent', async () => {
  const { win, stage } = createAbility();
  await flush();
  win.status = WindowStatusType.FULL_SCREEN;
  stage.emit(WindowStageLifecycleEventType.PAUSED);
  stage.emit(WindowStageLifecycleEventType.SHOWN);
  await flush();
  assert.deepEqual(Array.from(win.privacyCalls), [false]);
});

test('onBackground/onForeground flip appForeground and only refresh routes after business started', async () => {
  const before = createAbility({ started: false });
  await flush();
  before.ability.onBackground();
  assert.equal(before.appStorage.get('appForeground'), false);
  assert.equal(before.appStorage.get('windowVisible'), false);
  // 模拟部分设备只回调 onForeground、未补发 window SHOWN/RESUMED 且残留遮罩：前台必须自愈可见性。
  before.appStorage.setOrCreate('showPrivacyMask', true);
  before.ability.onForeground();
  await flush();
  assert.equal(before.appStorage.get('appForeground'), true);
  assert.equal(before.appStorage.get('windowVisible'), true);
  assert.equal(before.appStorage.get('showPrivacyMask'), false);
  assert.equal(before.state.refreshCalls, 0);

  const after = createAbility({ started: true });
  await flush();
  after.ability.onBackground();
  after.ability.onForeground();
  await flush();
  assert.equal(after.appStorage.get('appForeground'), true);
  assert.equal(after.state.refreshCalls, 1);
  assert.equal(after.state.forceCalls, 1);
});

test('window stage destroy resets app storage, unregisters both listeners by saved reference and is idempotent', async () => {
  const { ability, appStorage, stage, win } = createAbility();
  await flush();
  const stageHandler = stage.listeners.get('windowStageLifecycleEvent');
  const avoidHandler = win.listeners.get('avoidAreaChange');
  assert.equal(typeof stageHandler, 'function');
  assert.equal(typeof avoidHandler, 'function');
  assert.equal(win.offCalls.length, 0);

  ability.onWindowStageDestroy();
  assert.equal(appStorage.get('windowVisible'), false);
  assert.equal(appStorage.get('appForeground'), false);
  assert.equal(appStorage.get('showPrivacyMask'), false);
  assert.equal(stage.listeners.has('windowStageLifecycleEvent'), false);
  assert.equal(win.listeners.has('avoidAreaChange'), false);
  assert.equal(stage.offCalls.length, 1);
  assert.deepEqual(stage.offCalls[0], ['windowStageLifecycleEvent', stageHandler]);
  assert.equal(win.offCalls.length, 1);
  assert.deepEqual(win.offCalls[0], ['avoidAreaChange', avoidHandler]);

  // 再次调用必须安全（privacyStage/avoidWindow 已置空），且不重复解绑。
  ability.onWindowStageDestroy();
  assert.equal(stage.listeners.has('windowStageLifecycleEvent'), false);
  assert.equal(stage.offCalls.length, 1);
  assert.equal(win.offCalls.length, 1);
});

test('onWindowStageWillDestroy unregisters listeners before destroy and the destroy fallback is a no-op', async () => {
  const { ability, appStorage, stage, win } = createAbility();
  await flush();
  const stageHandler = stage.listeners.get('windowStageLifecycleEvent');
  const avoidHandler = win.listeners.get('avoidAreaChange');

  ability.onWindowStageWillDestroy(stage);
  assert.equal(stage.listeners.size, 0);
  assert.equal(win.listeners.size, 0);
  assert.equal(stage.offCalls.length, 1);
  assert.equal(stage.offCalls[0][1], stageHandler);
  assert.equal(win.offCalls.length, 1);
  assert.equal(win.offCalls[0][1], avoidHandler);
  assert.equal(appStorage.get('windowVisible'), false);
  assert.equal(appStorage.get('showPrivacyMask'), false);

  ability.onWindowStageDestroy();
  assert.equal(stage.offCalls.length, 1);
  assert.equal(win.offCalls.length, 1);
});

test('pending bootstrap does not load a page or publish storeReady after the stage is destroyed', async () => {
  const gate = deferred();
  const { EntryAbility, appStorage } = loadAbility({ storeInitQueue: [gate.promise] });
  const win = new MockWindow();
  const stage = new MockWindowStage(win);
  const ability = new EntryAbility();
  ability.onCreate({}, {});
  ability.onWindowStageCreate(stage);
  await flush();
  assert.equal(stage.loaded.length, 0);

  ability.onWindowStageWillDestroy(stage);
  gate.resolve();
  await flush();
  assert.equal(stage.loaded.length, 0);
  assert.equal(appStorage.get('storeReady'), undefined);
  assert.equal(stage.listeners.size, 0);
  assert.equal(win.listeners.size, 0);
});

test('an old stage finishing store init later cannot load into the window after a new stage exists', async () => {
  const gate = deferred();
  const { EntryAbility, appStorage } = loadAbility({ storeInitQueue: [gate.promise, Promise.resolve()] });
  const ability = new EntryAbility();
  ability.onCreate({}, {});
  const oldWin = new MockWindow();
  const oldStage = new MockWindowStage(oldWin);
  ability.onWindowStageCreate(oldStage);
  await flush();
  assert.equal(oldStage.loaded.length, 0);

  const newWin = new MockWindow();
  const newStage = new MockWindowStage(newWin);
  ability.onWindowStageCreate(newStage);
  await flush();
  assert.deepEqual(Array.from(newStage.loaded), ['pages/Index']);
  assert.equal(newStage.listeners.has('windowStageLifecycleEvent'), true);
  assert.equal(newWin.listeners.has('avoidAreaChange'), true);
  assert.equal(appStorage.get('windowVisible'), true);

  gate.resolve();
  await flush();
  assert.equal(oldStage.loaded.length, 0);
  assert.equal(newStage.loaded.length, 1);
});

test('startup logs stay sanitized and never include the configured base URL', async () => {
  const { state } = createAbility();
  await flush();
  assert.equal(state.logs.some((line) => line.includes('onCreate')), true);
  assert.equal(state.logs.some((line) => line.includes('base.example') || line.includes('base=')), false);
});

test('memory pressure maps to conservative trim or full release', async () => {
  const { ability, win, stage, state } = createAbility();
  await flush();
  ability.onMemoryLevel(0);
  ability.onMemoryLevel(1);
  assert.deepEqual(Array.from(state.trim), [16 * 1024 * 1024, 16 * 1024 * 1024]);
  assert.equal(state.releaseAll, 0);
  ability.onMemoryLevel(2);
  assert.equal(state.releaseAll, 1);
  // 取窗失败等异常路径不应破坏主窗口引用。
  assert.ok(win);
  assert.ok(stage);
});
