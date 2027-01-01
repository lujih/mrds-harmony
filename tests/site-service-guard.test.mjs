// SiteService authorization guard: fallback seed loops stop and activeBase is not published after consent loss.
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
  path.join(root, 'MrdsApp/entry/src/main/ets/service/SiteService.ets'),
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

function loadSiteService() {
  const calls = [];
  const report = { success: 0, failure: 0, routes: 0 };
  let getPageCachedImpl = async () => ({ html: '', url: '' });
  let fetchPageImpl = async () => ({ html: '', url: '' });
  const HttpAbortedError = class extends Error {
    constructor() {
      super('request aborted');
      this.name = 'HttpAbortedError';
    }
  };
  const HttpClient = {
    HttpAbortedError,
    originOf(url) {
      const m = /^(https?:\/\/[^/]+)/.exec(url);
      return m ? m[1] : '';
    },
    declaredOrigin() { return ''; },
    getPageCached(url, referer, cacheKey, ttl, accept, allowFallback, budgetMs) {
      calls.push({ kind: 'cached', url, budgetMs });
      return getPageCachedImpl(url, budgetMs);
    },
    fetchPage(url) {
      calls.push({ kind: 'page', url });
      return fetchPageImpl(url);
    }
  };
  const DomainResolver = {
    isContent: () => true,
    readyRoutes: () => [],
    warm() {},
    lineOf: () => '',
    async routes() {
      report.routes++;
      return [];
    },
    reportSuccess() { report.success++; },
    reportFailure() { report.failure++; }
  };
  const deps = {
    '../net/HttpClient': { Fetched: class {}, HttpClient, HttpAbortedError },
    './DomainResolver': { DomainResolver },
    './ParserConfig': { DetailRules: class {}, ParserConfig: { get: () => ({}) } },
    '../common/HtmlUtil': { HtmlUtil: { all: () => [], strip: () => '', pick: () => '', attr: () => '', abs: () => '', sliceFrom: () => '' } },
    '../model/Models': {
      CategoryInfo: class {},
      ContentBlock: class {},
      ContentSegment: class {},
      PostDetail: class {}
    },
    './Store': {
      Store: {
        customLine: () => '',
        baseUrl: () => 'https://base.test',
        OFFICIAL_LINES: ['https://official.test']
      }
    },
    '../common/Theme': { Fmt: {} }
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
  return {
    SiteService: context.exports.SiteService,
    calls,
    report,
    setGetPageCached(fn) { getPageCachedImpl = fn; },
    setFetchPage(fn) { fetchPageImpl = fn; }
  };
}

test('authorization loss while first seed response is pending prevents activeBase write and fallback', async () => {
  const env = loadSiteService();
  const gate = deferred();
  env.setGetPageCached(() => gate.promise);
  let active = true;
  env.SiteService.setSessionGuard(() => active);
  const loading = env.SiteService.fetchHtml('/');
  await flush();
  assert.equal(env.calls.length, 1);
  active = false;
  gate.resolve({ html: 'real content page', url: 'https://base.test/' });
  await assert.rejects(loading, (err) => err.name === 'HttpAbortedError');
  assert.equal(env.SiteService.activeBaseUrl(), '');
  assert.equal(env.calls.length, 1);
  assert.equal(env.report.success, 0);
  assert.equal(env.report.failure, 0);
});

test('authorization loss after a seed failure stops the route fallback loop', async () => {
  const env = loadSiteService();
  const gate = deferred();
  env.setGetPageCached((url) => {
    if (url.startsWith('https://base.test/')) {
      return gate.promise;
    }
    return Promise.resolve({ html: 'real content page', url });
  });
  let active = true;
  env.SiteService.setSessionGuard(() => active);
  const loading = env.SiteService.fetchHtml('/');
  await flush();
  assert.equal(env.calls.length, 1);
  active = false;
  gate.reject(new Error('seed timed out'));
  await assert.rejects(loading, (err) => err.name === 'HttpAbortedError');
  assert.equal(env.calls.length, 1);
  assert.equal(env.report.failure, 0);
  assert.equal(env.report.routes, 0);
});

test('authorized request still publishes activeBase after content succeeds', async () => {
  const env = loadSiteService();
  env.setGetPageCached(async () => ({ html: 'real content page', url: 'https://base.test/' }));
  env.SiteService.setSessionGuard(() => true);
  const html = await env.SiteService.fetchHtml('/');
  assert.equal(html, 'real content page');
  assert.equal(env.SiteService.activeBaseUrl(), 'https://base.test');
  assert.equal(env.report.success, 1);
});

test('old window guard closure cannot write activeBase after a new window guard replaces it', async () => {
  const env = loadSiteService();
  const gate = deferred();
  let requestImpl = () => gate.promise;
  env.setGetPageCached((url) => requestImpl(url));
  let activeA = true;
  env.SiteService.setSessionGuard(() => activeA);
  const oldRequest = env.SiteService.fetchHtml('/');
  await flush();
  assert.equal(env.calls.length, 1);

  // 窗口 A 结束，新窗口 B 已授权并替换全局 guard。
  activeA = false;
  env.SiteService.setSessionGuard(() => true);
  requestImpl = async (url) => ({ html: 'new window content', url: 'https://base.test/' });
  await env.SiteService.fetchHtml('/');
  assert.equal(env.SiteService.activeBaseUrl(), 'https://base.test');

  gate.resolve({ html: 'stale old window content', url: 'https://old-line.test/' });
  await assert.rejects(oldRequest, (err) => err.name === 'HttpAbortedError');
  assert.equal(env.SiteService.activeBaseUrl(), 'https://base.test');
});
