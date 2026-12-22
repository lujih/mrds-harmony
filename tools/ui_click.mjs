// Deterministic UI click: find a node by text/type from layout dump, click its center.
// usage: node ui_click.mjs --text "收藏" [--index 0] | --type Image --area-min 200000 [--near y]
import { execFileSync } from 'node:child_process';

const argv = process.argv.slice(2);
function arg(name, def = '') {
  const i = argv.indexOf('--' + name);
  return i >= 0 ? argv[i + 1] : def;
}
const text = arg('text');
const type = arg('type');
const index = Number(arg('index', '0'));
const areaMin = Number(arg('area-min', '0'));

const raw = execFileSync('devecocli', ['ui', 'layout', '--device', (process.env.MRDS_DEVICE || '192.168.3.138:39477'), '--format', 'json'], {
  cwd: 'E:/workspace/mrds/MrdsApp',
  encoding: 'utf8',
  shell: true,
  maxBuffer: 32 * 1024 * 1024,
});
const tree = JSON.parse(raw.slice(raw.indexOf('['), raw.lastIndexOf(']') + 1));
const hits = [];
function walk(n) {
  if (!n) return;
  const t = n.text ?? '';
  const okText = text ? t.includes(text) : true;
  const okType = type ? n.type === type : true;
  if (okText && okType && n.bounds) {
    const [l, tp, r, b] = n.bounds;
    const area = (r - l) * (b - tp);
    if (area >= areaMin) {
      hits.push({ cx: Math.round((l + r) / 2), cy: Math.round((tp + b) / 2), area, text: t.slice(0, 30), type: n.type });
    }
  }
  (n.children ?? []).forEach(walk);
}
tree.forEach(walk);
hits.sort((a, b) => (a.cy - b.cy) || (a.cx - b.cx));
if (hits.length === 0) {
  console.log('NOT_FOUND');
  process.exit(2);
}
const target = hits[Math.min(index, hits.length - 1)];
console.log('tap', target.cx, target.cy, '|', target.type, target.text, 'hits=', hits.length);
const out = execFileSync('devecocli', ['ui', 'click', '--device', (process.env.MRDS_DEVICE || '192.168.3.138:39477'), String(target.cx), String(target.cy)], {
  cwd: 'E:/workspace/mrds/MrdsApp',
  encoding: 'utf8',
  shell: true,
});
console.log(out.trim().split('\n').slice(-1)[0]);
