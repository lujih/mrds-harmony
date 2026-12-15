// 解析回归测试：用线上页面快照断言列表 / 详情 / 3 条线路解析结果。
// 运行：node tests/parse.test.mjs（或 npm test）
import assert from 'node:assert';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const fixture = (name) => readFileSync(join(here, 'fixtures', name), 'utf8');

function decode(s) {
  let out = s
    .replace(/&nbsp;/g, ' ')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&amp;/g, '&');
  for (const ent of out.match(/&#\d+;/g) ?? []) {
    out = out.replace(ent, String.fromCharCode(parseInt(ent.slice(2, -1), 10)));
  }
  return out;
}

function strip(s) {
  const plain = s
    .replace(/<script[\s\S]*?<\/script>/gi, ' ')
    .replace(/<style[\s\S]*?<\/style>/gi, ' ')
    .replace(/<!--[\s\S]*?-->/g, ' ')
    .replace(/<[^>]+>/g, ' ');
  return decode(plain).replace(/\s+/g, ' ').trim();
}

function pick(input, pattern) {
  const m = new RegExp(pattern).exec(input);
  return m && m.length > 1 ? m[1] : '';
}

function all(input, pattern, limit = 500) {
  const out = [];
  const reg = new RegExp(pattern, 'g');
  let m = reg.exec(input);
  while (m && out.length < limit) {
    out.push(m.length > 1 ? m[1] : m[0]);
    if (m.index === reg.lastIndex) reg.lastIndex++;
    m = reg.exec(input);
  }
  return out;
}

// 与 SiteService.parseList 等价
function parseList(html) {
  const items = [];
  const seen = new Set();
  for (const art of all(html, '<article\\b[\\s\\S]*?</article>')) {
    if (art.includes('ad-item')) continue;
    const link = pick(art, '<meta itemprop="url mainEntityOfPage" content="([^"]+)"');
    if (!link) continue;
    const id = pick(link, '/archives/(\\d+)');
    if (!id || seen.has(id)) continue;
    seen.add(id);
    let titleHtml = pick(art, '<h2[^>]*class="post-card-title"[^>]*>([\\s\\S]*?)</h2>');
    if (!titleHtml) titleHtml = pick(art, '<h2[^>]*>([\\s\\S]*?)</h2>');
    const cut = titleHtml.indexOf('<div class="wrap"');
    if (cut >= 0) titleHtml = titleHtml.slice(0, cut);
    let title = strip(titleHtml);
    let cover = pick(art, "loadBannerDirect\\('([^']+)'");
    if (!cover) cover = pick(art, 'loadBannerDirect\\("([^"]+)"');
    const info = pick(art, '<div class="post-card-info">([\\s\\S]*?)</div>');
    const author = pick(info, 'itemprop="author"[^>]*>([\\s\\S]*?)</span>').replace(/•/g, '').trim();
    const dateIso = pick(art, 'itemprop="datePublished" content="([^"]+)"');
    const dateText = pick(info, 'itemprop="datePublished"[^>]*>([\\s\\S]*?)</span>').replace(/•/g, '').trim();
    const cats = all(info, '<span>([^<]+)</span>', 8);
    const categories = cats.length ? cats[cats.length - 1].trim() : '';
    const badge = pick(art, '<span class="wraps">([^<]*)</span>').trim();
    if (!title && !dateIso && !cover) continue;
    items.push({ id, link, title: title || '未命名内容', cover, author, dateIso, dateText, categories, badge });
  }
  return items;
}

// 与 SiteService.loadDetail 等价（核心字段）
function parseDetail(html) {
  const title = strip(pick(html, '<h1[^>]*>([\\s\\S]*?)</h1>'));
  const cfg = pick(html, "data-config='([\\s\\S]*?)'");
  let videoUrl = '';
  if (cfg) {
    let raw = pick(cfg, '"video"\\s*:\\s*\\{[^}]*?"url"\\s*:\\s*"([^"]+)"');
    if (!raw) raw = pick(cfg, '"url"\\s*:\\s*"(https?:[^"]+\\.m3u8[^"]*)"');
    videoUrl = raw.replace(/\\\//g, '/');
  }
  const body = pick(html, 'itemprop="articleBody"([\\s\\S]*)');
  const images = all(body, 'data-xkrkllgl="([^"]+)"', 50);
  const paragraphs = all(body, '<p[^>]*>([\\s\\S]*?)</p>', 80)
    .map(strip)
    .filter((t) => t.length >= 8);
  return { title, videoUrl, images, paragraphs };
}

// 与 SiteService.fetchRouteLines 等价
function parseRoute(html) {
  let text = html;
  const b64 = pick(html, '([A-Za-z0-9+/=]{500,})');
  if (b64.length > 100) {
    text = Buffer.from(b64, 'base64').toString('utf8');
  }
  const main = pick(text, "lineAry[\\s\\S]{0,320}?'\\.([a-z0-9]+\\.[a-z]{2,})'");
  const backup = pick(text, "backupLine[\\s\\S]{0,320}?'\\.([a-z0-9]+\\.[a-z]{2,})'");
  return { main, backup };
}

let failed = 0;
function check(name, fn) {
  try {
    fn();
    console.log('  ✓ ' + name);
  } catch (e) {
    failed++;
    console.log('  ✗ ' + name + '\n    ' + e.message);
  }
}

console.log('list parsing');
const home = parseList(fixture('home.html'));
const category = parseList(fixture('category.html'));
const search = parseList(fixture('search.html'));

check('home: >= 10 items', () => assert.ok(home.length >= 10, `got ${home.length}`));
check('home: first item complete', () => {
  const p = home[0];
  assert.ok(p.id && p.title && p.cover && p.author && p.dateIso, JSON.stringify(p));
});
check('home: cover is absolute image url', () => assert.match(home[0].cover, /^https:\/\/pic\.[a-z0-9.-]+\/.+\.(jpe?g|png|webp)$/));
check('home: every item has id/title', () => {
  for (const p of home) assert.ok(p.id && p.title, JSON.stringify(p));
});
check('category: >= 5 items', () => assert.ok(category.length >= 5, `got ${category.length}`));
check('search: >= 5 items', () => assert.ok(search.length >= 5, `got ${search.length}`));
check('list: no ad items', () => {
  for (const p of home) assert.ok(!p.title.includes('广告'), p.title);
});

console.log('detail parsing');
const detail = parseDetail(fixture('detail.html'));
check('detail: title', () => assert.ok(detail.title.length > 4, detail.title));
check('detail: hls url', () => assert.match(detail.videoUrl, /^https?:\/\/.+\.m3u8/));
check('detail: images from data-xkrkllgl', () => assert.ok(detail.images.length >= 1, `${detail.images.length}`));
check('detail: paragraphs', () => assert.ok(detail.paragraphs.length >= 1, `${detail.paragraphs.length}`));

console.log('route (3 lines) parsing');
const route = parseRoute(fixture('route.html'));
check('route: main suffix', () => assert.match(route.main, /^[a-z0-9]+\.[a-z]{2,}$/));
check('route: backup suffix', () => assert.match(route.backup, /^[a-z0-9]+\.[a-z]{2,}$/));
check('route: main != backup', () => assert.notStrictEqual(route.main, route.backup));
check('route: suffix is a .cc domain', () => assert.match(route.main, /\.cc$/));

console.log('');
if (failed > 0) {
  console.error(`FAILED: ${failed} check(s)`);
  process.exit(1);
}
console.log('ALL PASS');
