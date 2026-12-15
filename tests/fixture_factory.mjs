// Deterministic, synthetic parser fixtures for the public repository.
// They contain no captured site content or personal data. Run: node tests/fixture_factory.mjs
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const dir = join(dirname(fileURLToPath(import.meta.url)), 'fixtures');
mkdirSync(dir, { recursive: true });
const write = (name, text) => writeFileSync(join(dir, name), text, 'utf8');

function card(i, kind) {
  const id = String(200000 + i);
  const title = kind === 'ad' ? '广告合作位：请勿解析' : `合成测试内容 ${String(i).padStart(2, '0')} · 仅用于解析回归`;
  return `<article class="post-card-container${kind === 'ad' ? ' ad-item' : ''}">
    <meta itemprop="url mainEntityOfPage" content="https://www.example.com/archives/${id}/" />
    <div class="post-card-cover" data-bg="https://pic.example.com/media/cover-${id}.jpg" onclick="loadBannerDirect('https://pic.example.com/media/cover-${id}.jpg')">
      <img src="https://pic.example.com/media/cover-${id}.jpg" alt="${title}" />
    </div>
    <h2 class="post-card-title">${title}<div class="wrap">metadata</div></h2>
    <div class="post-card-info">
      <span itemprop="author" class="author">测试作者${i % 3 + 1}</span>
      <span class="dot">•</span>
      <span itemprop="datePublished" content="2026-12-${String(i % 14 + 1).padStart(2, '0')}T10:20:00+08:00">12-${String(i % 14 + 1).padStart(2, '0')} 10:20</span>
      <span>测试频道</span>
      <span class="wraps">${i % 2 === 0 ? '合集' : '图集'}</span>
    </div>
  </article>`;
}

function listing(title, count, kind = 'normal') {
  const cards = [];
  for (let i = 1; i <= count; i++) {
    cards.push(card(i, i === count && kind !== 'ad' ? 'normal' : 'normal'));
  }
  if (kind === 'ad') {
    cards.splice(3, 0, card(99, 'ad'));
  }
  return `<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8"><title>${title}</title>
<link rel="canonical" href="https://www.example.com/" /></head>
<body><main><h1>${title}</h1>${cards.join('\n')}
<nav class="pagination"><a class="next" href="/page/2/">下一页</a></nav></main></body></html>
`;
}

write('home.html', listing('首页列表 · 合成夹具', 14, 'ad'));
write('category.html', listing('频道列表 · 合成夹具', 8));
write('search.html', listing('搜索结果 · 合成夹具', 8));

write('detail.html', `<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8"><title>详情夹具</title>
<meta property="og:title" content="合成详情 · 仅用于回归" />
<meta property="og:image" content="https://pic.example.com/media/og-cover.jpg" />
<link rel="canonical" href="https://www.example.com/archives/209999/" /></head>
<body>
<h1>合成详情页：仅用于解析器回归测试</h1>
<script type="application/ld+json">{"author":{"name":"测试作者"},"datePublished":"2026-12-10T10:20:00+08:00","duration":"PT1M5S","articleSection":"测试频道"}</script>
<div class="dplayer" data-config='{"video":{"url":"https://media.example.com/hls/demo/index.m3u8"}}'></div>
<div itemprop="articleBody" class="post-content">
<p>这是第一段合成正文，用来验证段落抽取和空白归一化，不包含任何真实内容。</p>
<img data-xkrkllgl="https://pic.example.com/media/detail-01.jpg" src="/static/placeholder.png" alt="合成图一" />
<p>第二段说明仅用于测试解析流程。图片与段落按原顺序保留，不会进入生产内容。</p>
<img data-xkrkllgl="https://pic.example.com/media/detail-02.jpg" src="/static/placeholder.png" alt="合成图二" />
<p>第三段是结束段落，用于检查正文抽取的边界和标签清理。</p>
</div>
<div class="keywords"><a href="#">测试标签</a><a href="#">回归样张</a></div>
<footer>示例页脚</footer>
</body></html>
`);

const routePayload = [
  '// synthetic route fixture for parser regression only',
  'var lineAry = [\'demo\', \'.band1.cc\'];',
  'var backupLine = [\'demo2\', \'.band2.cc\'];',
  '// ' + 'padding '.repeat(80)
].join('\n');
const routeB64 = Buffer.from(routePayload, 'utf8').toString('base64');
write('route.html', `<!doctype html><html><head><meta charset="utf-8"><title>线路夹具</title></head><body>
<script>var encoded = '${routeB64}';</script>
</body></html>
`);

const replies = [
  { coid: 102, author: '合成用户乙', text: '楼中楼回复一，用于验证子评论结构。', date: '2026-12-01 10:05', children: [] },
  { coid: 103, author: '合成用户丙', text: '<p>楼中楼回复二，含简单标签。</p>', date: '2026-12-01 10:06', children: [] }
];
const comments = [];
for (let i = 1; i <= 6; i++) {
  comments.push({
    coid: 100 + i,
    author: `合成用户${i}`,
    text: `<p>这是第 ${i} 条合成评论，仅用于评论结构回归。</p>`,
    date: `2026-12-01 10:0${i}`,
    children: i === 2 ? replies : []
  });
}
write('comments-203235.json', JSON.stringify(comments, null, 2) + '\n');
console.log('synthetic fixtures written to', dir);
