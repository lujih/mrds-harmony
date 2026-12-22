// Build the v3 before/after board: current device screenshot vs Open Design v3 mockup.
// Requires design/refs/small_*.png (390 wide) and design/renders/v3/*.png (390x844).
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const root = 'E:/workspace/mrds';
const screens = [
  { id: 'home', title: '首页', note: '目录 INDEX · 头条右栏导读 · 行卡时长角标' },
  { id: 'detail', title: '详情', note: '信息条合并 · 主行动实心 · 首段提级 · 图序 01/10' },
  { id: 'channels', title: '频道', note: '单元格压到 72 · 更新条数 · 首屏 14–16 个' },
  { id: 'search', title: '搜索', note: '热度条 · 历史 chips · 结果摘要' },
  { id: 'mine', title: '我的', note: '书架封面缩略 · 同步时间 · 页脚合并' },
  { id: 'settings', title: '设置', note: '分节索引条 · 值右对齐 · 危险操作 warn' }
];

const b64 = (p) => 'data:image/png;base64,' + readFileSync(join(root, p)).toString('base64');

const rows = screens.map((s, i) => `
  <section class="pair" id="${s.id}">
    <header>
      <span class="idx">${String(i + 1).padStart(2, '0')}</span>
      <h2>${s.title}</h2>
      <p>${s.note}</p>
    </header>
    <div class="frames">
      <figure><img src="${b64(`design/refs/small_${s.id}.png`)}" alt="${s.title} 当前"><figcaption>当前实现 · 真机</figcaption></figure>
      <figure><img src="${b64(`design/renders/v3/${s.id}.png`)}" alt="${s.title} v3"><figcaption>v3 · Open Design 稿</figcaption></figure>
    </div>
  </section>`).join('\n');

const html = `<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8"><title>每日大赛 · UI v3 深度优化对照</title>
<style>
  :root{--ink:#08080A;--ink2:#0E0E11;--paper:#F2EFE8;--muted:#9C978D;--dim:#66625B;--rule:#24242A;--ember:#E4442E}
  *{box-sizing:border-box}
  body{margin:0;background:var(--ink);color:var(--paper);font-family:"HarmonyOS Sans SC","Noto Sans SC",system-ui,sans-serif}
  .wrap{max-width:1120px;margin:0 auto;padding:56px 32px 96px}
  h1{font-size:42px;font-weight:800;letter-spacing:-1.2px;margin:0}
  .kicker{margin:10px 0 0;font-size:11px;letter-spacing:.22em;color:var(--ember);text-transform:uppercase}
  .lede{margin:18px 0 0;max-width:760px;color:var(--muted);font-size:15px;line-height:1.85}
  .rule{height:1px;background:var(--rule);margin:34px 0}
  .pair{padding:26px 0 8px}
  .pair header{display:flex;align-items:baseline;gap:14px;flex-wrap:wrap;margin-bottom:16px}
  .idx{font-size:11px;font-weight:700;letter-spacing:.16em;color:var(--ember)}
  .pair h2{margin:0;font-size:20px;font-weight:700}
  .pair header p{margin:0;flex:1 1 420px;color:var(--dim);font-size:12px;letter-spacing:.04em}
  .frames{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:22px}
  figure{margin:0}
  img{width:100%;display:block;border:1px solid var(--rule);background:var(--ink2)}
  figcaption{margin-top:8px;font-size:10px;letter-spacing:.16em;color:var(--dim);text-transform:uppercase}
  .states{margin-top:40px}
  .states img{width:100%}
  footer{margin-top:44px;font-size:10px;letter-spacing:.16em;color:var(--dim)}
</style></head>
<body><div class="wrap">
  <h1>UI v3 · 深度优化</h1>
  <p class="kicker">Open Design · project mrds-ui-redesign · mockups/v3</p>
  <p class="lede">左列为当前真机实现，右列为 v3 设计稿。v3 不换风格，只把排版系统做实：7 档字号、4pt 间距、朱砂预算 ≤3，补齐目录、导读、图序、热度、状态等「缺的那一层」。</p>
  <div class="rule"></div>
${rows}
  <div class="states">
    <div class="pair header"><span class="idx">07</span><h2>状态稿</h2><p>骨架屏 / 空态 / 断网，与正文同一套字体与间距</p></div>
    <img src="${b64('design/renders/v3/states.png')}" alt="v3 状态稿">
  </div>
  <footer>SOURCE: Open Design daemon · mockups/v3/*.html · SPEC-v3.md</footer>
</div></body></html>`;

writeFileSync(join(root, 'design/board-v3.html'), html, 'utf8');
console.log('board-v3.html', (html.length / 1024).toFixed(0) + 'KB');
