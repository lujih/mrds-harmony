// 发布一致性测试：版本号、路由注册、合规页面与 dist 产物。
import assert from 'node:assert';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const read = (p) => readFileSync(join(root, p), 'utf8');

const appJson = read('MrdsApp/AppScope/app.json5');
const versionCode = Number(/"versionCode"\s*:\s*(\d+)/.exec(appJson)[1]);
const versionName = /"versionName"\s*:\s*"([^"]+)"/.exec(appJson)[1];
const siteConfig = read('MrdsApp/entry/src/main/ets/common/SiteConfig.ets');
const configVersion = /APP_VERSION:\s*string\s*=\s*'([^']+)'/.exec(siteConfig)[1];

let failed = 0;
const check = (name, fn) => {
  try {
    fn();
    console.log('  ✓ ' + name);
  } catch (e) {
    failed++;
    console.log('  ✗ ' + name + '\n    ' + e.message);
  }
};

console.log('release consistency');
check('version.json matches AppScope/app.json5', () => {
  const v = JSON.parse(read('version.json'));
  assert.strictEqual(v.versionCode, versionCode);
  assert.strictEqual(v.versionName, versionName);
});
check('SiteConfig.APP_VERSION matches app.json5', () => assert.strictEqual(configVersion, versionName));
check('privacy page exists', () =>
  assert.ok(existsSync(join(root, 'MrdsApp/entry/src/main/ets/pages/PrivacyPage.ets'))));
check('privacy route registered', () => {
  const routes = JSON.parse(read('MrdsApp/entry/src/main/resources/base/profile/router_map.json'));
  const route = routes.routerMap.find((r) => r.name === 'privacy');
  assert.ok(route, 'privacy route missing');
  assert.strictEqual(route.buildFunction, 'PrivacyBuilder');
});
check('release docs exist', () => assert.ok(existsSync(join(root, 'docs/RELEASE.md'))));
check('release script exists', () => assert.ok(existsSync(join(root, 'scripts/release.sh'))));

check('in-app update: public GitHub Releases via dedicated service', () => {
  const update = read('MrdsApp/entry/src/main/ets/service/UpdateService.ets');
  assert.match(update, /https:\/\/api\.github\.com\/repos\/lujih\/mrds-harmony\/releases\/latest/);
  assert.match(update, /https:\/\/github\.com\/lujih\/mrds-harmony\/releases\/tag\//);
  assert.match(update, /RemoteCommunicationKit/);
  assert.match(read('MrdsApp/entry/src/main/ets/pages/AboutPage.ets'), /UpdateService\.check\(proxy, \(\): boolean => !this\.disposed\)/);
  assert.ok(!siteConfig.includes('CHANNEL_UPDATE_URL'));
});

if (existsSync(join(root, 'dist/version.json'))) {
  console.log('dist artifacts');
  const distManifest = JSON.parse(read('dist/version.json'));
  if (distManifest.versionCode === versionCode && distManifest.versionName === versionName) {
    check('dist version matches app version', () => {
      assert.match(distManifest.sha256, /^[0-9a-f]{64}$/);
      assert.ok(distManifest.url === '' || /\.hap$/.test(distManifest.url));
    });
    check('dist download page exists', () => assert.ok(existsSync(join(root, 'dist/download.html'))));
    check('SHA256SUMS matches version.json hash', () => {
      const sums = read('dist/SHA256SUMS').trim().split(/\s+/)[0];
      assert.strictEqual(sums, distManifest.sha256);
    });
  } else {
    console.log('  - dist 属于上一版本，不作为当前版本发布证据（当前版本未发布）');
  }
}

console.log('');
if (failed > 0) {
  console.error(`FAILED: ${failed} check(s)`);
  process.exit(1);
}
console.log('ALL PASS');
