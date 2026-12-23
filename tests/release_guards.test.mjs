// 发布门禁静态守卫：确保 debug 签名/构建不会被默认写入可分发目录。
import assert from 'node:assert/strict';
import fs from 'node:fs';

const read = (p) => fs.readFileSync(new URL(`../${p}`, import.meta.url), 'utf8');
const ps = read('scripts/release.ps1');
const sh = read('scripts/release.sh');
const gen = read('scripts/gen_dist.mjs');

assert.match(ps, /--build-mode',\s*'release'/, 'release.ps1 必须显式指定 release 构建模式');
assert.match(ps, /-SigningConfig -eq 'default'|SigningConfig -eq 'default'/, 'release.ps1 必须拒绝 default/debug 签名配置');
assert.match(sh, /--build-mode release --signing-config/, 'release.sh 必须显式指定 release 构建模式与签名配置');
assert.match(sh, /\[ "\$SIGNING_CONFIG" = "default" \]/, 'release.sh 必须拒绝 default/debug 签名配置');
assert.match(gen, /app\.debug !== false \|\| app\.buildMode !== 'release'/, 'gen_dist 必须拒绝 debug/非 release HAP');
assert.match(gen, /version mismatch/, 'gen_dist 必须校验 AppScope 与 HAP manifest 版本一致');
assert.match(gen, /release-notes\.txt/, 'gen_dist 必须生成发布说明文件');
assert.match(gen, /const hapName = `Mrds-HarmonyOS-\$\{versionName\}\.hap`;/, 'Release 唯一 HAP 资产必须使用 Mrds-HarmonyOS-<version>.hap 命名');
assert.match(gen, /releases\/download\/v\$\{versionName\}/, '默认下载地址必须指向实际 tag 的版本化 HAP');
assert.doesNotMatch(gen, /copyFileSync\(hapPath, resolve\(dist, 'mrds-latest\.hap'\)\)/, '不得再生成/上传 mrds-latest.hap 别名资产');
assert.doesNotMatch(gen, /\/mrds-latest\.hap/, '下载元数据不得再指向 mrds-latest.hap');
assert.match(read('docs/RELEASE.md'), /Release 页面只上传一个版本化 HAP/, '发布文档必须明确单 HAP 资产策略');
assert.doesNotMatch(gen, /HarmonyOS 6\.1 及以上（API 23\+/, '下载页不得再宣称 API 23 兼容');
assert.doesNotMatch(gen, /SIGNING_TYPE \|\| 'debug/, '下载页不得按自由文本伪装正式签名');
const app = read('MrdsApp/AppScope/app.json5');
assert.match(app, /"versionCode"\s*:\s*1000032/, '本轮修复必须产生新的 versionCode');
console.log('release guards PASS');
