// List clickable nodes with pixel area above a threshold (for precise UI targeting).
import { execFileSync } from 'node:child_process';

const minArea = Number(process.argv[2] ?? 200000);
const raw = execFileSync('devecocli', ['ui', 'layout', '--format', 'json'], {
  cwd: 'E:/workspace/mrds/MrdsApp',
  encoding: 'utf8',
  shell: true,
  maxBuffer: 32 * 1024 * 1024,
});
const tree = JSON.parse(raw.slice(raw.indexOf('['), raw.lastIndexOf(']') + 1));
const out = [];
function walk(n) {
  if (!n) return;
  if (n.clickable && n.bounds) {
    const [l, t, r, b] = n.bounds;
    const area = (r - l) * (b - t);
    if (area >= minArea) out.push({ type: n.type, text: (n.text ?? '').slice(0, 24), cx: Math.round((l + r) / 2), cy: Math.round((t + b) / 2), w: r - l, h: b - t });
  }
  (n.children ?? []).forEach(walk);
}
tree.forEach(walk);
console.log(JSON.stringify(out, null, 1));
