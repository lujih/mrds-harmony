// Find on-screen node center by text/type from `devecocli ui layout --format json`.
import { execFileSync } from 'node:child_process';

const needle = process.argv[2] ?? '';
const mode = process.argv[3] ?? 'text'; // text | type
const cwd = process.argv[4] ?? 'E:/workspace/mrds/MrdsApp';

const raw = execFileSync('devecocli', ['ui', 'layout', '--device', '192.168.3.100:39477', '--format', 'json'], {
  cwd,
  encoding: 'utf8',
  shell: true,
  maxBuffer: 32 * 1024 * 1024,
});
const start = raw.indexOf('[');
const end = raw.lastIndexOf(']');
const tree = JSON.parse(raw.slice(start, end + 1));

const hits = [];
function walk(node) {
  if (!node) return;
  const t = node.text ?? '';
  const match = mode === 'type' ? node.type === needle : t.includes(needle);
  if (match && node.bounds) {
    const [l, tp, r, b] = node.bounds;
    hits.push({
      text: t.slice(0, 40),
      type: node.type,
      center: [Math.round((l + r) / 2), Math.round((tp + b) / 2)],
      bounds: node.bounds,
      clickable: !!node.clickable,
    });
  }
  (node.children ?? []).forEach(walk);
}
tree.forEach(walk);
console.log(JSON.stringify(hits.slice(0, 12), null, 1));
