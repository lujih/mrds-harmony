// UpdateService tests: execute the real ArkTS source via TypeScript transpile,
// replacing only HarmonyOS Kit imports with deterministic fakes.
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
  path.join(process.env.DEVECO_STUDIO_HOME || 'D:\\DevEco Studio', 'sdk') || '';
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
const source = fs.readFileSync(path.join(root, 'MrdsApp/entry/src/main/ets/service/UpdateService.ets'), 'utf8')
  .replace(/\r\n/g, '\n');
const HASH = 'a'.repeat(64);
const RELEASE_TAG = 'v1.8.0';
const RELEASE_PAGE = `https://github.com/lujih/mrds-harmony/releases/tag/${RELEASE_TAG}`;

function release(tag = RELEASE_TAG, extra = {}) {
  return {
    status: 200,
    headers: {},
    body: JSON.stringify({
      tag_name: tag,
      body: '测试发布说明',
      draft: false,
      prerelease: false,
      assets: [{
        name: `mrds-${tag.replace(/^v/, '')}.hap`,
        browser_download_url: `https://github.com/lujih/mrds-harmony/releases/download/${tag}/mrds-${tag.replace(/^v/, '')}.hap`,
        size: 2276541,
        digest: `sha256:${HASH}`
      }],
      ...extra
    })
  };
}

function netError(code) {
  return Object.assign(new Error('Internet error'), { code });
}

function loadModule(deps, warnings = []) {
  const context = { exports: {}, require: (name) => deps[name] ?? {}, console: { warn: (...args) => warnings.push(args.join(' ')), error() {}, info() {} } };
  vm.createContext(context);
  const js = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }
  }).outputText;
  vm.runInContext(js, context);
  return context.exports;
}

