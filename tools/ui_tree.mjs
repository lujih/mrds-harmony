import { execFileSync } from 'node:child_process';
import { writeFileSync } from 'node:fs';

const device = process.argv[2] || '192.168.3.100:39477';
const raw = execFileSync('devecocli', ['ui', 'layout', '--device', device, '--format', 'json', '--mode', 'full'], {
  encoding: 'utf8', shell: true, maxBuffer: 128 * 1024 * 1024, stdio: ['ignore', 'pipe', 'ignore'],
});
const start = raw.indexOf('[');
const end = raw.lastIndexOf(']');
const tree = JSON.parse(raw.slice(start, end + 1));

const lines = [];
const walk = (n, d) => {
  const b = n.bounds || n.rect || [];
  const t = n.type || n.$type || n.name || '?';
  const text = n.text ? ' text="' + String(n.text).slice(0, 10) + '"' : '';
  lines.push(' '.repeat(d * 2) + t + ' ' + JSON.stringify(b) + text);
  (n.children || []).forEach((c) => walk(c, d + 1));
};
tree.forEach((n) => walk(n, 0));
writeFileSync('tmp/od/layout_tree.txt', lines.join('\n'));
console.log('nodes', lines.length);
