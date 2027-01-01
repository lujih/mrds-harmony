// 线路控制面签名快照、候选池生成器、客户端接入与工作流契约测试。
import assert from 'node:assert';
import { createHash, createPublicKey, verify } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, isAbsolute, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  buildSnapshotPayload, isContentPage, loadPreviousPayload, parseReleaseLines,
  solveChallenge, validateSeeds
} from '../scripts/monitor_routes.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const resolvePath = (path) => isAbsolute(path) ? path : join(root, path);
const read = (path) => readFileSync(resolvePath(path), 'utf8');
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

const seeds = JSON.parse(read('route-seeds.json'));
const envelopePath = process.env.ROUTE_SNAPSHOT_UNDER_TEST || 'tests/fixtures/routes.signed.json';
const envelope = JSON.parse(read(envelopePath));
const snapshot = JSON.parse(Buffer.from(envelope.payload, 'base64url').toString('utf8'));
const site = read('MrdsApp/entry/src/main/ets/common/SiteConfig.ets');
const routeConfig = read('MrdsApp/entry/src/main/ets/service/RouteConfig.ets');
const resolver = read('MrdsApp/entry/src/main/ets/service/DomainResolver.ets');
const parser = read('MrdsApp/entry/src/main/ets/service/ParserConfig.ets');
const appProfile = read('MrdsApp/AppScope/app.json5');
const publicKeyB64 = /ROUTE_CONFIG_PUBLIC_KEY:\s*string\s*=\s*'([^']+)'/.exec(site)?.[1] || '';
const publicKey = publicKeyB64 ? createPublicKey({
  key: Buffer.from(publicKeyB64, 'base64'), format: 'der', type: 'spki'
}) : null;
const payloadBytes = Buffer.from(envelope.payload, 'base64url');
const signatureBytes = Buffer.from(envelope.signature, 'base64url');

console.log('route control snapshot');

check('人工种子只包含发布页地址且格式合法', () => {
  assert.deepEqual(validateSeeds(seeds), seeds);
  assert.match(read('route-seeds.json'), /"releasePages"/);
  assert.equal(existsSync(join(root, 'route-config.json')), false, '旧混合配置应移除');
  assert.equal(existsSync(join(root, 'routes.json')), false, '快照只发布到 route-data 分支');
});

