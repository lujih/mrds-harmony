// 远程线路配置：签名、正文一致性、客户端公钥与监测脚本解析的离线契约测试。
import assert from 'node:assert';
import { createHash, createPublicKey, verify } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { isContentPage, parseReleaseLines, solveChallenge } from '../scripts/monitor_routes.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const read = (path) => readFileSync(join(root, path), 'utf8');
let failed = 0;
const check = (name, fn) => {
  try {
    fn();
    console.log('  ✓ ' + name);
  } catch (e) {
    failed++;
    console.log('  ✗ ' + name + '\n    ' + (e?.message || String(e)));
  }
};

const config = JSON.parse(read('route-config.json'));
const envelope = JSON.parse(read('routes.json'));
const site = read('MrdsApp/entry/src/main/ets/common/SiteConfig.ets');
const routeConfig = read('MrdsApp/entry/src/main/ets/service/RouteConfig.ets');
const parser = read('MrdsApp/entry/src/main/ets/service/ParserConfig.ets');
const appProfile = read('MrdsApp/AppScope/app.json5');
const publicKeyB64 = /ROUTE_CONFIG_PUBLIC_KEY:\s*string\s*=\s*'([^']+)'/.exec(site)?.[1] || '';
const publicKey = publicKeyB64 ? createPublicKey({
  key: Buffer.from(publicKeyB64, 'base64'), format: 'der', type: 'spki'
}) : null;
const payloadBytes = Buffer.from(envelope.payload, 'base64url');
const signatureBytes = Buffer.from(envelope.signature, 'base64url');

console.log('route config');