function harness({
  rcpQueue = [release()],
  httpQueue = [],
  versionName = '1.7.0',
  appVersion = '1.7.0',
  rcpHook = null,
  httpHook = null
} = {}) {
  const calls = [];
  const sessions = [];
  const requests = [];
  const warnings = [];
  const next = (queue) => {
    const value = queue.shift();
    if (value instanceof Error) throw value;
    if (!value) throw netError(999);
    return value;
  };
  const rcp = {
    Request: class {
      constructor(url, method, headers) {
        Object.assign(this, { url, method, headers });
      }
    },
    createSession(config) {
      const session = {
        config,
        closed: false,
        async fetch(req) {
          calls.push({ kind: 'rcp', req, config });
          if (rcpHook) {
            return await rcpHook(req);
          }
          const r = next(rcpQueue);
          return { statusCode: r.status, headers: r.headers, toString: () => r.body };
        },
        close() { session.closed = true; }
      };
      sessions.push(session);
      return session;
    }
  };
  const http = {
    RequestMethod: { GET: 'GET' },
    HttpDataType: { STRING: 'STRING' },
    createHttp() {
      const request = {
        closed: false,
        async request(url, options) {
          calls.push({ kind: 'http', url, options });
          if (httpHook) {
            return await httpHook(url, options);
          }
          const r = next(httpQueue);
          return { responseCode: r.status, result: r.body, header: r.headers };
        },
        destroy() { request.closed = true; }
      };
      requests.push(request);
      return request;
    }
  };
  const deps = {
    '@kit.AbilityKit': {
      bundleManager: {
        BundleFlag: { GET_BUNDLE_INFO_DEFAULT: 0 },
        getBundleInfoForSelfSync: () => {
          if (versionName === null) throw new Error('bundle info unavailable');
          return { versionName, versionCode: 1000023 };
        }
      }
    },
    '@kit.RemoteCommunicationKit': { rcp },
    '@kit.NetworkKit': { http, connection: {} },
    '@kit.BasicServicesKit': {},
    '../common/SiteConfig': { SiteConfig: { APP_VERSION: appVersion } }
  };
  const { UpdateService, UpdateProxy } = loadModule(deps, warnings);
  return { UpdateService, UpdateProxy, calls, sessions, requests, warnings };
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

async function flush() {
  for (let i = 0; i < 6; i++) {
    await new Promise((resolve) => setImmediate(resolve));
  }
}

for (const [next, current, expected] of [
  ['1.8.0', '1.7.0', true], ['1.7.0', '1.7.0', false], ['1.6.99', '1.7.0', false],
  ['1.7.10', '1.7.9', true], ['1.10.0', '1.9.99', true], ['2.0.0', '1.99.99', true],
  ['v1.8.0', 'V1.7.0', true], ['1.7.0', '1.8.0', false]
]) {
  test(`semantic version comparison: ${next} vs ${current}`, () => {
    assert.equal(harness().UpdateService.isNewer(next, current), expected);
  });
}

test('invalid versions never invent an update or fall back to a constant', () => {
  const { UpdateService } = harness();
  for (const value of ['', '1.7', '1.7.0-beta', '01.7.0', '1.7.0.0', '999999999999999999999.0.0', 'vlatest']) {
    assert.throws(() => UpdateService.isNewer(value, '1.7.0'));
    assert.throws(() => UpdateService.isNewer('1.8.0', value));
  }
});

test('newer GitHub release maps tag, notes, canonical URL, HAP asset and digest', async () => {
  const h = harness();
  const r = await h.UpdateService.check();
  assert.equal(r.status, 'new');
  assert.equal(r.currentName, '1.7.0');
  assert.equal(r.versionName, '1.8.0');
  assert.equal(r.notes, '测试发布说明');
  assert.equal(r.url, RELEASE_PAGE);
  assert.equal(r.sha256, HASH);
  assert.equal(r.assetName, 'mrds-1.8.0.hap');
  assert.equal(r.assetSizeMb, '2.17 MB');
  assert.equal(h.calls.length, 1);
  assert.equal(h.calls[0].kind, 'rcp');
  assert.equal(h.calls[0].config.requestConfiguration.proxy, 'no-proxy');
  assert.equal(h.calls[0].config.requestConfiguration.transfer.autoRedirect, false);
  assert.equal(h.calls[0].req.url, 'https://api.github.com/repos/lujih/mrds-harmony/releases/latest');
  assert.equal(h.calls[0].req.headers['User-Agent'], 'Mrds-HarmonyOS');
  assert.equal(h.calls[0].req.headers.Accept, 'application/vnd.github+json');
  assert.equal(h.calls[0].req.headers.Authorization, undefined);
  assert.equal(h.sessions[0].closed, true);
  assert.equal(h.requests.length, 0);
});

test('same or older release is latest, not an update', async () => {
  for (const tag of ['v1.7.0', 'v1.5.2']) {
    const h = harness({ rcpQueue: [release(tag)] });
    const r = await h.UpdateService.check();
    assert.equal(r.status, 'latest');
    assert.equal(r.message, '当前已是最新版本 v1.7.0');
    assert.equal(r.url, `https://github.com/lujih/mrds-harmony/releases/tag/${tag}`);
  }
});

test('asset with uppercase digest is normalized and missing digest stays empty', async () => {
  const h = harness({ rcpQueue: [release(RELEASE_TAG, { assets: [{ name: 'mrds-1.8.0.HAP', browser_download_url: 'https://github.com/lujih/mrds-harmony/releases/download/v1.8.0/mrds-1.8.0.HAP', size: 1, digest: `sha256:${'AB'.repeat(32)}` }] })] });
  assert.equal((await h.UpdateService.check()).sha256, 'ab'.repeat(32));
  const h2 = harness({ rcpQueue: [release(RELEASE_TAG, { assets: [{ name: 'mrds-1.8.0.hap', browser_download_url: 'https://github.com/lujih/mrds-harmony/releases/download/v1.8.0/mrds-1.8.0.hap' }] })] });
  const r2 = await h2.UpdateService.check();
  assert.equal(r2.status, 'new');
  assert.equal(r2.sha256, '');
  assert.equal(r2.assetSizeMb, '');
});

test('RCP network error falls back to independent HTTP without proxy and closes resources', async () => {
  const h = harness({ rcpQueue: [netError(1007900999)], httpQueue: [release()] });
  const r = await h.UpdateService.check();
  assert.equal(r.status, 'new');
  assert.deepEqual(h.calls.map((c) => c.kind), ['rcp', 'http']);
  assert.equal(h.calls[1].options.usingProxy, false);
  assert.equal(h.calls[1].options.header['User-Agent'], 'Mrds-HarmonyOS');
  assert.equal(h.calls[1].options.expectDataType, 'STRING');
  assert.equal(h.calls[1].options.usingCache, false);
  assert.equal(h.sessions[0].closed, true);
  assert.equal(h.requests[0].closed, true);
});

test('custom proxy is passed only to the HTTP transport and never bypassed', async () => {
  const h = harness({ rcpQueue: [release()], httpQueue: [release()] });
  const p = new h.UpdateProxy();
  p.enabled = true;
  p.host = '127.0.0.1';
  p.port = 7890;
  const r = await h.UpdateService.check(p);
  assert.equal(r.status, 'new');
  assert.deepEqual(h.calls.map((c) => c.kind), ['http']);
  assert.equal(h.calls[0].options.usingProxy.host, '127.0.0.1');
  assert.equal(h.calls[0].options.usingProxy.port, 7890);
  assert.equal(h.calls[0].options.usingProxy.exclusionList.length, 0);
  assert.equal(h.requests[0].closed, true);
});

test('custom proxy failure reports proxy hint and does not fall back to direct', async () => {
  const h = harness({ httpQueue: [netError(2300999)] });
  const p = new h.UpdateProxy();
  p.enabled = true;
  const r = await h.UpdateService.check(p);
  assert.equal(r.status, 'error');
  assert.match(r.message, /通过自定义代理连接 GitHub/);
  assert.deepEqual(h.calls.map((c) => c.kind), ['http']);
  assert.equal(h.requests[0].closed, true);
});

test('total network failure produces a useful message and closes every object', async () => {
  const h = harness({ rcpQueue: [netError(1007900999)], httpQueue: [netError(2300999)] });
  const r = await h.UpdateService.check();
  assert.equal(r.status, 'error');
  assert.match(r.message, /无法连接 GitHub.*2300999/);
  assert.equal(h.calls.length, 2);
  assert.equal(h.sessions.every((s) => s.closed), true);
  assert.equal(h.requests.every((q) => q.closed), true);
});

test('timeouts produce a distinct user-facing error', async () => {
  const h = harness({ rcpQueue: [netError(1007900028)], httpQueue: [netError(2300028)] });
  const r = await h.UpdateService.check();
  assert.equal(r.status, 'error');
  assert.match(r.message, /连接 GitHub 超时/);
});

test('primary rate limit stops retries and blocks immediate repeated checks', async () => {
  const h = harness({ rcpQueue: [{ status: 403, body: 'rate limit exceeded', headers: { 'X-RateLimit-Remaining': '0', 'Retry-After': '120' } }] });
  const first = await h.UpdateService.check();
  assert.match(first.message, /过于频繁/);
  const second = await h.UpdateService.check();
  assert.match(second.message, /过于频繁/);
  assert.equal(h.calls.length, 1);
  assert.equal(h.requests.length, 0);
  assert.equal(h.sessions[0].closed, true);
});

test('429 is rate limited and ordinary 403 remains a service error', async () => {
  const limited = harness({ rcpQueue: [{ status: 429, body: 'slow down', headers: {} }] });
  assert.match((await limited.UpdateService.check()).message, /过于频繁/);
  assert.equal(limited.calls.length, 1);
  const forbidden = harness({ rcpQueue: [{ status: 403, body: 'forbidden', headers: {} }] });
  const r = await forbidden.UpdateService.check();
  assert.equal(r.status, 'error');
  assert.match(r.message, /HTTP 403/);
  assert.doesNotMatch(r.message, /过于频繁/);
});

test('404, 500, malformed JSON and HTML never report an update', async () => {
  const cases = [
    [{ status: 404, body: '{}', headers: {} }, /暂无可用的正式发布版本/],
    [{ status: 500, body: 'oops', headers: {} }, /HTTP 500/],
    [{ status: 200, body: '{bad', headers: {} }, /返回内容异常/],
    [{ status: 200, body: '<html>proxy</html>', headers: {} }, /返回内容异常/]
  ];
  for (const [response, pattern] of cases) {
    const h = harness({ rcpQueue: [response] });
    const r = await h.UpdateService.check();
    assert.equal(r.status, 'error');
    assert.match(r.message, pattern);
    assert.equal(h.calls.length, 1);
    assert.equal(h.sessions[0].closed, true);
  }
});

test('draft, prerelease, malformed metadata, missing HAP and invalid tags are rejected', async () => {
  const bad = [
    { status: 200, body: 'null', headers: {} }, { status: 200, body: '[]', headers: {} },
    release(RELEASE_TAG, { draft: true }), release(RELEASE_TAG, { prerelease: true }),
    release('latest'), release('v1.8'), { status: 200, body: JSON.stringify({ tag_name: 'v1.8.0', draft: false, prerelease: false, assets: [] }), headers: {} },
    release(RELEASE_TAG, { assets: [{ name: 'notes.txt', browser_download_url: 'https://github.com/x', size: 1 }] }),
    release(RELEASE_TAG, { assets: [{ name: 'a.hap', browser_download_url: 'http://insecure', size: 1 }] })
  ];
  for (const response of bad) {
    const r = await harness({ rcpQueue: [response] }).UpdateService.check();
    assert.equal(r.status, 'error');
  }
});

test('null release notes become empty text; invalid local version yields error', async () => {
  const h = harness({ rcpQueue: [release(RELEASE_TAG, { body: null })] });
  const ok = await h.UpdateService.check();
  assert.equal(ok.status, 'new');
  assert.equal(ok.notes, '');
  const bad = harness({ rcpQueue: [release()], versionName: 'dev' });
  const r = await bad.UpdateService.check();
  assert.equal(r.status, 'error');
  assert.match(r.message, /无法读取当前版本/);
  const missing = harness({ versionName: null, appVersion: '1.7.0' });
  assert.equal(missing.UpdateService.currentName(), '1.7.0');
});

test('window authorization loss during RCP request does not start fallback HTTP', async () => {
  const gate = deferred();
  const h = harness({
    rcpHook: async () => {
      await gate.promise;
      throw netError(1007900028);
    }
  });
  let active = true;
  h.UpdateService.setSessionGuard(() => active);
  const pending = h.UpdateService.check();
  assert.equal(h.calls.length, 1);
  assert.equal(h.calls[0].kind, 'rcp');
  active = false;
  gate.resolve();
  const result = await pending;
  assert.equal(result.status, 'error');
  assert.deepEqual(h.calls.map((entry) => entry.kind), ['rcp']);
  assert.equal(h.requests.length, 0);
  assert.equal(h.sessions[0].closed, true);
});

test('destroyed page guard prevents HTTP fallback even when session guard stays valid', async () => {
  const gate = deferred();
  const h = harness({
    rcpHook: async () => {
      await gate.promise;
      throw netError(1007900028);
    }
  });
  let pageAlive = true;
  h.UpdateService.setSessionGuard(() => true);
  const pending = h.UpdateService.check(undefined, () => pageAlive);
  assert.equal(h.calls.length, 1);
  pageAlive = false;
  gate.resolve();
  const result = await pending;
  assert.equal(result.status, 'error');
  assert.equal(h.calls.length, 1);
  assert.equal(h.requests.length, 0);
});

test('valid authorization preserves RCP timeout fallback to HTTP', async () => {
  const h = harness({ rcpQueue: [netError(1007900028)], httpQueue: [release()] });
  h.UpdateService.setSessionGuard(() => true);
  const result = await h.UpdateService.check(undefined, () => true);
  assert.equal(result.status, 'new');
  assert.deepEqual(h.calls.map((entry) => entry.kind), ['rcp', 'http']);
});