check('候选池快照 schema 2、序号与角色合法', () => {
  assert.equal(snapshot.schema, 2);
  assert.ok(Number.isInteger(snapshot.sequence) && snapshot.sequence >= 1);
  assert.match(snapshot.generatedAt, /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/);
  assert.ok(snapshot.refreshAfterSec >= 60 && snapshot.refreshAfterSec <= 3600);
  assert.ok(snapshot.minClientVersion <= Number(/"versionCode":\s*(\d+)/.exec(appProfile)?.[1]));
  assert.ok(Array.isArray(snapshot.routes) && snapshot.routes.length >= 1 && snapshot.routes.length <= 4);
  const roles = new Set();
  let targetCount = 0;
  for (const pool of snapshot.routes) {
    assert.match(pool.role, /^[a-z][a-z0-9-]{1,15}$/);
    assert.ok(!roles.has(pool.role));
    roles.add(pool.role);
    assert.ok(typeof pool.label === 'string' && pool.label.length > 0);
    assert.match(pool.entry, /^https:\/\//);
    assert.ok(Array.isArray(pool.targets) && pool.targets.length <= 10);
    assert.equal(new Set(pool.targets).size, pool.targets.length);
    for (const target of pool.targets) assert.match(target, /^https:\/\//);
    targetCount += pool.targets.length;
  }
  assert.ok(roles.has('domestic'));
  assert.ok(targetCount > 0);
});

check('routes.signed.json 信封与 P-256 签名通过', () => {
  assert.equal(envelope.schema, 2);
  assert.equal(envelope.keyId, 'mrds-routes-2026-12');
  assert.equal(envelope.alg, 'ECC256|SHA256');
  assert.ok(publicKey, '缺少 ROUTE_CONFIG_PUBLIC_KEY');
  assert.equal(publicKey.asymmetricKeyType, 'ec');
  assert.equal(publicKey.asymmetricKeyDetails.namedCurve, 'prime256v1');
  assert.equal(verify('sha256', payloadBytes, publicKey, signatureBytes), true);
  assert.deepEqual(snapshot, JSON.parse(Buffer.from(envelope.payload, 'base64url').toString('utf8')));
});

check('篡改正文或签名后验签失败', () => {
  const tampered = Buffer.from(payloadBytes);
  tampered[tampered.length - 2] ^= 1;
  assert.equal(verify('sha256', tampered, publicKey, signatureBytes), false);
  const badSig = Buffer.from(signatureBytes);
  badSig[10] ^= 1;
  assert.equal(verify('sha256', payloadBytes, publicKey, badSig), false);
});

check('客户端只接受 schema 2、动态刷新周期与候选池', () => {
  const code = Number(/APP_VERSION_CODE:\s*number = (\d+)/.exec(site)?.[1]);
  const bundleCode = Number(/"versionCode":\s*(\d+)/.exec(appProfile)?.[1]);
  assert.equal(code, bundleCode);
  assert.match(routeConfig, /export interface RoutePool[\s\S]*?role: string;[\s\S]*?entry: string;[\s\S]*?targets: string\[\];/);
  assert.match(routeConfig, /schema:\s*2,[\s\S]*?sequence:\s*0,[\s\S]*?refreshAfterSec:\s*600/);
  assert.match(routeConfig, /payload\.refreshAfterSec/);
  assert.match(routeConfig, /private static isValidRoutePools\(routes: RoutePool\[\]\): boolean/);
  assert.match(routeConfig, /MAX_TARGETS_PER_POOL: number = 10/);
  assert.match(routeConfig, /verifier\.verify\(dataBlob, signBlob\)/);
  assert.match(routeConfig, /RouteConfig\.source = '缓存'/);
  assert.match(routeConfig, /已保留最后可用清单 #/);
  assert.match(routeConfig, /static sourceName\(source: string\): string/);
  assert.doesNotMatch(routeConfig, /ParserConfig|homeway|suffixes/);
  assert.doesNotMatch(parser, /RoutesRules|routes:\s*RoutesRules|static isValidRoutes|checkRoutes|checkHttpsUrl/);
});

check('客户端从签名候选池本地并发探测并按延迟选最快', () => {
  assert.match(resolver, /export class RouteLine[\s\S]*?candidates: string\[\] = \[\];/);
  assert.match(resolver, /lastAttemptOk: boolean = false;[\s\S]*?attemptTarget: string = '';/);
  assert.match(resolver, /private static async probePools\(pools: RoutePool\[\], guard: \(\) => boolean\): Promise<RouteLine\[\]>/);
  assert.match(resolver, /verified\.sort\(\(a: TimedCandidate, b: TimedCandidate\): number => a\.latencyMs - b\.latencyMs\)/);
  assert.match(resolver, /private static async emergencyResolve\(guard: \(\) => boolean\): Promise<EmergencyResult>/);
  assert.match(resolver, /RouteConfig\.routes\(\), guard/);
  assert.doesNotMatch(resolver, /RouteConfig\.routes\(\)\.homeway|RouteConfig\.routes\(\)\.suffixes/);
});

check('四个稳定快照源指向独立 route-data 分支', () => {
  for (const base of ['raw.githubusercontent.com/lujih/mrds-harmony/route-data/routes.json',
    'fastly.jsdelivr.net/gh/lujih/mrds-harmony@route-data/routes.json',
    'gcore.jsdelivr.net/gh/lujih/mrds-harmony@route-data/routes.json',
    'cdn.jsdelivr.net/gh/lujih/mrds-harmony@route-data/routes.json']) {
    assert.ok(site.includes('https://' + base), base);
  }
  assert.doesNotMatch(site, /mrds-harmony\/main\/routes\.json/);
});

check('候选池生成器：首次发布、未变化不递增、变化递增且不保留错误入口的旧目标', () => {
  const discovered = {
    domestic: { entry: 'https://entry.example.com', targets: ['https://a.example.com'] },
    overseas: { entry: 'https://overseas.example.com', targets: ['https://ov.example.net'] }
  };
  const first = buildSnapshotPayload(null, discovered);
  assert.equal(first.unchanged, false);
  assert.equal(first.payload.sequence, 1);
  assert.equal(first.payload.routes[0].targets[0], 'https://a.example.com');
  const same = buildSnapshotPayload(first.payload, discovered);
  assert.equal(same.unchanged, true);
  assert.equal(same.payload.sequence, 1);
  const changed = buildSnapshotPayload(first.payload, {
    domestic: { entry: 'https://entry.example.com', targets: ['https://b.example.com'] },
    overseas: { entry: 'https://overseas.example.com', targets: [] }
  });
  assert.equal(changed.unchanged, false);
  assert.equal(changed.payload.sequence, 2);
  const movedEntry = buildSnapshotPayload(first.payload, {
    domestic: { entry: 'https://new-entry.example.com', targets: [] },
    overseas: { entry: 'https://overseas.example.com', targets: [] }
  });
  assert.deepEqual(movedEntry.payload.routes[0].targets, []);
  assert.deepEqual(movedEntry.payload.routes[1].targets, ['https://ov.example.net']);
  assert.throws(() => buildSnapshotPayload(null, {
    domestic: { entry: 'https://entry.example.com', targets: [] },
    overseas: { entry: 'https://overseas.example.com', targets: [] }
  }), /拒绝生成空快照/);
  assert.equal(loadPreviousPayload(resolvePath(envelopePath)).schema, 2);
});

check('发布页解析、真实内容校验与 PoW 求解器可离线测试', () => {
  const html = [
    '<p><span>国内访问</span><a href="https://mrdsc5.com"><span>mrdsc5</span></a></p>',
    '<p><span>永久地址</span><a href="https://mrds.com"><span>mrds</span></a></p>'
  ].join('\n');
  assert.deepEqual(parseReleaseLines(html), [
    { kind: 'domestic', url: 'https://mrdsc5.com' },
    { kind: 'overseas', url: 'https://mrds.com' }
  ]);
  assert.equal(isContentPage('<html>' + 'x'.repeat(2100) + 'post-card-container</html>'), true);
  assert.equal(isContentPage('post-card-container'), false);
  const seed = 'route-control-unit-test';
  const nonce = solveChallenge(seed);
  assert.equal(createHash('sha256').update(seed + ':' + nonce).digest('hex').slice(0, 3), '000');
});

check('Actions 每 10 分钟从种子生成并签名发布 route-data，不改种子', () => {
  const wf = read('.github/workflows/route-control.yml');
  assert.equal(existsSync(join(root, '.github/workflows/route-monitor.yml')), false);
  assert.match(wf, /cron: '\*\/10 \* \* \* \*'/);
  assert.match(wf, /route-seeds\.json/);
  assert.match(wf, /scripts\/monitor_routes\.mjs/);
  assert.match(wf, /--previous/);
  assert.match(wf, /secrets\.MRDS_ROUTE_SIGNING_KEY/);
  assert.match(wf, /sign_route_snapshot\.mjs/);
  assert.match(wf, /route-data/);
  assert.match(wf, /git push origin HEAD:route-data/);
  assert.doesNotMatch(wf, /route-monitor/);
});

console.log('');
if (failed > 0) {
  console.error(`FAILED: ${failed} check(s)`);
  process.exit(1);
}
console.log('ALL PASS');
