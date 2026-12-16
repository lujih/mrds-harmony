// 源码契约守卫：Node 环境无法直接执行 ArkTS，这些用例锁定自研播放器的关键架构不变量。
// 它们不替代真机/ArkTS 测试，但能防止已确认缺陷被回退成旧实现。
import assert from 'node:assert/strict';
import fs from 'node:fs';

const read = (p) => fs.readFileSync(new URL(`../${p}`, import.meta.url), 'utf8');
const checks = [
  ['播放器使用 AVPlayer + XComponent 自研引擎', 'MrdsApp/entry/src/main/ets/player/PlayerEngine.ets',
    (s) => assert.match(s, /media\.createAVPlayer\(\)/) && assert.match(s, /\.on\('stateChange'/)],
  ['XComponent 使用 SURFACE 且通过 onSurfaceCreated/onSurfaceDestroyed 交付 surface', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /type:\s*XComponentType\.SURFACE/) && assert.match(s, /onSurfaceCreated\(surfaceId: string\)/) && assert.match(s, /onSurfaceDestroyed\(surfaceId: string\)/) && assert.doesNotMatch(s, /\.onLoad\(/)],
  ['引擎注册完整播控回调（timeUpdate/durationUpdate/seekDone/bufferingUpdate/videoSizeChange/error/audioInterrupt）', 'MrdsApp/entry/src/main/ets/player/PlayerEngine.ets',
    (s) => ['timeUpdate', 'durationUpdate', 'seekDone', 'bufferingUpdate', 'videoSizeChange', 'error', 'audioInterrupt'].every((name) => s.includes(`'${name}'`))],
  ['seek 只在 seekDone 后回写实际进度并恢复播放', 'MrdsApp/entry/src/main/ets/player/PlayerEngine.ets',
    (s) => assert.match(s, /onSeekDone\(/) && assert.match(s, /this\.pendingPlayAfterSeek = resumeAfterSeek/) && assert.match(s, /p\.currentTime/) && assert.match(s, /if \(resume && !this\.disposed\) \{[\s\S]*?this\.intentPlaying = true;[\s\S]*?this\.safePlay\(p\);/)],
  ['引擎释放在销毁/归属校验下只执行一次', 'MrdsApp/entry/src/main/ets/player/PlayerEngine.ets',
    (s) => assert.match(s, /if \(this\.disposed\) \{\s*return;\s*\}\s*this\.disposed = true;/) && assert.match(s, /p\.off\('stateChange'\)/)],
  ['播放器不依赖旧 UIVideo / ui_base vendor', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.doesNotMatch(s, /@hw-agconnect|UIVideo|\bVideoController\b|\bComponentController\b|file:\.\.\/ui_/)],
  ['包清单已移除旧 vendor 依赖', 'MrdsApp/entry/oh-package.json5',
    (s) => assert.doesNotMatch(s, /hw-agconnect|ui_video|ui_base/)],
  ['播放器提供倍速枚举、画面比例、手势 seek、锁定与设置面板', 'MrdsApp/entry/src/main/ets/player/PlayerOptions.ets',
    (s) => ['SPEED_FORWARD_0_50_X', 'SPEED_FORWARD_3_00_X', 'VIDEO_SCALE_TYPE_SCALED_ASPECT', 'VIDEO_SCALE_TYPE_FIT_CROP', 'VIDEO_SCALE_TYPE_FIT'].every((name) => s.includes(name))],
  ['页面实现双击 ±10 秒、横向 seek、左侧亮度/右侧音量、锁定与自动隐藏', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => ['DOUBLE_TAP_SEEK_MS = 10000', "panMode = 'brightness'", "panMode = 'volume'", "this.panMode = 'seek'", 'AUTO_HIDE_MS = 3500', 'toggleLock()'].every((part) => s.includes(part))],
  ['页面实现横竖屏宿主窗口管理与基线恢复', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /setPreferredOrientation\(window\.Orientation\.LANDSCAPE\)/) && assert.match(s, /restoreWindowBaseline\(\)/)],
  ['进度条为自绘三轨 + onTouch 精准拖动，不依赖会被底层手势抢占的原生 Slider', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.doesNotMatch(s, /\bSlider\s*\(/) && assert.match(s, /@State sliderDragging: boolean = false;/) && assert.match(s, /\.hitTestBehavior\(HitTestMode\.Block\)/) && assert.match(s, /onTouch\(\(event: TouchEvent\)/) && assert.match(s, /onSeekTouch\(event\)/) && assert.match(s, /\.width\(this\.bufferedTrackWidth\(\)\)/) && assert.match(s, /\.width\(this\.playedTrackWidth\(\)\)/)],
  ['中央播放切换带 350ms 防抖，避免双击产生两次翻转', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /if \(now - this\.lastToggleAt < 350\)/) && assert.match(s, /this\.lastToggleAt = now;[\s\S]*?this\.engine\.togglePlay\(\);/)],
  ['PlayerPage 后退优先关闭设置面板和退出横屏', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /onBackPressed\(\(\): boolean => \{[\s\S]*?if \(this\.panelOpen\)[\s\S]*?if \(this\.isLandscape\)[\s\S]*?return false;/)],
  ['播放器信息面板绑定公开倍速/画质选项并即时应用', 'MrdsApp/entry/src/main/ets/view/player/PlayerSettingsSheet.ets',
    (s) => assert.match(s, /PLAYER_SPEED_OPTIONS/) && assert.match(s, /PLAYER_SCALE_OPTIONS/) && assert.match(s, /onSpeedSelect\(index\)/) && assert.match(s, /onScaleSelect\(index\)/)],
  ['右侧音量手势只调应用内 AVPlayer：跟手阶段仅更新本地 UI，结束后一次性 setVolume，不驱动 AVVolumePanel volumeLevel', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => !fs.existsSync(new URL('../MrdsApp/entry/src/main/ets/player/PlayerSystemVolume.ets', import.meta.url)) && assert.doesNotMatch(s, /AudioManager\.setVolume|AudioVolumeType\.MEDIA|ACCESS_NOTIFICATION_POLICY|applyCompositeVolume|volumeProgrammaticUntil|AVVolumePanel\(\{ volumeLevel/) && assert.match(s, /import \{ AVVolumePanel \} from '@kit\.AudioKit'/) && assert.match(s, /AVVolumePanel\(\{\}\)/) && assert.match(s, /if \(this\.panMode !== 'volume'\) \{\s*if \(this\.volumeValue !== e\.getVolume\(\)\)/) && assert.match(s, /this\.volumeValue = next;\s*this\.muted = next <= 0\.001;/) && assert.match(s, /this\.commitGestureVolume\(this\.volumeValue\);/) && assert.match(s, /private commitGestureVolume\(target: number\): void \{[\s\S]*?this\.engine\.setVolume\(clamped\);/) && assert.match(s, /app volume committed=' \+ clamped\.toFixed\(3\) \+ ' systemVolumeUntouched=true/)],
  ['系统音量监视器只读：getVolumeByStream/streamVolumeChange，不包含任何系统音量 setter', 'MrdsApp/entry/src/main/ets/player/PlayerSystemVolumeMonitor.ets',
    (s) => assert.match(s, /getVolumeByStream\(this\.streamUsage\)/) && assert.match(s, /getMaxVolumeByStream\(this\.streamUsage\)/) && assert.match(s, /on\('streamVolumeChange', this\.streamUsage/) && assert.match(s, /off\('streamVolumeChange'/) && assert.doesNotMatch(s, /\.setVolume\(|\.mute\(|setAppVolumePercentage\(/)],
  ['AVPlayer 增益写入保留浮点连续值，不按整数档位取整', 'MrdsApp/entry/src/main/ets/player/PlayerEngine.ets',
    (s) => assert.match(s, /setVolume\(value: number\): void \{[\s\S]*?const next: number = clampNumber\(value, 0, 1\);[\s\S]*?p\.setVolume\(this\.muted \? 0\.0 : this\.volume\);/)],
  ['亮度 HUD/手势起点使用屏幕实际 brightnessPosition；窗口接管后实际读值只展示不回写请求目标', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /display\.getBrightnessInfo\(defaultDisplay\.id\)/) && assert.match(s, /info\.brightnessPosition/) && assert.match(s, /display\.on\('brightnessInfoChange'/) && assert.match(s, /display\.off\('brightnessInfoChange'/) && assert.match(s, /if \(this\.brightnessFollowsSystem\) \{\s*this\.brightnessTarget = observed;\s*\}/) && assert.match(s, /Math\.abs\(observed - this\.brightnessLevel\) >= 0\.0005/) && assert.match(s, /this\.hudPercent = observed \* 100;/) && assert.match(s, /brightness init window=-1 target=/) && assert.match(s, /brightness actual=' \+ observed\.toFixed\(4\) \+ ' windowTarget=/)],
  ['窗口亮度连续调节：节流合并、尾值必达、手势结束 flush、退页等待在途写入并固定 setWindowBrightness(-1) 交还系统', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /win\.setWindowBrightness\(target\)/) && assert.match(s, /windowValue = win\.getWindowProperties\(\)\.brightness/) && assert.match(s, /brightnessPending/) && assert.match(s, /private flushBrightness\(\): void/) && assert.match(s, /requestBrightnessApply\(true\)/) && assert.match(s, /await pendingBrightness\.catch/) && assert.match(s, /await win\.setWindowBrightness\(-1\);/) && !s.includes('setWindowBrightness(this.baselineBrightness)')],
  ['页面挂载即 setWindowKeepScreenOn(true) 常亮；仅退页恢复宿主常亮基线，不再随暂停/结束提前关闭', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /await win\.setWindowKeepScreenOn\(true\);/) && assert.match(s, /keepScreenOn=true mounted/) && assert.match(s, /await win\.setWindowKeepScreenOn\(this\.baselineKeepScreenOn\);/) && !s.includes('applyKeepScreenOn')],
  ['详情页滚动时隐藏续播迷你条，滚动停止后重新显示', 'MrdsApp/entry/src/main/ets/pages/DetailPage.ets',
    (s) => assert.match(s, /@State detailScrolling: boolean = false;/) && assert.match(s, /!this\.detailScrolling/) && assert.match(s, /\.onScrollStart\(\(\) => \{\s*if \(!this\.detailScrolling\) \{\s*this\.detailScrolling = true;/) && assert.match(s, /\.onScrollStop\(\(\) => \{\s*if \(this\.detailScrolling\) \{\s*this\.detailScrolling = false;/)],
  ['我的页选项按压只由受控触摸态着色并在点击动作前清零，不残留 pressed 泛白', 'MrdsApp/entry/src/main/ets/view/MineTab.ets',
    (s) => !s.includes('stateStyles') && assert.match(s, /this\.pressedRow = title;/) && assert.match(s, /TouchType\.Move \|\| event\.type === TouchType\.Up \|\| event\.type === TouchType\.Cancel/) && assert.match(s, /this\.pressedRow === row\.title \? Light\.pressed : 0x00000000/) && assert.match(s, /this\.releaseRowPress\(\);\s*row\.action\(\);/)],
  ['设置页普通/开关/关于选项按压后显式清零，不持续泛白', 'MrdsApp/entry/src/main/ets/pages/SettingsPage.ets',
    (s) => !s.includes('stateStyles') && assert.match(s, /this\.pressedRow === 'plain:' \+ title \? Light\.pressed : 0x00000000/) && assert.match(s, /this\.pressedRow === 'switch:' \+ title \? Light\.pressed : 0x00000000/) && assert.match(s, /this\.pressedRow === 'about' \? Light\.pressed : 0x00000000/) && assert.match(s, /TouchType\.Move \|\| event\.type === TouchType\.Up \|\| event\.type === TouchType\.Cancel/) && assert.match(s, /this\.releaseRowPress\(\);\s*onTap\(\);/) && assert.match(s, /this\.releaseRowPress\(\);\s*Nav\.push\('about'/)],
  ['上下遮罩已收紧为局部轻渐变，不再用大块黑色覆盖画面', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /\.height\(108\)/) && assert.match(s, /\.height\(152\)/) && assert.match(s, /\[0xA6000000, 0\.0\], \[0x3D000000, 0\.55\]/) && assert.match(s, /\[0x47000000, 0\.52\], \[0xA6000000, 1\.0\]/) && !s.includes('.height(170)') && !s.includes('.height(230)')],
  ['中央播放/暂停按钮缩小，HUD 改为单行紧凑胶囊', 'MrdsApp/entry/src/main/ets/view/player/PlayerHud.ets',
    (s) => assert.match(s, /Row\(\{ space: 7 \}\)/) && !s.includes('minWidth: 136') && !s.includes('.width(116)') && assert.match(s, /glyphSize: 18/) && assert.match(s, /\.borderRadius\(C\.pill\)/)],
  ['中央播放/暂停视觉 56vp（热区 72vp）且重播按钮不再是大色块', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /glyphSize: 26,[\s\S]*?\.width\(56\)\s*\.height\(56\)/) && assert.match(s, /\.width\(72\)\s*\.height\(72\)\s*\.accessibilityText\(this\.phase/) && assert.match(s, /glyphSize: 24, glyphColor: C\.onFlame/)],
  ['引擎暴露音量/亮度/错误重试并兼容续播 Store', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /Store\.saveResume\(this\.itemId, ms\)/) && assert.match(s, /setWindowBrightness\(/) && assert.match(s, /this\.engine\.retry\(\)/)],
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
    const target = new URL(`../${file}`, import.meta.url);
    assert.ok(fs.existsSync(target), `缺少文件 ${file}`);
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
