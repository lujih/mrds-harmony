// 发布产物生成：拷贝唯一正式资产（版本化 HAP）、计算 SHA-256，并生成仅供本地校验的
// version.json / SHA256SUMS / release-notes.txt / download.html。
// 用法：node scripts/gen_dist.mjs <signed.hap> [--base https://example.com/releases/download/vX.Y.Z]
// 参考 Bika HarmonyOS Releases：GitHub Release 页面只上传一个版本化 .hap，不附别名包、说明或元数据附件。
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { copyFileSync, mkdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { basename, resolve } from 'node:path';

const root = process.cwd();
const hapArg = process.argv[2];
if (!hapArg) {
  console.error('usage: node scripts/gen_dist.mjs <signed.hap> [--base URL]');
  process.exit(1);
}
const baseIdx = process.argv.indexOf('--base');
const baseArg = baseIdx > 0 ? process.argv[baseIdx + 1] : process.env.DOWNLOAD_BASE;

const appJson = readFileSync(resolve(root, 'MrdsApp/AppScope/app.json5'), 'utf8');
const codeMatch = /"versionCode"\s*:\s*(\d+)/.exec(appJson);
const nameMatch = /"versionName"\s*:\s*"([^"]+)"/.exec(appJson);
if (!codeMatch || !nameMatch) {
  console.error('cannot read version from AppScope/app.json5');
  process.exit(1);
}
const versionCode = Number(codeMatch[1]);
const versionName = nameMatch[1];

const template = JSON.parse(readFileSync(resolve(root, 'version.json'), 'utf8'));
const notes = template.notes || '';
const hapPath = resolve(root, hapArg);

// 从实际 HAP manifest 读取构建事实，拒绝把 debug/非 release 构建写入可分发目录。
let manifest;
try {
  manifest = JSON.parse(execFileSync('tar', ['-xOf', hapPath, 'module.json'], { encoding: 'utf8' }));
} catch (e) {
  console.error('cannot read module.json from HAP via tar; refusing to publish unverifiable artifact');
  process.exit(2);
}
const app = manifest.app || {};
if (app.debug !== false || app.buildMode !== 'release') {
  console.error(`refusing to publish: HAP is debug=${String(app.debug)} buildMode=${String(app.buildMode)}; build with --build-mode release and a release signing config`);
  process.exit(2);
}
if (Number(app.versionCode) !== versionCode || app.versionName !== versionName) {
  console.error(`version mismatch: AppScope=${versionCode}/${versionName}, HAP=${String(app.versionCode)}/${String(app.versionName)}`);
  process.exit(2);
}
const bytes = readFileSync(hapPath);
const sha256 = createHash('sha256').update(bytes).digest('hex');
const sizeMb = (statSync(hapPath).size / 1024 / 1024).toFixed(2);
const releasedAt = new Date().toISOString().slice(0, 10);

const dist = resolve(root, 'dist');
mkdirSync(dist, { recursive: true });
const hapName = `Mrds-HarmonyOS-${versionName}.hap`;
const baseUrl = baseArg || `https://github.com/lujih/mrds-harmony/releases/download/v${versionName}`;
copyFileSync(hapPath, resolve(dist, hapName));

const info = {
  versionCode,
  versionName,
  url: `${baseUrl.replace(/\/$/, '')}/${hapName}`,
  notes,
  sha256,
  sizeMb: `${sizeMb} MB`,
  releasedAt,
  sourceTag: `v${versionName}`,
  buildMode: 'release',
  minAPIVersion: Number(app.minAPIVersion),
  targetAPIVersion: Number(app.targetAPIVersion),
  compileSdkVersion: String(app.compileSdkVersion || '')
};
writeFileSync(resolve(dist, 'version.json'), JSON.stringify(info, null, 2) + '\n');
writeFileSync(resolve(root, 'version.json'), JSON.stringify(info, null, 2) + '\n');
writeFileSync(resolve(dist, 'SHA256SUMS'), `${sha256}  ${hapName}\n`);
writeFileSync(resolve(dist, 'release-notes.txt'), `${versionName} (${versionCode})\n${releasedAt}\n${notes}\n`);

const permissions = (manifest.module && manifest.module.requestPermissions ? manifest.module.requestPermissions : [])
  .map((p) => String(p.name || '').replace('ohos.permission.', ''))
  .filter((name) => name.length > 0);
const apiText = `HarmonyOS 7 / API 26 及以上（min API ${info.minAPIVersion}，target API ${info.targetAPIVersion}，compile SDK ${info.compileSdkVersion}）`;

