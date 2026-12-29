#!/usr/bin/env node
// 线路控制面生成器：人工维护的 route-seeds.json -> 已验证候选池快照正文。
// 只读取种子、绝不改种子；未变化返回退出码 10，发现/验证失败返回 1。
import { createHash } from 'node:crypto';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const UA = 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36 MrdsHarmony/1.2';
const cookies = new Map();
const DEFAULT_MIN_CLIENT_VERSION = 1000037;
const REFRESH_AFTER_SEC = 600;
const MAX_TARGETS = 8;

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

function isHttpsUrl(raw) {
  if (typeof raw !== 'string' || raw.length < 12 || raw.length > 512 || /[\s\\]/.test(raw)) return false;
  try {
    const u = new URL(raw);
    if (u.protocol !== 'https:' || u.username || u.password || u.hostname.length < 4) return false;
    const host = u.hostname.toLowerCase();
    if (host === 'localhost' || host.endsWith('.local') || host.endsWith('.internal')) return false;
    if (/^\d+\.\d+\.\d+\.\d+$/.test(host)) {
      const [a, b] = host.split('.').map(Number);
      if (a === 0 || a === 10 || a === 127 || a >= 224 || (a === 100 && b >= 64 && b <= 127) ||
        (a === 169 && b === 254) || (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168)) return false;
    }
    return true;
  } catch {
    return false;
  }
}

export function validateSeeds(seeds) {
  if (!seeds || seeds.schema !== 1 || !Array.isArray(seeds.releasePages) || seeds.releasePages.length < 1 ||
    seeds.releasePages.length > 3) {
    throw new Error('route-seeds.json 必须是 schema 1 且含 1–3 个 releasePages');
  }
  const seen = new Set();
  for (const url of seeds.releasePages) {
    if (!isHttpsUrl(url)) throw new Error('releasePages 仅允许公网 HTTPS 地址: ' + url);
    if (seen.has(url)) throw new Error('releasePages 存在重复地址: ' + url);
    seen.add(url);
  }
  return seeds;
}

/** 跟随 HTTP 跳转、CloudFront PoW 与「加载中…」JS 跳板。 */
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

/** 与客户端应急解析同口径：只取发布页标签最近的两条官方入口。 */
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

function rankHost(host) {
  const labels = host.split('.');
  return labels.length >= 3 && !host.startsWith('www.') && !host.includes('mrds') ? 0 : 1;
}

/** 从官方入口页发现所有真实内容域候选（并发验证，去重限量）。 */
export async function resolveContentTargets(entry, maxTargets = MAX_TARGETS) {
  const page = await fetchPage(entry);
  const verified = [];
  const add = (host) => {
    if (host && isHttpsUrl('https://' + host + '/') && !verified.includes(host)) verified.push(host);
  };
  if (isContentPage(page.body)) add(hostOf(page.url));
  const hosts = [];
  for (const m of page.body.matchAll(/href="(https?:\/\/[^"]+)"/gi)) {
    const host = hostOf(m[1]);
    if (host && host !== hostOf(page.url) && !hosts.includes(host)) hosts.push(host);
  }
  hosts.sort((a, b) => rankHost(a) - rankHost(b));
  const candidates = hosts.slice(0, 12);
  const results = await Promise.all(candidates.map(async (host) => {
    try {
      const probed = await fetchPage('https://' + host + '/');
      return isContentPage(probed.body) ? host : '';
    } catch {
      return '';
    }
  }));
  for (const host of results) add(host);
  return verified.slice(0, maxTargets).map((host) => 'https://' + host);
}

function mergeTargets(previous, role, entry, discovered) {
  if (discovered.length > 0) return discovered;
  if (previous?.schema === 2 && Array.isArray(previous.routes)) {
    const old = previous.routes.find((pool) => pool && pool.role === role && pool.entry === entry);
    if (old && Array.isArray(old.targets)) return old.targets.slice(0, MAX_TARGETS);
  }
  return [];
}

