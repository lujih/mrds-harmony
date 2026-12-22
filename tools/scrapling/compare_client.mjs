// 对照脚本：用「客户端等价逻辑」解析 tools/scrapling/samples 下的线上快照，
// 输出与 probe.py 同构的字段，便于比对覆盖度差异。
//
// 逻辑逐字复制自 MrdsApp/entry/src/main/ets/service/SiteService.ets 与
// tests/parse.test.mjs（仅做 I/O 与输出改造，不改解析规则）。
//
// 用法：
//   node tools/scrapling/compare_client.mjs list tools/scrapling/samples/home.html
//   node tools/scrapling/compare_client.mjs detail tools/scrapling/samples/detail_199930.html
//   node tools/scrapling/compare_client.mjs route tools/scrapling/samples/route_lines.html
import { readFileSync } from 'node:fs';

const [type = 'list', file] = process.argv.slice(2);
if (!file) {
  console.error('usage: node compare_client.mjs <list|detail|route> <file.html>');
  process.exit(2);
}
const html = readFileSync(file, 'utf8');

function decode(s) {
  let out = s
    .replace(/&nbsp;/g, ' ')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&apos;/g, "'")
    .replace(/&amp;/g, '&');
  for (const ent of out.match(/&#\d+;/g) ?? []) out = out.replace(ent, String.fromCharCode(parseInt(ent.slice(2, -1), 10)));
  return out;
}
const strip = (s) =>
  decode(
    s
      .replace(/<script[\s\S]*?<\/script>/gi, ' ')
      .replace(/<style[\s\S]*?<\/style>/gi, ' ')
      .replace(/<!--[\s\S]*?-->/g, ' ')
      .replace(/<[^>]+>/g, ' ')
  )
    .replace(/\s+/g, ' ')
    .trim();
const pick = (input, pattern) => {
  const m = new RegExp(pattern).exec(input);
  return m && m.length > 1 ? m[1] : '';
};
const all = (input, pattern, limit = 500) => {
  const out = [];
  const reg = new RegExp(pattern, 'g');
  let m = reg.exec(input);
  while (m && out.length < limit) {
    out.push(m.length > 1 ? m[1] : m[0]);
    if (m.index === reg.lastIndex) reg.lastIndex++;
    m = reg.exec(input);
  }
  return out;
};

const NOISE = ['最新地址', '永久地址', '推荐浏览器', '邮箱自动回复', '谨防假冒', '下载每日大赛', '复制最新网址',
  '在线约炮', '同城约炮', '杏吧直播', '免费看黄片', '官方网址', '重磅热瓜', '温馨提示'];
const isNoise = (t) =>
  t.length < 8 || NOISE.some((k) => t.includes(k)) || (t.startsWith('http') && !t.includes(' '));

function parseList(src) {
  const items = [];
  const seen = new Set();
  const dropped = [];
  let ads = 0;
  for (const art of all(src, '<article\\b[\\s\\S]*?</article>')) {
    if (art.includes('ad-item')) {
      ads++;
      continue;
    }
    const link = pick(art, '<meta itemprop="url mainEntityOfPage" content="([^"]+)"');
    if (!link) {
      dropped.push({ reason: 'no-meta-url' });
      continue;
    }
    const id = pick(link, '/archives/(\\d+)');
    if (!id || seen.has(id)) continue;
    seen.add(id);
    let titleHtml = pick(art, '<h2[^>]*class="post-card-title"[^>]*>([\\s\\S]*?)</h2>');
    if (!titleHtml) titleHtml = pick(art, '<h2[^>]*>([\\s\\S]*?)</h2>');
    const cut = titleHtml.indexOf('<div class="wrap"');
    if (cut >= 0) titleHtml = titleHtml.slice(0, cut);
    const title = strip(titleHtml);
    let cover = pick(art, "loadBannerDirect\\('([^']+)'");
    if (!cover) cover = pick(art, 'loadBannerDirect\\("([^"]+)"');
    if (!cover) cover = pick(art, 'data-bg="([^"]+)"');
    const info = pick(art, '<div class="post-card-info">([\\s\\S]*?)</div>');
    const author = pick(info, 'itemprop="author"[^>]*>([\\s\\S]*?)</span>').replace(/•/g, '').trim();
    const dateIso = pick(art, 'itemprop="datePublished" content="([^"]+)"');
    const dateText = pick(info, 'itemprop="datePublished"[^>]*>([\\s\\S]*?)</span>').replace(/•/g, '').trim();
    const cats = all(info, '<span>([^<]+)</span>', 8);
    const categories = cats.length ? cats[cats.length - 1].trim() : '';
    const badge = pick(art, '<span class="wraps">([^<]*)</span>').trim();
    if (!title && !dateIso) {
      dropped.push({ id, reason: 'no-title-no-date' });
      continue;
    }
    items.push({ id, title, cover, author, dateIso, dateText, categories, badge });
  }
  return { kind: 'list', counts: { ads, items: items.length, dropped: dropped.length }, dropped, items };
}

function sliceFrom(src, startPattern, endPattern) {
  const startReg = new RegExp(startPattern).exec(src);
  if (!startReg) return '';
  const rest = src.slice(startReg.index);
  const endReg = new RegExp(endPattern).exec(rest);
  if (!endReg || endReg.index <= 0) return rest;
  return rest.slice(0, endReg.index);
}

function parseDetail(src) {
  const title = strip(pick(src, '<h1[^>]*>([\\s\\S]*?)</h1>'));
  const cfg = pick(src, "data-config='([\\s\\S]*?)'");
  let videoUrl = '';
  if (cfg) {
    let raw = pick(cfg, '"video"\\s*:\\s*\\{[^}]*?"url"\\s*:\\s*"([^"]+)"');
    if (!raw) raw = pick(cfg, '"url"\\s*:\\s*"(https?:[^"]+\\.m3u8[^"]*)"');
    videoUrl = raw.replace(/\\\//g, '/');
  }
  // 与 SiteService.loadDetail 一致：articleBody → bodyEnd 多级兜底，再去噪后切 content-tabs
  const bodyEnds = ['id="content_end"', '<div class="post-near"', '<div class="tags"', '<footer'];
  let body = '';
  for (const end of bodyEnds) {
    if (!src.includes(end)) continue;
    body = sliceFrom(src, 'itemprop="articleBody"', end);
    if (body) break;
  }
  if (!body) body = sliceFrom(src, 'itemprop="articleBody"', '<footer');
  if (body.length > 40000) body = body.slice(0, 40000);
  const clean = body
    .replace(/<script[\s\S]*?<\/script>/gi, '')
    .replace(/<style[\s\S]*?<\/style>/gi, '')
    .replace(/<blockquote class="article-address"[\s\S]*?<\/blockquote>/g, '')
    .replace(/<div class="article-ads-btn"[\s\S]*?<\/div>/g, '')
    .replace(/<div class="article-download"[\s\S]*?<\/div>/g, '')
    .replace(/<video[\s\S]*?<\/video>/gi, '')
    .replace(/<iframe[\s\S]*?<\/iframe>/gi, '');
  const tabsAt = clean.indexOf('<div class="content-tabs"');
  const scoped = tabsAt > 0 ? clean.slice(0, tabsAt) : clean;
  const images = all(scoped, 'data-xkrkllgl="([^"]+)"', 50);
  const paragraphs = all(scoped, '<p[^>]*>([\\s\\S]*?)</p>', 80).map(strip).filter((t) => t.length >= 8);
  const kept = paragraphs.filter((t) => !isNoise(t));
  const tagBlock = pick(src, 'id="article-tags"[^>]*>([\\s\\S]*?)</nav>') ||
    pick(src, 'class="keywords[^"]*"[^>]*>([\\s\\S]*?)</div>');
  const tags = all(tagBlock, '<a[^>]*>([^<]+)</a>', 20).map(strip).filter(Boolean);
  return {
    kind: 'detail',
    title,
    videoUrl,
    videoCount: all(src, '<div class="dplayer', 20).length,
    configCount: all(src, "data-config='", 20).length,
    images: images.length,
    imageSample: images.slice(0, 2),
    paragraphs: paragraphs.length,
    paragraphsKept: kept.length,
    noiseDropped: paragraphs.length - kept.length,
    noiseSample: paragraphs.filter(isNoise).slice(0, 3),
    keptSample: kept.slice(0, 2),
    bodyLen: body.length,
    tags,
    ogImage: pick(src, '<meta property="og:image" content="([^"]+)"'),
    canonical: pick(src, '<link rel="canonical" href="([^"]+)"'),
  };
}

function parseRoute(src) {
  let text = src;
  const b64 = pick(src, '([A-Za-z0-9+/=]{500,})');
  if (b64.length > 100) text = Buffer.from(b64, 'base64').toString('utf8');
  return {
    kind: 'route',
    main: pick(text, "lineAry[\\s\\S]{0,320}?'\\.([a-z0-9]+\\.[a-z]{2,})'"),
    backup: pick(text, "backupLine[\\s\\S]{0,320}?'\\.([a-z0-9]+\\.[a-z]{2,})'"),
  };
}

const out = type === 'detail' ? parseDetail(html) : type === 'route' ? parseRoute(html) : parseList(html);
console.log(JSON.stringify(out, null, 2));