const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const html = `<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>每日大赛 · 下载 v${esc(versionName)}</title>
<style>
:root{--ink:#08080a;--ink2:#0e0e11;--paper:#f2efe8;--muted:#9c978d;--dim:#66625b;--rule:#24242a;--ember:#e4442e}
*{box-sizing:border-box}
body{margin:0;background:var(--ink);color:var(--paper);font:15px/1.75 "Noto Serif SC","Songti SC",Georgia,serif}
.wrap{max-width:720px;margin:0 auto;padding:56px 24px 80px}
.kicker{font:11px/1 ui-monospace,monospace;letter-spacing:.28em;color:var(--ember);text-transform:uppercase}
h1{font-size:40px;line-height:1.15;margin:14px 0 6px;letter-spacing:-.5px}
.sub{color:var(--muted);font:12px/1.6 ui-monospace,monospace;letter-spacing:.06em}
.card{background:var(--ink2);border:1px solid var(--rule);padding:22px;margin:28px 0}
.btn{display:inline-block;background:var(--ember);color:#fff;text-decoration:none;padding:12px 22px;font:600 14px/1 ui-monospace,monospace;letter-spacing:.08em}
.btn:hover{filter:brightness(1.08)}
.meta{display:grid;grid-template-columns:110px 1fr;gap:8px 16px;margin:22px 0;font:12px/1.7 ui-monospace,monospace;color:var(--muted)}
.meta b{color:var(--dim);font-weight:400}
code{font:12px/1.7 ui-monospace,monospace;color:var(--paper);word-break:break-all}
h2{font-size:18px;margin:34px 0 10px;border-top:1px solid var(--rule);padding-top:22px}
ol,ul{padding-left:20px;color:var(--muted)}
li{margin:6px 0}
.note{color:var(--dim);font-size:12px}
a{color:var(--ember)}
</style>
</head>
<body>
<div class="wrap">
  <div class="kicker">DAILY ARENA · HARMONYOS</div>
  <h1>每日大赛<br>HarmonyOS 客户端</h1>
  <div class="sub">v${esc(versionName)} · build ${versionCode} · ${esc(releasedAt)}</div>

  <div class="card">
    <a class="btn" href="${esc(info.url)}">下载 HAP · ${esc(sizeMb)}</a>
    <div class="meta">
      <b>文件</b><code>${esc(hapName)}</code>
      <b>SHA-256</b><code>${sha256}</code>
      <b>适用</b><span>${esc(apiText)}</span>
      <b>构建/签名</b><span>release 模式构建；由发布环境的开发者证书签名（公开包为已注册调试设备证书，详见仓库发行说明）</span>
      <b>源码标签</b><code>${esc(info.sourceTag)}</code>
    </div>
  </div>

  <h2>安装步骤（HarmonyOS NEXT 侧载）</h2>
  <p class="note">HarmonyOS NEXT 不支持在文件管理器点开 HAP 直接安装，需要用 hdc 或侧载工具从电脑安装。</p>
  <ol>
    <li>手机开启开发者模式与 USB 调试（设置 → 关于本机 → 连点「版本号」7 次；开发人员选项 → USB 调试）。</li>
    <li>电脑装侧载工具：<a href="https://github.com/yabi-zzh/HoKit">HoKit</a>（内置 hdc，Win/mac/Linux）、DevEco Studio，或直接用 hdc。</li>
    <li>连接设备后执行 <code>hdc install -r ${esc(hapName)}</code>；覆盖安装会保留收藏、历史与设置。</li>
    <li>测试设备安装需使用已注册调试设备的开发者签名；签名不一致时请先按官方流程备份并卸载旧版。自行签名请使用 DevEco Studio 或官方 hap-sign-tool。</li>
  </ol>

  <h2>更新说明</h2>
  <p class="note">${esc(notes).replace(/\n/g, '<br>')}</p>

  <h2>升级与校验</h2>
  <ul>
    <li>应用内「设置 → 关于 → 检查更新」读取 GitHub Releases API 的最新正式版本；发现新版本后打开发布页，用户自行选择 HAP 并核对摘要。</li>
    <li>下载后可在电脑上校验：<code>sha256sum ${esc(hapName)}</code>，结果应与上方 SHA-256 一致。</li>
    <li>本页、version.json 与 SHA256SUMS 由 scripts/gen_dist.mjs 从实际 HAP manifest 与摘要生成，仅供本地校验/存档；GitHub Release 页面只上传唯一资产 <code>${esc(hapName)}</code>，与 Bika HarmonyOS 的单 HAP 发布风格一致。</li>
  </ul>

  <h2>隐私与合规</h2>
  <ul>
    <li>无账号体系；收藏、历史、搜索、播放进度、代理设置仅保存在本机。</li>
    <li>清单申请权限：${esc(permissions.join(' / '))}（INTERNET 网络；VIBRATE 用于收藏/复制时 12ms 轻触感）。不申请通讯录、相册、位置、麦克风、摄像头。</li>
    <li>内容含成人向信息，仅面向 18 周岁以上用户；版权归原站点及作者所有。</li>
  </ul>
  <p class="note">完整说明见应用内「设置 → 隐私与合规」。</p>
</div>
</body>
</html>
`;
writeFileSync(resolve(dist, 'download.html'), html);
console.log(`dist ready: ${hapName} (${sizeMb} MB)\n  sha256: ${sha256}\n  release assets: ${hapName} only\n  local metadata: version.json / download.html / SHA256SUMS / release-notes.txt`);