export function buildSnapshotPayload(previous, discovered) {
  const domesticTargets = mergeTargets(previous, 'domestic', discovered.domestic.entry, discovered.domestic.targets);
  const overseasTargets = mergeTargets(previous, 'overseas', discovered.overseas.entry, discovered.overseas.targets);
  if (domesticTargets.length === 0 && overseasTargets.length === 0) {
    throw new Error('国内/海外均未验证出真实内容域，拒绝生成空快照');
  }
  const routes = [
    {
      role: 'domestic', label: '国内访问', entry: discovered.domestic.entry,
      targets: domesticTargets
    },
    {
      role: 'overseas', label: '海外访问', entry: discovered.overseas.entry,
      targets: overseasTargets
    }
  ];
  const unchanged = previous?.schema === 2 && previous.sequence >= 1 &&
    JSON.stringify(previous.routes) === JSON.stringify(routes);
  return {
    unchanged,
    payload: {
      schema: 2,
      sequence: unchanged ? previous.sequence : (previous?.schema === 2 && previous.sequence > 0 ? previous.sequence + 1 : 1),
      generatedAt: unchanged ? previous.generatedAt : new Date().toISOString(),
      refreshAfterSec: REFRESH_AFTER_SEC,
      minClientVersion: DEFAULT_MIN_CLIENT_VERSION,
      routes
    }
  };
}

/** 从已有签名信封中读取上一版正文；仅由控制面读取自己的 route-data 分支。 */
export function loadPreviousPayload(file) {
  if (!file || !existsSync(file)) return null;
  try {
    const envelope = JSON.parse(readFileSync(file, 'utf8'));
    const payload = JSON.parse(Buffer.from(envelope.payload, 'base64url').toString('utf8'));
    return payload?.schema === 2 ? payload : null;
  } catch {
    return null;
  }
}

export async function discoverFromSeeds(seeds) {
  validateSeeds(seeds);
  const failures = [];
  for (const homeway of seeds.releasePages) {
    try {
      const page = await fetchPage(homeway);
      const lines = parseReleaseLines(page.body);
      const domestic = lines.find((x) => x.kind === 'domestic');
      const overseas = lines.find((x) => x.kind === 'overseas');
      if (!domestic || !overseas) throw new Error('发布页缺少国内/海外官方入口');
      const [domesticTargets, overseasTargets] = await Promise.all([
        resolveContentTargets(domestic.url).catch(() => []),
        resolveContentTargets(overseas.url).catch(() => [])
      ]);
      if (domesticTargets.length === 0 && overseasTargets.length === 0) {
        throw new Error('入口页均未验证出真实内容域');
      }
      return {
        releasePage: homeway,
        domestic: { entry: domestic.url, targets: domesticTargets },
        overseas: { entry: overseas.url, targets: overseasTargets }
      };
    } catch (e) {
      failures.push(homeway + ': ' + (e?.message || String(e)));
    }
  }
  throw new Error('全部发布页种子均失败: ' + failures.join('; '));
}

function arg(name, fallback = '') {
  const i = process.argv.indexOf(name);
  return i >= 0 && i + 1 < process.argv.length ? process.argv[i + 1] : fallback;
}

async function main() {
  const input = resolve(ROOT, arg('--in', 'route-seeds.json'));
  const out = arg('--out', '');
  const previous = loadPreviousPayload(arg('--previous', ''));
  const seeds = validateSeeds(JSON.parse(readFileSync(input, 'utf8')));
  const discovered = await discoverFromSeeds(seeds);
  console.log(`发布页: ${discovered.releasePage}`);
  console.log(`国内: ${discovered.domestic.entry} -> ${discovered.domestic.targets.length} 个已验证候选`);
  console.log(`海外: ${discovered.overseas.entry} -> ${discovered.overseas.targets.length} 个已验证候选`);
  const built = buildSnapshotPayload(previous, discovered);
  if (built.unchanged) {
    console.log('候选池无变化，不生成新序号。');
    process.exit(10);
  }
  if (!out) throw new Error('候选池有变化时必须指定 --out');
  const output = resolve(ROOT, out);
  writeFileSync(output, JSON.stringify(built.payload, null, 2) + '\n');
  console.log(`已生成线路快照 #${built.payload.sequence} (${built.payload.generatedAt}) -> ${output}`);
}

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  main().catch((e) => {
    console.error('线路控制面生成失败: ' + (e?.message || String(e)));
    process.exit(1);
  });
}
