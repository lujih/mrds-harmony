import assert from 'node:assert/strict';
import fs from 'node:fs';

const raw = fs.readFileSync(new URL('./fixtures/comments-203235.json', import.meta.url), 'utf8');
const list = JSON.parse(raw);

assert.ok(Array.isArray(list), 'comments payload must be an array');
assert.ok(list.length > 0, 'fixture should contain comments');

for (const c of list) {
  assert.ok(typeof c.coid === 'string' || typeof c.coid === 'number', 'coid required');
  assert.equal(typeof c.author, 'string', 'author required');
  assert.equal(typeof c.text, 'string', 'text required');
  assert.equal(typeof c.date, 'string', 'date required');
  assert.ok(Array.isArray(c.children), 'children must be array');
  for (const child of c.children) {
    assert.equal(typeof child.author, 'string', 'child author required');
    assert.equal(typeof child.text, 'string', 'child text required');
  }
}

const withChildren = list.filter((c) => c.children.length > 0);
assert.ok(withChildren.length > 0, 'fixture should cover nested replies');

console.log(`comments contract: ${list.length} top-level, ${withChildren.length} with children — PASS`);
