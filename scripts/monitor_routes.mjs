#!/usr/bin/env node
// 定时校验官方「回家的路」发布页和真实内容域。只依赖 Node 20+，不调用站点私有 API。
// 用法：node scripts/monitor_routes.mjs [--apply]
//   --apply 在发现新的内容域后缀时更新 route-config.json（随后由工作流签名）。
import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const UA = 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36 MrdsHarmony/1.2';
const cookies = new Map();

function sha256(text) {
  return createHash('sha256').update(text, 'utf8').digest('hex');
}

export function solveChallenge(seed, prefix = '000', max = 5000000) {
  for (let n = 0; n < max; n++) {
    if (sha256(seed + ':' + n).startsWith(prefix)) return n;
  }
  throw new Error('PoW 挑战超过最大尝试次数');
}

function absUrl(raw, base) {
  try {
    return new URL(raw, base).toString();
  } catch {
    return '';
  }
}

function hostOf(url) {
  try {
    return new URL(url).host;
  } catch {
    return '';
  }
}

/** 跟随 HTTP 跳转、CloudFront PoW 挑战与「加载中…」JS 跳板。 */
export async function fetchPage(url, maxHops = 7) {
  let current = url;
  let challengeRetries = 0;
  for (let hop = 0; hop < maxHops; hop++) {
    const origin = new URL(current).origin;
    const headers = { 'User-Agent': UA, 'Accept': 'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8' };
    const cookie = cookies.get(origin);
    if (cookie) headers.Cookie = cookie;
    const res = await fetch(current, { headers, redirect: 'manual', signal: AbortSignal.timeout(18000) });
    const body = await res.text();
    if (res.status >= 300 && res.status < 400 && res.headers.get('location')) {
      current = absUrl(res.headers.get('location'), current);
      if (!current) throw new Error('跳转地址无效');
      continue;
    }
    const seedMatch = /var\s+c\s*=\s*"([^"]+)"/.exec(body);
    if (seedMatch) {
      if (++challengeRetries > 4) throw new Error('PoW 挑战次数过多');
      const nonce = solveChallenge(seedMatch[1]);
      cookies.set(origin, 'mdv=' + nonce);
      continue;
    }
    if (res.status < 200 || res.status >= 300) {
      throw new Error('HTTP ' + res.status + ' ' + hostOf(current));
    }
    const gateway = /<a[^>]+href="(https?:\/\/[^"]+)"[^>]*>\s*加载中(?:\.{3}|…)?\s*<\/a>/i.exec(body);
    if (gateway) {
      const next = absUrl(gateway[1], current);
      if (next && next !== current) {
        current = next;
        continue;
      }
    }
    return { url: current, body };
  }
  throw new Error('跳转次数过多: ' + hostOf(url));
}

export function isContentPage(body) {
  return body.length > 2000 && (body.includes('post-card-container') || body.includes('articleBody'));
}

function stripHtml(html) {
  return html
    .replace(/<script[\s\S]*?<\/script>|<style[\s\S]*?<\/style>/gi, ' ')
    .replace(/<[^>]+>/g, ' ')
    .replace(/&nbsp;|&#160;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/\s+/g, ' ')
    .trim();
}

const DOMESTIC_LABELS = ['国内访问', '最新地址', '国内线路'];
const OVERSEAS_LABELS = ['海外访问', '永久地址', '海外线路'];

function lastLabel(text, labels) {
  let at = -1;
  for (const label of labels) at = Math.max(at, text.lastIndexOf(label));
  return at;
}

/** 与客户端 DomainResolver.parseReleaseLines 同口径：取标签最近的两条官方线路。 */
export function parseReleaseLines(html) {
  const found = [];
  if (!html) return found;
  const re = /href="(https?:\/\/[^"]+)"/gi;
  let m;
  while ((m = re.exec(html)) !== null && found.length < 2) {
    let origin;
    try {
      origin = new URL(m[1]).origin;
    } catch {
      continue;
    }
    const before = stripHtml(html.slice(Math.max(0, m.index - 360), m.index));
    const dom = lastLabel(before, DOMESTIC_LABELS);
    const ovs = lastLabel(before, OVERSEAS_LABELS);
    const nearest = Math.max(dom, ovs);
    if (nearest < 0 || before.length - nearest > 100) continue;
    const kind = dom >= ovs ? 'domestic' : 'overseas';
    if (!found.some((x) => x.kind === kind)) found.push({ kind, url: origin });
  }
  return found;
}

