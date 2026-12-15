// 播放器纯函数与选项映射测试：转译执行真实 PlayerOptions.ets，仅替换 MediaKit 枚举。
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const root = process.env.MRDS_PROJECT_ROOT || fileURLToPath(new URL('../', import.meta.url));
const sdkRoot = process.env.DEVECO_SDK_HOME || path.join(process.env.DEVECO_STUDIO_HOME || 'D:\\DevEco Studio', 'sdk');
const tsCandidates = [
  process.env.DEVECO_TS_PATH,
  path.join(sdkRoot, 'default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'),
  'D:/DevEco Studio/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'
].filter(Boolean);
const tsPath = tsCandidates.find((candidate) => fs.existsSync(candidate));
if (!tsPath) {
  throw new Error('DevEco SDK TypeScript not found; set DEVECO_SDK_HOME or DEVECO_TS_PATH');
}
const ts = require(tsPath);
const source = fs.readFileSync(path.join(root, 'MrdsApp/entry/src/main/ets/player/PlayerOptions.ets'), 'utf8')
  .replace(/\r\n/g, '\n');
const PlaybackSpeed = {
  SPEED_FORWARD_0_75_X: 0, SPEED_FORWARD_1_00_X: 1, SPEED_FORWARD_1_25_X: 2,
  SPEED_FORWARD_1_75_X: 3, SPEED_FORWARD_2_00_X: 4, SPEED_FORWARD_0_50_X: 5,
  SPEED_FORWARD_1_50_X: 6, SPEED_FORWARD_3_00_X: 7, SPEED_FORWARD_0_25_X: 8, SPEED_FORWARD_0_125_X: 9
};
const VideoScaleType = {
  VIDEO_SCALE_TYPE_FIT: 0, VIDEO_SCALE_TYPE_FIT_CROP: 1, VIDEO_SCALE_TYPE_SCALED_ASPECT: 2
};
const context = { exports: {}, require: (name) => name === '@kit.MediaKit' ? { media: { PlaybackSpeed, VideoScaleType } } : {} };
vm.createContext(context);
vm.runInContext(ts.transpileModule(source, { compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS } }).outputText, context);
const api = context.exports;

test('time formatting handles zero, invalid, minute boundaries and hours', () => {
  for (const value of [0, -1, NaN, Infinity, -Infinity, 999]) assert.equal(api.formatPlaybackTime(value), '00:00');
  assert.equal(api.formatPlaybackTime(1000), '00:01');
  assert.equal(api.formatPlaybackTime(59999), '00:59');
  assert.equal(api.formatPlaybackTime(60000), '01:00');
  assert.equal(api.formatPlaybackTime(1016100), '16:56');
  assert.equal(api.formatPlaybackTime(3599999), '59:59');
  assert.equal(api.formatPlaybackTime(3600000), '1:00:00');
  assert.equal(api.formatPlaybackTime(3723000), '1:02:03');
  assert.equal(api.formatPlaybackDuration(1129000), '18:49');
});

test('clamp and seek targets stay within finite bounds', () => {
  assert.equal(api.clampNumber(NaN, 2, 8), 2);
  assert.equal(api.clampNumber(Infinity, 2, 8), 2);
  assert.equal(api.clampNumber(5, 2, 8), 5);
  assert.equal(api.clampSeekMs(-500, 10000), 0);
  assert.equal(api.clampSeekMs(20000, 10000), 10000);
  assert.equal(api.clampSeekMs(1234.6, 10000), 1235);
  assert.equal(api.clampSeekMs(100, 0), 0);
  assert.equal(api.seekDeltaMs(5000, 10000, 20000), 15000);
  assert.equal(api.seekDeltaMs(1000, -10000, 20000), 0);
  assert.equal(api.seekDeltaMs(19000, 10000, 20000), 20000);
});

test('percent and track conversions handle boundaries and duration zero', () => {
  assert.equal(api.percentToMs(50, 100000), 50000);
  assert.equal(api.percentToMs(120, 100000), 100000);
  assert.equal(api.percentToMs(50, 0), 0);
  assert.equal(api.msToPercent(25000, 100000), 25);
  assert.equal(api.msToPercent(-1, 100000), 0);
  assert.equal(api.msToPercent(1000, 0), 0);
  assert.equal(api.trackRatio(1, 4), 0.25);
  assert.equal(api.trackRatio(5, 4), 1);
  assert.equal(api.trackRatio(0, 0), 0);
});

test('horizontal gesture seek maps whole width to bounded 15% window (30s..120s)', () => {
  // 60s video -> 30s window; half swipe -> +15s.
  assert.equal(api.gestureSeekTarget(10000, 210, 420, 60000), 25000);
  // 18m49s = 1129000ms -> 15% >120s -> capped 120s; half swipe +60s.
  assert.equal(api.gestureSeekTarget(100000, 210, 420, 1129000), 160000);
  // 2h video -> capped 120s; full right swipe +120s clamped to duration.
  assert.equal(api.gestureSeekTarget(7100000, 420, 420, 7200000), 7200000);
  // left swipe clamps at 0.
  assert.equal(api.gestureSeekTarget(5000, -420, 420, 7200000), 0);
  // invalid geometry never yields NaN.
  assert.equal(api.gestureSeekTarget(5000, 100, 0, 60000), 5000);
  assert.equal(api.gestureSeekTarget(5000, 100, 420, 0), 0);
});

test('speed options are unique, ordered and map through media.PlaybackSpeed enum', () => {
  const speeds = api.PLAYER_SPEED_OPTIONS;
  assert.equal(speeds.length, 8);
  assert.deepEqual(Array.from(speeds, (s) => s.label), ['0.5×', '0.75×', '1.0×', '1.25×', '1.5×', '1.75×', '2.0×', '3.0×']);
  assert.deepEqual(Array.from(speeds, (s) => s.rate), [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 3]);
  assert.equal(speeds[0].speed, PlaybackSpeed.SPEED_FORWARD_0_50_X);
  assert.equal(speeds[1].speed, PlaybackSpeed.SPEED_FORWARD_0_75_X);
  assert.equal(speeds[7].speed, PlaybackSpeed.SPEED_FORWARD_3_00_X);
  assert.equal(speeds[api.PLAYER_DEFAULT_SPEED_INDEX].label, '1.0×');
  assert.equal(speeds[api.PLAYER_DEFAULT_SPEED_INDEX].speed, PlaybackSpeed.SPEED_FORWARD_1_00_X);
});

test('scale options default to aspect-preserving fit, with crop and stretch explicitly mapped', () => {
  const scales = api.PLAYER_SCALE_OPTIONS;
  assert.deepEqual(Array.from(scales, (s) => s.label), ['适应', '铺满', '拉伸']);
  assert.equal(scales[api.PLAYER_DEFAULT_SCALE_INDEX].mode, VideoScaleType.VIDEO_SCALE_TYPE_SCALED_ASPECT);
  assert.equal(scales[1].mode, VideoScaleType.VIDEO_SCALE_TYPE_FIT_CROP);
  assert.equal(scales[2].mode, VideoScaleType.VIDEO_SCALE_TYPE_FIT);
  for (const option of Array.from(scales)) assert.ok(option.hint.length > 0);
});
