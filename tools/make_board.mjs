// Build a self-contained design-vs-implementation board (data-URI images),
// then it can be pushed into the Open Design project as one HTML artifact.
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';

const root = 'E:/workspace/mrds';
const pairs = [
  { id: 'home', title: '首页 / 信息流', desc: '刊头 + 文字页签 + 刊物式头条（封面 + 右栏）+ 紧凑行卡', design: 'design/renders/home.png', shot: 'MrdsApp/screenshots/small_home.png' },
  { id: 'channels', title: '频道', desc: '两列编号栅格，序号 ember、名称 17/700、slug kicker', design: 'design/renders/channels.png', shot: 'MrdsApp/screenshots/small_channels.png' },
  { id: 'search', title: '搜索', desc: '朱砂竖条输入框 + 01–08 编号热门词 + 结果流复用同一信息流', design: 'design/renders/search.png', shot: 'MrdsApp/screenshots/small_search.png' },
  { id: 'detail', title: '详情', desc: '播放器全宽 + 眉题 + 三等分方框操作 + 16/1.85 正文', design: 'design/renders/detail.png', shot: 'MrdsApp/screenshots/small_detail.png' },
  { id: 'mine', title: '我的 · 读者档案', desc: '大字号条数 + 期号 NO. + 固定法律页脚', design: 'design/renders/mine_v2.png', shot: 'MrdsApp/screenshots/small_mine_v2.png' },
  { id: 'settings', title: '设置', desc: '分节 kicker + 56 高行 + 方框输入 + 当前线路标记', design: 'design/renders/settings.png', shot: 'MrdsApp/screenshots/small_settings.png' }
];

const b64 = (p) => 'data:image/png;base64,' + readFileSync(join(root, p)).toString('base64');

const cards = pairs.map((p) => `
  <section class="pair" id="${p.id}">
    <header>
      <span class="idx">${String(pairs.indexOf(p) + 1).padStart(2, '0')}</span>
      <h2>${p.title}</h2>
      <p>${p.desc}</p>
    </header>
    <div class="frames">
      <figure><img src="${b64(p.design)}" alt="${p.title} 设计稿"><figcaption>Open Design · 设计稿 390×844</figcaption></figure>
      <figure><img src="${b64(p.shot)}" alt="${p.title} 真机"><figcaption>HarmonyOS · 真机 390vp</figcaption></figure>
    </div>
  </section>`).join('\n');

const html = `<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8">
<title>每日大赛 · UI 重构对照板</title>
<style>
  :root{--ink:#08080A;--ink2:#0E0E11;--paper:#F2EFE8;--muted:#9C978D;--dim:#66625B;--rule:#24242A;--ember:#E4442E}
  *{box-sizing:border-box}
  body{margin:0;background:var(--ink);color:var(--paper);font-family:"HarmonyOS Sans SC","Noto Sans SC",system-ui,sans-serif}
  .wrap{max-width:1180px;margin:0 auto;padding:56px 32px 96px}
  .masthead{font-size:44px;font-weight:800;letter-spacing:-1.2px;margin:0}
  .kicker{margin:10px 0 0;font-size:11px;letter-spacing:.22em;color:var(--ember);text-transform:uppercase}
  .lede{margin:18px 0 0;max-width:720px;color:var(--muted);font-size:15px;line-height:1.85}
  .rule{height:1px;background:var(--rule);margin:34px 0}
  .pair{padding:26px 0 6px}
  .pair header{display:flex;align-items:baseline;gap:14px;flex-wrap:wrap;margin-bottom:16px}
  .idx{font-size:11px;font-weight:700;letter-spacing:.16em;color:var(--ember)}
  .pair h2{margin:0;font-size:20px;font-weight:700;letter-spacing:-.2px}
  .pair header p{margin:0;flex:1 1 420px;color:var(--dim);font-size:12px;letter-spacing:.04em}
  .frames{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:22px}
  figure{margin:0}
  img{width:100%;display:block;border:1px solid var(--rule);background:var(--ink2)}
  figcaption{margin-top:8px;font-size:10px;letter-spacing:.16em;color:var(--dim);text-transform:uppercase}
  footer{margin-top:44px;font-size:10px;letter-spacing:.16em;color:var(--dim)}
</style></head>
<body><div class="wrap">
  <h1 class="masthead">每日大赛 · 夜刊</h1>
  <p class="kicker">Nightly Editorial · UI Redesign · Open Design project mrds-ui-redesign</p>
  <p class="lede">左列为 Open Design 设计稿，右列为 HarmonyOS ArkTS 真机实现。令牌：ink #08080A / paper #F2EFE8 / ember #E4442E / hairline #24242A；全局 0 圆角、无阴影、无渐变压字；信息密度从一屏 2 条提升到一屏 5–6 条。</p>
  <div class="rule"></div>
${cards}
  <footer>SOURCE: Open Design daemon 127.0.0.1 · project mrds-ui-redesign · mockups/*.html · DESIGN.md</footer>
</div></body></html>`;

mkdirSync(join(root, 'design'), { recursive: true });
writeFileSync(join(root, 'design/board.html'), html, 'utf8');
console.log('board.html', (html.length / 1024).toFixed(0) + 'KB');
