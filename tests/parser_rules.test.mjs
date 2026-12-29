// parser.json 页面解析规则测试：结构、正则可编译、默认规则完整；线路种子不属于本文件。
import assert from 'node:assert';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const rules = JSON.parse(readFileSync(join(root, 'parser.json'), 'utf8'));

let failed = 0;
const check = (name, fn) => {
  try {
    fn();
    console.log('  ✓ ' + name);
  } catch (e) {
    failed++;
    console.log('  ✗ ' + name + '\n    ' + e.message);
  }
};

console.log('parser rules');
check('version / updatedAt', () => {
  assert.equal(rules.version, 8);
  assert.equal(rules.updatedAt, '2026-12-29');
  assert.deepEqual(Object.keys(rules).sort(), ['detail', 'list', 'search', 'updatedAt', 'version']);
});
check('list rules', () => {
  for (const key of ['title', 'cover']) {
    assert.ok(Array.isArray(rules.list[key]) && rules.list[key].length > 0, key);
    for (const p of rules.list[key]) new RegExp(p);
  }
  for (const key of ['infoBlock', 'author', 'dateMeta', 'dateText', 'badge']) {
    assert.ok(typeof rules.list[key] === 'string' && rules.list[key].length > 0, key);
    new RegExp(rules.list[key]);
  }
});
check('detail rules', () => {
  assert.ok(Array.isArray(rules.detail.title) && rules.detail.title.length > 0);
  for (const p of rules.detail.title) new RegExp(p);
  for (const key of ['bodyStart', 'videoConfig', 'videoUrl']) new RegExp(rules.detail[key]);
  for (const p of rules.detail.bodyEnd) new RegExp(p);
  for (const attr of ['data-xkrkllgl', 'data-src', 'src']) {
    assert.ok(rules.detail.imageAttrs.includes(attr), attr);
  }
});
check('search next rule', () => new RegExp(rules.search.next));
check('线路种子已迁出页面规则', () => assert.equal(rules.routes, undefined));

console.log('');
if (failed > 0) {
  console.error(`FAILED: ${failed} check(s)`);
  process.exit(1);
}
console.log('ALL PASS');
