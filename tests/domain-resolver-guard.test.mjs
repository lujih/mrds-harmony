// DomainResolver authorization guard: stale forced probes must abort before new network work.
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
  path.join(root, 'MrdsApp/entry/src/main/ets/service/DomainResolver.ets'),
  'utf8'
).replace(/\r\n/g, '\n');

function deferred() {
  let resolve;
  const promise = new Promise((res) => { resolve = res; });
  return { promise, resolve };
}

async function flush() {
  for (let i = 0; i < 10; i++) {
    await new Promise((resolve) => setImmediate(resolve));
  }
}

function loadResolver(fetchImpl) {
  const calls = [];
  const HttpClient = {
    fetchPageQuick(url) {
      calls.push(url);
      return fetchImpl(url);
    },
    originOf(url) {
      return url.replace(/\/$/, '');
    }
  };
  const RoutePool = class {};
  const RouteLine = class {
    constructor(role, label, entry, target, candidates) {
      this.role = role;
      this.label = label;
      this.entry = entry;
      this.target = target;
      this.candidates = candidates;
    }
  };
  const deps = {
    '@kit.ArkData': { preferences: {} },
    '@kit.AbilityKit': {},
    './RouteConfig': {
      RouteConfig: {
        snapshot: () => ({ source: 'test', sequence: 1 }),
        routes: () => [{
          role: 'domestic',
          label: '国内访问',
          entry: 'https://entry.test',
          targets: ['https://target.test']
        }]
      },
      RoutePool,
      RouteLine
    },
    './Store': {
      Store: {
        customLine: () => '',
        baseUrl: () => 'https://old.test',
        setBase: async () => undefined,
        labelOf: () => ''
      }
    },
    '../common/SiteConfig': {
      SiteConfig: {
        DOMESTIC_LINE: 'https://domestic.test',
        OVERSEAS_LINE: 'https://overseas.test',
        routeConfigUrls: () => []
      }
    },
    '../net/HttpClient': { HttpClient },
    '../common/HtmlUtil': { HtmlUtil: { all: () => [] } }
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
    JSON
  };
  vm.createContext(context);
  const js = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }
  }).outputText;
  vm.runInContext(js, context);
  return { DomainResolver: context.exports.DomainResolver, calls };
}

test('forced probe aborts after waiting for an old task when authorization is lost', async () => {
  const gates = new Map();
  const env = loadResolver((url) => {
    const gate = deferred();
    gates.set(url, gate);
    return gate.promise;
  });
  let active = true;
  env.DomainResolver.setSessionGuard(() => active);
  const warm = env.DomainResolver.routes();
  await flush();
  assert.equal(env.calls.length, 2);

  const forced = env.DomainResolver.force(() => active);
  active = false;
  for (const [url, gate] of gates.entries()) {
    gate.resolve({ html: '', url });
  }
  assert.equal(await forced, 'aborted');
  await warm;
  assert.equal(env.calls.length, 2);
});

test('authorization loss during emergency release-page wait prevents follow-up discovery', async () => {
  const releaseGate = deferred();
  const env = loadResolver((url) => {
    if (url.includes('ybml.html')) {
      return releaseGate.promise;
    }
    return Promise.resolve({ html: '', url });
  });
  let active = true;
  const forced = env.DomainResolver.force(() => active);
  await flush();
  assert.ok(env.calls.some((url) => url.includes('ybml.html')));

  active = false;
  releaseGate.resolve({ html: '', url: 'https://release.test' });
  assert.equal(await forced, 'aborted');
  await flush();
  assert.equal(env.calls.filter((url) => url.includes('ybml.html')).length, 1);
  assert.equal(env.calls.length, 3);
});

test('stale probe failure cannot overwrite a newer successful resolution', async () => {
  let phase = 'old';
  const oldGates = [];
  const contentHtml = 'post-card-container' + 'x'.repeat(2100);
  const env = loadResolver((url) => {
    if (phase === 'old') {
      const gate = deferred();
      oldGates.push({ url, gate });
      return gate.promise;
    }
    if (url.includes('target.test')) {
      return Promise.resolve({ html: contentHtml, url });
    }
    return Promise.resolve({ html: '', url });
  });
  const oldProbe = env.DomainResolver.resolve(() => true);
  await flush();
  assert.equal(oldGates.length, 2);

  phase = 'new';
  const newOutcome = await env.DomainResolver.resolve(() => true);
  assert.equal(newOutcome.applied, true);
  const successStatus = env.DomainResolver.status();
  assert.equal(successStatus.lastAttemptOk, true);
  assert.ok(successStatus.savedAt > 0);

  for (const { url, gate } of oldGates) {
    gate.resolve({ html: '', url });
  }
  const oldOutcome = await oldProbe;
  assert.equal(oldOutcome.aborted, true);
  assert.equal(oldOutcome.applied, false);
  const finalStatus = env.DomainResolver.status();
  assert.equal(finalStatus.lastAttemptOk, true);
  assert.equal(finalStatus.savedAt, successStatus.savedAt);
  assert.match(finalStatus.lastError, /^$/);
});
