// 文档维护守卫：全仓 Markdown 本地链接可达，现行文档与历史归档边界稳定。
import assert from 'node:assert';
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const skip = new Set([
  '.git', '.agents', '.hvigor', '.taste-skill', 'node_modules', 'tmp', 'dist',
  'build', 'screenshots', '.uiux-review'
]);
const markdown = [];

function walk(dir) {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (skip.has(entry.name)) continue;
    const full = join(dir, entry.name);
    if (entry.isDirectory()) {
      walk(full);
    } else if (entry.name.endsWith('.md')) {
      markdown.push(full);
    }
  }
}

let failed = 0;
const check = (name, fn) => {
  try {
    fn();
    console.log('  ✓ ' + name);
  } catch (e) {
    failed++;
    console.log('  ✗ ' + name + '\n    ' + (e?.message || String(e)));
  }
};

walk(root);
const broken = [];
const linkPattern = /\]\(([^)]+)\)/g;
for (const file of markdown) {
  const text = readFileSync(file, 'utf8');
  let match;
  while ((match = linkPattern.exec(text)) !== null) {
    const link = match[1].trim().replace(/^<|>$/g, '').split('#')[0];
    if (!link || /^(https?:|mailto:)/.test(link)) continue;
    if (/\.(png|jpe?g|webp|gif|hap|hsp|har|app|docx)$/i.test(link)) continue;
    let decoded = link;
    try {
      decoded = decodeURIComponent(link);
    } catch {
      broken.push(`${relative(root, file)} -> ${link} (非法转义)`);
      continue;
    }
    const target = resolve(dirname(file), decoded);
    if (!existsSync(target)) broken.push(`${relative(root, file)} -> ${link}`);
  }
}

console.log('docs maintenance');
check('全仓 Markdown 相对链接可达', () => {
  assert.equal(broken.length, 0, broken.join('\n    '));
  assert.ok(markdown.length >= 60, '文档扫描数量异常偏少');
});
check('现行文档只保留当前口径，历史文档位于分类归档', () => {
  const current = readdirSync(join(root, 'docs'), { withFileTypes: true })
    .filter((entry) => entry.isFile() && entry.name.endsWith('.md'))
    .map((entry) => entry.name)
    .sort();
  assert.deepEqual(current, [
    'DEV-PITFALLS.md',
    'PERF-M0-BASELINE-2026-12-27.md',
    'PERF-OPTIMIZATION-PLAN-2026-12-27.md',
    'PHONE-UIUX-2026-12-29.md',
    'README.md',
    'RELEASE.md',
    'REMEDIATION-PLAN-2026-12-29.md',
    'ROUTE-CONFIG.md',
    'SHORT-VIDEO-FLOW.md',
    'TABLET-UIUX.md',
    'TESTING.md',
    'UIUX-FIXES-2026-12-28.md',
    'ui-lint.md'
  ]);
  for (const category of ['releases', 'audits', 'plans', 'design-history', 'notes']) {
    const dir = join(root, 'docs', 'archive', category);
    assert.ok(statSync(dir).isDirectory(), category);
    assert.ok(readdirSync(dir).length > 0, category + ' 不应为空');
  }
  assert.ok(existsSync(join(root, 'docs', 'archive', 'README.md')));
});
check('失效占位页与损坏日志已移除，现行入口保留', () => {
  assert.equal(existsSync(join(root, 'docs', 'distribution.md')), false);
  assert.equal(existsSync(join(root, 'docs', 'ui-polish-log.md')), false);
  assert.ok(existsSync(join(root, 'docs', 'RELEASE.md')));
  assert.ok(existsSync(join(root, 'docs', 'ROUTE-CONFIG.md')));
});
check('文档索引明确区分现行文档与历史归档', () => {
  const index = readFileSync(join(root, 'docs', 'README.md'), 'utf8');
  const archive = readFileSync(join(root, 'docs', 'archive', 'README.md'), 'utf8');
  assert.match(index, /本页只列\*\*现行文档\*\*/);
  assert.match(index, /\[archive\/README\.md\]\(archive\/README\.md\)/);
  assert.match(archive, /归档即冻结/);
  assert.match(archive, /已移除文档/);
});

console.log('');
if (failed > 0) {
  console.error(`FAILED: ${failed} check(s)`);
  process.exit(1);
}
console.log('ALL PASS');