check('route-config.json 内容完整且为 HTTPS', () => {
  assert.equal(config.schema, 1);
  assert.ok(Number.isInteger(config.version) && config.version >= 1);
  assert.match(config.updatedAt, /^\d{4}-\d{2}-\d{2}$/);
  assert.ok(Number.isInteger(config.minClientVersion) && config.minClientVersion >= 0);
  for (const key of ['homeway', 'canonical']) {
    assert.ok(Array.isArray(config.routes[key]) && config.routes[key].length > 0);
    for (const url of config.routes[key]) assert.match(url, /^https:\/\//);
  }
  assert.ok(Array.isArray(config.routes.suffixes) && config.routes.suffixes.length > 0);
  for (const suffix of config.routes.suffixes) assert.match(suffix, /^[a-z0-9-]+(?:\.[a-z0-9-]+)+$/);
});

check('routes.json 信封使用正确算法与 keyId', () => {
  assert.equal(envelope.schema, 1);
  assert.equal(envelope.keyId, 'mrds-routes-2026-12');
  assert.equal(envelope.alg, 'ECC256|SHA256');
  assert.match(envelope.payload, /^[A-Za-z0-9_-]+$/);
  assert.match(envelope.signature, /^[A-Za-z0-9_-]+$/);
});

check('客户端内置公钥存在且为 P-256 SPKI', () => {
  assert.ok(publicKey, '缺少 ROUTE_CONFIG_PUBLIC_KEY');
  assert.equal(publicKey.asymmetricKeyType, 'ec');
  assert.equal(publicKey.asymmetricKeyDetails.namedCurve, 'prime256v1');
  assert.match(site, /ROUTE_CONFIG_KEY_ID:\s*string = 'mrds-routes-2026-12'/);
});

check('routes.json 签名通过，正文与 route-config.json 一致', () => {
  assert.equal(verify('sha256', payloadBytes, publicKey, signatureBytes), true);
  assert.deepEqual(JSON.parse(payloadBytes.toString('utf8')), config);
});

check('篡改正文或签名后验签失败', () => {
  const tampered = Buffer.from(payloadBytes);
  tampered[tampered.length - 2] ^= 1;
  assert.equal(verify('sha256', tampered, publicKey, signatureBytes), false);
  const badSig = Buffer.from(signatureBytes);
  badSig[10] ^= 1;
  assert.equal(verify('sha256', payloadBytes, publicKey, badSig), false);
});

check('最低客户端版本与内置兜底版本配置正确', () => {
  const code = Number(/APP_VERSION_CODE:\s*number = (\d+)/.exec(site)?.[1]);
  const bundleCode = Number(/"versionCode":\s*(\d+)/.exec(appProfile)?.[1]);
  assert.ok(Number.isInteger(code) && code > 0);
  assert.equal(code, bundleCode, 'SiteConfig.APP_VERSION_CODE 必须与 app.json5 同步');
  assert.ok(config.minClientVersion <= code);
  assert.match(routeConfig, /version:\s*1,[\s\S]*?routes:\s*\{[\s\S]*?homeway:\s*\['https:\/\/army\.rdsfxgry\.cc\/ybml\.html'\],[\s\S]*?canonical:\s*\['https:\/\/mrds116\.com', 'https:\/\/mrds\.com'\],[\s\S]*?suffixes:\s*\['kkwgwamn\.cc', 'zolykxbts\.cc', 'sxmddjtxj\.cc', 'rdsfxgry\.cc', 'drdvdthsg\.cc'\]/);
  assert.ok(config.version > 1);
  assert.match(routeConfig, /ECC256\|SHA256/);
  assert.match(routeConfig, /verifier\.verify\(dataBlob, signBlob\)/);
  assert.match(routeConfig, /RouteConfig\.source = '缓存'/);
  assert.match(routeConfig, /已保留最后可用配置 v/);
  assert.match(routeConfig, /static sourceName\(source: string\): string/);
  assert.match(routeConfig, /private static isValidRoutes\(routes: RoutesRules\): boolean/);
  assert.doesNotMatch(routeConfig, /ParserConfig/);
  assert.doesNotMatch(parser, /RoutesRules|routes:\s*RoutesRules|static isValidRoutes|checkRoutes|checkHttpsUrl/);
});

check('远程配置有多个独立 HTTPS 源，旧 Parser 远程刷新保持关闭', () => {
  assert.match(site, /https:\/\/raw\.githubusercontent\.com\/lujih\/mrds-harmony\/main\/routes\.json/);
  assert.match(site, /https:\/\/fastly\.jsdelivr\.net\/gh\/lujih\/mrds-harmony@main\/routes\.json/);
  assert.match(site, /https:\/\/gcore\.jsdelivr\.net\/gh\/lujih\/mrds-harmony@main\/routes\.json/);
  assert.match(site, /https:\/\/cdn\.jsdelivr\.net\/gh\/lujih\/mrds-harmony@main\/routes\.json/);
  assert.match(site, /CHANNEL_PARSER_URL:\s*string = ''/);
});

check('发布页解析可从新 HTML 取到国内/海外两条官方线路', () => {
  const html = [
    '<blockquote class="article-address">',
    '<p><span>国内访问</span><a href="https://mrds116.com"><span>https://mrds116.com</span></a></p>',
    '<p><span>永久地址</span><a href="https://mrds.com"><span>https://mrds.com</span></a></p>',
    '</blockquote>'
  ].join('\n');
  assert.deepEqual(parseReleaseLines(html), [
    { kind: 'domestic', url: 'https://mrds116.com' },
    { kind: 'overseas', url: 'https://mrds.com' }
  ]);
});

check('真实内容页校验与 PoW 求解器可用', () => {
  assert.equal(isContentPage('<html>' + 'x'.repeat(2100) + 'post-card-container</html>'), true);
  assert.equal(isContentPage('post-card-container'), false);
  const seed = 'route-monitor-unit-test';
  const nonce = solveChallenge(seed);
  assert.equal(createHash('sha256').update(seed + ':' + nonce).digest('hex').slice(0, 3), '000');
});

check('监测工作流定时执行、写入前验签并依赖独立 Secret', () => {
  const wf = read('.github/workflows/route-monitor.yml');
  assert.match(wf, /cron: '\*\/30 \* \* \* \*'/);
  assert.match(wf, /monitor_routes\.mjs --apply/);
  assert.match(wf, /secrets\.MRDS_ROUTE_SIGNING_KEY/);
  assert.match(wf, /sign_route_config\.mjs --in route-config\.json --out routes\.json/);
  assert.match(wf, /node tests\/route-config\.test\.mjs/);
});

console.log('');
if (failed > 0) {
  console.error(`FAILED: ${failed} check(s)`);
  process.exit(1);
}
console.log('ALL PASS');