function rankHost(host, suffixes) {
  if (suffixes.some((s) => host.endsWith('.' + s) || host === s)) return 0;
  const labels = host.split('.');
  if (labels.length >= 3 && !host.startsWith('www.')) return 1;
  return 2;
}

export async function resolveContentTarget(entry, suffixes = []) {
  const page = await fetchPage(entry);
  if (isContentPage(page.body)) return hostOf(page.url);
  const hosts = [];
  for (const m of page.body.matchAll(/href="(https?:\/\/[^"]+)"/gi)) {
    const host = hostOf(m[1]);
    if (host && host !== hostOf(page.url) && !hosts.includes(host)) hosts.push(host);
  }
  hosts.sort((a, b) => rankHost(a, suffixes) - rankHost(b, suffixes));
  const candidates = hosts.slice(0, 8);
  const results = await Promise.all(candidates.map(async (host) => {
    try {
      const probed = await fetchPage('https://' + host + '/');
      return isContentPage(probed.body) ? host : '';
    } catch {
      return '';
    }
  }));
  return results.find(Boolean) || '';
}

function contentSuffix(host) {
  const parts = host.split('.');
  return parts.length >= 3 ? parts.slice(1).join('.') : host;
}

function todayShanghai() {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Shanghai', year: 'numeric', month: '2-digit', day: '2-digit' })
    .format(new Date());
}

export async function checkConfig(config) {
  const failures = [];
  for (const homeway of config.routes.homeway) {
    try {
      const page = await fetchPage(homeway);
      const lines = parseReleaseLines(page.body);
      const domestic = lines.find((x) => x.kind === 'domestic');
      const overseas = lines.find((x) => x.kind === 'overseas');
      if (!domestic || !overseas) throw new Error('发布页缺少国内/海外线路标签');
      const target = await resolveContentTarget(domestic.url, config.routes.suffixes);
      if (!target) throw new Error('未能探测到可用真实内容域');
      return { homeway, domestic: domestic.url, overseas: overseas.url, target, suffix: contentSuffix(target) };
    } catch (e) {
      failures.push(homeway + ': ' + (e?.message || String(e)));
    }
  }
  throw new Error(failures.join('; '));
}

async function main() {
  const apply = process.argv.includes('--apply');
  const configPath = resolve(ROOT, 'route-config.json');
  const config = JSON.parse(readFileSync(configPath, 'utf8'));
  const observed = await checkConfig(config);
  console.log(`发布页: ${observed.homeway}`);
  console.log(`国内入口: ${observed.domestic} · 海外入口: ${observed.overseas}`);
  console.log(`真实内容域: ${observed.target} · 后缀: ${observed.suffix}`);
  const suffixes = [observed.suffix, ...config.routes.suffixes.filter((s) => s !== observed.suffix)].slice(0, 5);
  const changed = JSON.stringify(suffixes) !== JSON.stringify(config.routes.suffixes);
  if (!changed) {
    console.log('线路配置无需更新。');
    return;
  }
  console.log('检测到新的内容域后缀：' + suffixes.join(', '));
  if (!apply) {
    console.error('配置已漂移；使用 --apply 生成候选更新。');
    process.exit(2);
  }
  config.version += 1;
  config.updatedAt = todayShanghai();
  config.routes.suffixes = suffixes;
  writeFileSync(configPath, JSON.stringify(config, null, 2) + '\n');
  console.log(`已更新 route-config.json -> v${config.version} (${config.updatedAt})`);
}

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  main().catch((e) => {
    console.error('线路监测失败: ' + (e?.message || String(e)));
    process.exit(1);
  });
}
