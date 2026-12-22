// Parse a local HTML file with the same pipeline as the app.
import { readFileSync } from 'node:fs';

const BASE = 'https://actual.iehbwxbzq.cc';
function decode(s) {
  let out = s.replace(/&nbsp;/g, ' ').replace(/&quot;/g, '"').replace(/&#39;/g, "'")
    .replace(/&apos;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
  for (const ent of out.match(/&#\d+;/g) ?? []) out = out.replace(ent, String.fromCharCode(parseInt(ent.slice(2, -1), 10)));
  return out;
}
function strip(input) {
  const plain = input.replace(/<script[\s\S]*?<\/script>/gi, ' ').replace(/<style[\s\S]*?<\/style>/gi, ' ')
    .replace(/<!--[\s\S]*?-->/g, ' ').replace(/<br\s*\/?>/gi, ' ').replace(/<\/p>/gi, ' ').replace(/<[^>]+>/g, ' ');
  return decode(plain).replace(/\s+/g, ' ').trim();
}
function pick(input, pattern) {
  const m = new RegExp(pattern).exec(input);
  return m && m.length > 1 ? m[1] : '';
}
function all(input, pattern, limit = 300) {
  const out = [];
  const reg = new RegExp(pattern, 'g');
  let m;
  while ((m = reg.exec(input)) && out.length < limit) {
    out.push(m.length > 1 ? m[1] : m[0]);
    if (m.index === reg.lastIndex) reg.lastIndex++;
  }
  return out;
}
const html = readFileSync(process.argv[2], 'utf8');
const arts = all(html, '<article\\b[\\s\\S]*?</article>');
let n = 0;
for (const art of arts) {
  if (art.includes('ad-item')) continue;
  const link = pick(art, '<meta itemprop="url mainEntityOfPage" content="([^"]+)"');
  let titleHtml = pick(art, '<h2[^>]*class="post-card-title"[^>]*>([\\s\\S]*?)</h2>');
  const cut = titleHtml.indexOf('<div class="wrap"');
  if (cut >= 0) titleHtml = titleHtml.slice(0, cut);
  const title = strip(titleHtml);
  const info = pick(art, '<div class="post-card-info">([\\s\\S]*?)</div>');
  const dateIso = pick(art, 'itemprop="datePublished" content="([^"]+)"');
  if (!title || n < 4) {
    console.log(n, '| link', link, '| title:', JSON.stringify(title), '| date:', dateIso, '| info:', strip(info).slice(0, 60));
    if (!title) console.log('   h2 raw:', JSON.stringify(pick(art, '(<h2[\\s\\S]*?</h2>)').slice(0, 300)));
  }
  n++;
}
console.log('total', n);
