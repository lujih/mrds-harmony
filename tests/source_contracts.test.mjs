// 源码契约守卫：Node 环境无法直接执行 ArkTS，这些用例锁定本轮已修复的关键结构性不变量。
// 它们不替代设备/ArkTS 测试，但能防止已确认缺陷被回退成旧实现。
import assert from 'node:assert/strict';
import fs from 'node:fs';

const read = (p) => fs.readFileSync(new URL(`../${p}`, import.meta.url), 'utf8');
const checks = [
  ['XComponent 起播不依赖仅 native library 才触发的 onLoad', 'MrdsApp/ui_video/src/main/ets/view/PlayPlayer.ets',
    (s) => assert.match(s, /onSurfaceCreated\(surfaceId: string\)/) && assert.doesNotMatch(s, /\.onLoad\(/)],
  ['播放器 XComponent 使用 XComponentType.SURFACE', 'MrdsApp/ui_video/src/main/ets/view/PlayPlayer.ets',
    (s) => assert.match(s, /type:\s*XComponentType\.SURFACE/)],
  ['播放器画面补丁扣除外层 32vp 留白', 'MrdsApp/ui_video/src/main/ets/view/PlayPlayer.ets',
    (s) => assert.match(s, /Math\.max\(0,\s*this\.xComponentWidth - 32\)/)],
  ['PlayerPage 不再固定关闭沉浸或靠延时回调清理', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.doesNotMatch(s, /setWindowLayoutFullScreen\(false\)/) && assert.doesNotMatch(s, /setTimeout\(/)],
  ['PlayerPage 退页恢复窗口基线', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /baselineLayoutFullScreen/) && assert.match(s, /restoreWindowBaseline\(\)/)],
  ['VideoController 注册 audioInterrupt 并避免 released 回调重复 release', 'MrdsApp/ui_video/src/main/ets/controller/VideoController.ets',
    (s) => assert.match(s, /'audioInterrupt'/) && assert.doesNotMatch(s, /case AvplayerStatus\.RELEASED:[\s\S]{0,200}player\.release\(\)/)],
  ['PlayerPage 读取毫秒进度而非展示字符串', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /getPositionMs\(\)/) && assert.match(s, /getDurationMs\(\)/) && assert.doesNotMatch(s, /parseTimeMs/)],
  ['EntryAbility 在 loadContent 前等待 Store 初始化', 'MrdsApp/entry/src/main/ets/entryability/EntryAbility.ets',
    (s) => assert.ok(s.indexOf('await Promise.all') >= 0 && s.indexOf('await Promise.all') < s.indexOf("windowStage.loadContent"))],
  ['Store 使用串行写队列并发布 storeReady', 'MrdsApp/entry/src/main/ets/service/Store.ets',
    (s) => assert.match(s, /writeQueue/) && assert.match(s, /storeReady/)],
  ['NetImage 监听 src 变化并实现复用回调', 'MrdsApp/entry/src/main/ets/view/NetImage.ets',
    (s) => assert.match(s, /@Watch\('onSrcChanged'\)\s+src/) && assert.match(s, /aboutToReuse\(/) && assert.match(s, /aboutToRecycle\(/)]
];

let failed = 0;
for (const [name, file, check] of checks) {
  try {
    check(read(file));
    console.log('  ✓ ' + name);
  } catch (e) {
    failed++;
    console.log('  ✗ ' + name + '\n    ' + e.message + ' [' + file + ']');
  }
}
if (failed > 0) {
  console.error(`source contracts FAILED: ${failed}`);
  process.exit(1);
}
console.log('source contracts PASS');
