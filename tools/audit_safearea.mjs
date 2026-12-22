#!/usr/bin/env node
/**
 * 安全区审计：抓当前屏幕的布局树，找出「顶到状态栏以下不足」的文本节点，
 * 以及相邻同级节点之间过大的垂直留白。
 *
 * 用法：node tools/audit_safearea.mjs <device> [statusBarPx]
 */
import { execFileSync } from 'node:child_process';

const device = process.argv[2] || '192.168.3.138:39477';
const statusBar = Number(process.argv[3] || 110);

const raw = execFileSync('devecocli', ['ui', 'layout', '--device', device, '--format', 'json'], {
  encoding: 'utf8', shell: true, maxBuffer: 64 * 1024 * 1024,
});
const start = raw.indexOf('[');
const end = raw.lastIndexOf(']');
const tree = JSON.parse(raw.slice(start, end + 1));

const rows = [];
function walk(n, depth) {
  const b = n.bounds || [];
  const text = (n.text || '').trim();
  if (b.length === 4 && text.length > 0) rows.push({ type: n.type, text, x: b[0], y: b[1], w: b[2], h: b[3], depth });
  for (const c of n.children || []) walk(c, depth + 1);
}
tree.forEach((n) => walk(n, 0));

const risky = rows.filter((r) => r.y < statusBar && r.h > 0);
console.log(`状态栏高度参考: ${statusBar}px，文本节点 ${rows.length} 个`);
if (risky.length === 0) {
  console.log('✓ 没有文本节点压在状态栏区域');
} else {
  console.log('✗ 压住状态栏的文本：');
  risky.slice(0, 10).forEach((r) => console.log(`  y=${r.y} h=${r.h} "${r.text.slice(0, 24)}"`));
}

// 同级（同 depth）相邻节点的垂直间隔
rows.sort((a, b) => a.y - b.y);
const gaps = [];
for (let i = 1; i < rows.length; i++) {
  const a = rows[i - 1];
  const b = rows[i];
  if (a.depth !== b.depth) continue;
  const gap = b.y - (a.y + a.h);
  if (gap > 160) gaps.push({ gap, from: a.text.slice(0, 18), to: b.text.slice(0, 18) });
}
if (gaps.length > 0) {
  console.log('\n较大垂直留白（>160px ≈ 50vp）：');
  gaps.slice(0, 8).forEach((g) => console.log(`  ${g.gap}px  "${g.from}" → "${g.to}"`));
} else {
  console.log('\n✓ 未发现超过 160px 的同级垂直留白');
}
