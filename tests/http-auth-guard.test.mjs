// HttpClient authorization guard: retries and manual redirects/gateway hops stop after consent loss.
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
  path.join(root, 'MrdsApp/entry/src/main/ets/net/HttpClient.ets'),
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

function loadHttp(requestImpl) {
  const calls = [];
  const http = {
    HttpDataType: { STRING: 0, ARRAY_BUFFER: 1 },
    AddressFamily: { ONLY_V4: 0 },
    RequestMethod: { GET: 'GET', POST: 'POST' },
    createHttp() {
      return {
        request(url, options) {
          calls.push({ url, options });
          return requestImpl(url, options);
        },
        destroy() {}
      };
    }
  };
  const deps = {
    '@kit.NetworkKit': { connection: {}, http },
    '@kit.CryptoArchitectureKit': {
      cryptoFramework: {
        createMd() {
          throw new Error('challenge not expected in this test');
        }
      }
    },
    '@kit.BasicServicesKit': { BusinessError: class extends Error {} },
    '../service/Diag': {
      Diag: {
        netStage() {},
        netFail() {}
      }
    },
    '../service/HttpCache': {
      HttpCache: {
        async read() { return null; },
        async write() {}
      }
    },
    '../service/Store': {
      Store: {
        proxyEnabled: () => false
      }
    },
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
    Uint8Array,
    ArrayBuffer,
    JSON
  };
  vm.createContext(context);
  const js = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }
  }).outputText;
  vm.runInContext(js, context);
  return {
    HttpClient: context.exports.HttpClient,
    calls
  };
}

test('fetchPageQuick stops internal retry when authorization is lost during a failed probe', async () => {
  const gate = deferred();
  const env = loadHttp(() => gate.promise);
  let active = true;
  env.HttpClient.setSessionGuard(() => active);
  const fetching = env.HttpClient.fetchPageQuick('https://probe.test/');
  await flush();
  assert.equal(env.calls.length, 1);
  active = false;
  gate.reject(new Error('probe timeout'));
  await assert.rejects(fetching, (err) => err.name === 'HttpAbortedError');
  await new Promise((resolve) => setTimeout(resolve, 220));
  assert.equal(env.calls.length, 1);
});

for (const scenario of [
  {
    name: 'redirect',
    response: { responseCode: 302, result: '', header: { location: 'https://next.test/' } }
  },
  {
    name: 'gateway page',
    response: {
      responseCode: 200,
      result: '<html>加载中<script>location.replace("https://next.test/")</script></html>',
      header: {}
    }
  }
]) {
  test(`fetchPage does not follow ${scenario.name} after authorization loss while response is pending`, async () => {
    const gate = deferred();
    const env = loadHttp(() => gate.promise);
    let active = true;
    env.HttpClient.setSessionGuard(() => active);
    const fetching = env.HttpClient.fetchPage('https://entry.test/');
    await flush();
    assert.equal(env.calls.length, 1);
    active = false;
    gate.resolve(scenario.response);
    await assert.rejects(fetching, (err) => err.name === 'HttpAbortedError');
    await new Promise((resolve) => setTimeout(resolve, 220));
    assert.equal(env.calls.length, 1);
  });
}
