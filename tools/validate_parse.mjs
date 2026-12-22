// Replicate the ArkTS parsing pipeline in plain JS to validate selectors against live pages.
const BASE = 'https://actual.iehbwxbzq.cc';
const UA = 'Mozilla/5.0 (Linux; Android 14; HarmonyOS; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36 MrdsHarmony/1.0';

function decode(s) {
  let out = s
    .replace(/&nbsp;/g, ' ')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&apos;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&amp;/g, '&');
  for (const ent of out.match(/&#\d+;/g) ?? []) {
    out = out.replace(ent, String.fromCharCode(parseInt(ent.slice(2, -1), 10)));
  }
  return out;
}
function strip(input) {
  const plain = input
    .replace(/<script[\s\S]*?<\/script>/gi, ' ')
    .replace(/<style[\s\S]*?<\/style>/gi, ' ')
    .replace(/<!--[\s\S]*?-->/g, ' ')
    .replace(/<br\s*\/?>/gi, ' ')
    .replace(/<\/p>/gi, ' ')
    .replace(/<[^>]+>/g, ' ');
  return decode(plain).replace(/\s+/g, ' ').trim();
}
function attr(tag, name) {
  let m = new RegExp(name + '\\s*=\\s*"([^"]*)"').exec(tag);
  if (m) return decode(m[1]);
  m = new RegExp(name + "\\s*=\\s*'([^']*)'").exec(tag);
  return m ? decode(m[1]) : '';
}
function pick(input, pattern) {
  const m = new RegExp(pattern).exec(input);
  return m && m.length > 1 ? m[1] : '';
}
function all(input, pattern, limit = 200) {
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
function abs(url) {
  const u = (url ?? '').trim();
  if (!u) return '';
  if (u.startsWith('http')) return u;
  if (u.startsWith('//')) return 'https:' + u;
  if (u.startsWith('/')) return BASE + u;
  return BASE + '/' + u;
}
function parseList(html) {
  const items = [];
  const seen = [];
  const arts = all(html, '<article\\b[\\s\\S]*?</article>', 400);
  for (const art of arts) {
    if (art.includes('ad-item')) continue;
    const link = pick(art, '<meta itemprop="url mainEntityOfPage" content="([^"]+)"');
    if (!link) continue;
    const url = abs(link);
    const id = pick(url, '/archives/(\\d+)');
    if (!id || seen.includes(id)) continue;
    seen.push(id);
    let titleHtml = pick(art, '<h2[^>]*class="post-card-title"[^>]*>([\\s\\S]*?)</h2>');
    if (!titleHtml) titleHtml = pick(art, '<h2[^>]*>([\\s\\S]*?)</h2>');
    const cut = titleHtml.indexOf('<div class="wrap"');
    if (cut >= 0) titleHtml = titleHtml.slice(0, cut);
    const title = strip(titleHtml);
    let cover = pick(art, "loadBannerDirect\\('([^']+)'");
    if (!cover) cover = pick(art, 'loadBannerDirect\\("([^"]+)"');
    const info = pick(art, '<div class="post-card-info">([\\s\\S]*?)</div>');
    const author = pick(info, 'itemprop="author"[^>]*>([\\s\\S]*?)</span>').replace(/•/g, '').trim();
    const dateIso = pick(art, 'itemprop="datePublished" content="([^"]+)"');
    const dateText = pick(info, 'itemprop="datePublished"[^>]*>([\\s\\S]*?)</span>').replace(/•/g, '').trim();
    const cats = all(info, '<span>([^<]+)</span>', 8);
    const categories = cats.length ? cats[cats.length - 1].trim() : '';
    const badge = pick(art, '<span class="wraps">([^<]*)</span>').trim();
    items.push({ id, url, title, cover: abs(cover), author, dateText, dateIso, categories, badge });
  }
  return items;
}
function parseDetail(html, url) {
  let title = strip(pick(html, '<h1[^>]*>([\\s\\S]*?)</h1>'));
  if (!title) title = pick(html, '<meta property="og:title" content="([^"]+)"');
  const author = pick(html, '"author"[\\s\\S]{0,120}?"name"\\s*:\\s*"([^"]+)"').trim();
  const dateIso = pick(html, '"datePublished"\\s*:\\s*"([^"]+)"');
  const durationRaw = pick(html, '"duration"\\s*:\\s*"(PT[^"]+)"');
  const section = pick(html, '"articleSection"\\s*:\\s*"([^"]+)"');
  let cover = pick(html, '<meta property="og:image" content="([^"]+)"');
  let videoUrl = '';
  const cfg = pick(html, "data-config='([\\s\\S]*?)'");
  if (cfg) {
    let raw = pick(cfg, '"video"\\s*:\\s*\\{[^}]*?"url"\\s*:\\s*"([^"]+)"');
    if (!raw) raw = pick(cfg, '"url"\\s*:\\s*"(https?:[^"]+\\.m3u8[^"]*)"');
    videoUrl = raw.replace(/\\\//g, '/');
  }
  let body = pick(html, 'itemprop="articleBody"[\\s\\S]*') || '';
  const startIdx = html.indexOf('itemprop="articleBody"');
  let slice = startIdx >= 0 ? html.slice(startIdx) : '';
  const endAt = slice.indexOf('<div class="tags"');
  body = endAt > 0 ? slice.slice(0, endAt) : slice;
  if (body.length > 40000) body = body.slice(0, 40000);
  let clean = body
    .replace(/<script[\s\S]*?<\/script>/gi, '')
    .replace(/<style[\s\S]*?<\/style>/gi, '')
    .replace(/<div class="article-ads-btn"[\s\S]*?<\/div>/g, '')
    .replace(/<div class="article-download"[\s\S]*?<\/div>/g, '')
    .replace(/<video[\s\S]*?<\/video>/gi, '')
    .replace(/<iframe[\s\S]*?<\/iframe>/gi, '');
  const tabsAt = clean.indexOf('<div class="content-tabs"');
  if (tabsAt > 0) clean = clean.slice(0, tabsAt);
  const refs = [];
  let im;
  const imgReg = /<img[^>]*>/gi;
  while ((im = imgReg.exec(clean))) {
    const tag = im[0];
    let src = attr(tag, 'data-xkrkllgl') || attr(tag, 'data-src') || attr(tag, 'src');
    if (src && !src.includes('/usr/plugins/') && !src.includes('zw.png')) refs.push({ index: im.index, kind: 'image', src: abs(src) });
  }
  let pm;
  const pReg = /<p[^>]*>([\s\S]*?)<\/p>/g;
  while ((pm = pReg.exec(clean))) {
    const text = strip(pm[1]);
    if (text && text.length >= 8) refs.push({ index: pm.index, kind: 'text', text });
  }
  refs.sort((a, b) => a.index - b.index);
  return { title, author, dateIso, durationRaw, section, cover, videoUrl, blocks: refs.slice(0, 12), blockCount: refs.length };
}

const endpoints = [
  ['home', BASE + '/'],
  ['page2', BASE + '/page/2/'],
  ['cat', BASE + '/category/tgds/'],
  ['cat22', BASE + '/category/tgds/22/'],
  ['search', BASE + '/search/' + encodeURIComponent('吃瓜') + '/'],
  ['search2', BASE + '/search/' + encodeURIComponent('吃瓜') + '/2/'],
];

(async () => {
  for (const [name, url] of endpoints) {
    const res = await fetch(url, { headers: { 'User-Agent': UA } });
    const html = await res.text();
    const items = parseList(html);
    console.log(`\n== ${name} ${res.status} len=${html.length} items=${items.length}`);
    console.log(JSON.stringify(items[0], null, 1));
    console.log('next hint page2:', html.includes('/page/2/'), '| cat2:', html.includes('/category/tgds/2/'));
  }
  const postUrl = BASE + '/archives/198719/';
  const res = await fetch(postUrl, { headers: { 'User-Agent': UA } });
  const html = await res.text();
  const d = parseDetail(html, postUrl);
  console.log('\n== detail', JSON.stringify({ ...d, blocks: d.blocks.slice(0, 6) }, null, 1));
})();
