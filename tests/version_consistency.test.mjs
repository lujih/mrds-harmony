import assert from 'node:assert/strict';
import fs from 'node:fs';
import crypto from 'node:crypto';

const appJsonPath = new URL('../MrdsApp/AppScope/app.json5', import.meta.url);
const versionPath = new URL('../version.json', import.meta.url);
const siteConfigPath = new URL('../MrdsApp/entry/src/main/ets/common/SiteConfig.ets', import.meta.url);
const appJson = fs.readFileSync(appJsonPath, 'utf8');
const version = JSON.parse(fs.readFileSync(versionPath, 'utf8'));
const siteConfig = fs.readFileSync(siteConfigPath, 'utf8');

const name = appJson.match(/"versionName"\s*:\s*"([^"]+)"/)?.[1];
const code = Number(appJson.match(/"versionCode"\s*:\s*(\d+)/)?.[1]);
const configVersion = siteConfig.match(/APP_VERSION:\s*string\s*=\s*'([^']+)'/)?.[1];

assert.equal(version.versionName, name, 'version.json 与 app.json5 versionName 不一致');
assert.equal(version.versionCode, code, 'version.json 与 app.json5 versionCode 不一致');
assert.equal(configVersion, name, 'SiteConfig.APP_VERSION 与 app.json5 不一致');
assert.ok(Number.isInteger(code) && code >= 1000029, '新修复版本必须递增 versionCode，不能复用已发布版本');

// 只有标记为已发布（带正式 SHA）的版本才强制校验 dist；未发布开发版本不把旧 dist 当当前产物。
if (version.sha256) {
  assert.match(version.sha256, /^[0-9a-f]{64}$/, '已发布版本的 sha256 格式错误');
  const assetName = `Mrds-HarmonyOS-${name}.hap`;
  const hapPath = new URL(`../dist/${assetName}`, import.meta.url);
  assert.ok(fs.existsSync(hapPath), `缺少已发布 HAP: ${hapPath}`);
  const buf = fs.readFileSync(hapPath);
  const sha = crypto.createHash('sha256').update(buf).digest('hex');
  assert.equal(version.sha256, sha, 'version.json sha256 与实际发布 HAP 不一致');
  const distVersion = JSON.parse(fs.readFileSync(new URL('../dist/version.json', import.meta.url), 'utf8'));
  assert.equal(distVersion.versionCode, code, 'dist/version.json 与 app 版本不一致');
  assert.equal(distVersion.versionName, name, 'dist/version.json 名称不一致');
  assert.equal(distVersion.sha256, sha, 'dist/version.json 与发布 HAP 不一致');
  assert.equal(version.url, distVersion.url, '根 version.json 与 dist/version.json 下载地址不一致');
  assert.ok(version.url.endsWith(`/${assetName}`), '发布 url 必须指向唯一版本化 HAP 资产');
  assert.ok(!version.url.includes('/releases/latest/download/'), '不再使用 mrds-latest.hap 固定别名');
  console.log(`version consistency: ${name} (${code}) ${sha.slice(0, 12)} — released PASS`);
} else {
  console.log(`version consistency: ${name} (${code}) — unreleased, dist not asserted PASS`);
}
