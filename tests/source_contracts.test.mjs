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
  ['华为视频式系统音量增量步进：累计距离跨完整步长才变档，边界外溢不累积，hidden AVVolumePanel 写入系统档位且 updateUi=true 时隐藏自定义 HUD', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => !fs.existsSync(new URL('../MrdsApp/entry/src/main/ets/player/PlayerSystemVolume.ets', import.meta.url)) && assert.doesNotMatch(s, /AudioManager\.setVolume|AudioVolumeType\.MEDIA|ACCESS_NOTIFICATION_POLICY|commitGestureVolume|app volume committed|this\.engine\.setVolume\(/) && assert.match(s, /import \{ AVVolumePanel \} from '@kit\.AudioKit'/) && assert.match(s, /AVVolumePanel\(\{\s*volumeLevel: this\.systemVolumeLevel,\s*volumeParameter: \{ position: \{ x: -1, y: -1 \} \}\s*\}\)\s*\.height\(1\)/) && assert.match(s, /VOLUME_STEP_FALLBACK_VP: number = 60/) && assert.match(s, /VOLUME_STEP_MIN_VP: number = 20/) && assert.match(s, /this\.volumeStepLength = Math\.max\(VOLUME_STEP_MIN_VP, this\.viewHeight \/ levelCount\);/) && assert.match(s, /this\.appliedVolumeSteps = 0;/) && assert.match(s, /const rawSteps: number = Math\.trunc\(\(-dy\) \/ this\.volumeStepLength\);/) && assert.match(s, /const delta: number = rawSteps - this\.appliedVolumeSteps;/) && assert.match(s, /this\.appliedVolumeSteps = rawSteps;/) && assert.match(s, /const nextLevel: number = clampNumber\(this\.systemVolumeLevel \+ delta,\s*this\.systemVolumeMin, this\.systemVolumeMax\);/) && assert.match(s, /this\.systemVolumeLevel = nextLevel;/) && assert.match(s, /volume rawSteps=' \+ rawSteps\.toString\(\) \+ ' delta=' \+ delta\.toString\(\)/) && assert.match(s, /if \(updateUi && !this\.disposed\) \{\s*\/\/[^\n]*\n\s*if \(this\.hudVisible && this\.hudKind === 'volume'\) \{\s*this\.clearHudTimer\(\);\s*this\.hudVisible = false;/) && assert.match(s, /system volume gesture level=' \+ this\.systemVolumeLevel\.toString\(\)/)],
  ['播控音量/静音按钮经 AVVolumePanel 真实切换系统静音，恢复时回到上次可听档位', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /private lastAudibleSystemLevel: number = -1;/) && assert.match(s, /private toggleSystemMute\(\): void \{/) && assert.match(s, /this\.lastAudibleSystemLevel = this\.systemVolumeLevel;\s*target = minLevel;/) && assert.match(s, /target = this\.lastAudibleSystemLevel > minLevel \? this\.lastAudibleSystemLevel :/) && assert.match(s, /this\.systemVolumeLevel = target;\s*this\.systemVolumeMuted = target <= minLevel;/) && assert.match(s, /this\.accessibilityText\(this\.systemVolumeMuted \? '取消静音' : '静音'\)[\s\S]*?this\.toggleSystemMute\(\);/)],
  ['长按倍速手势：LongPressGesture 500ms触发临时2.0×，正常抬手与onActionCancel都恢复并隐藏HUD', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /LongPressGesture\(\{ fingers: 1, repeat: true, duration: 500 \}\)/) && assert.match(s, /this\.beginTemporarySpeedBoost\(\);/) && assert.match(s, /\.onActionEnd\(\(\): void => \{\s*this\.endTemporarySpeedBoost\(\);/) && assert.match(s, /\.onActionCancel\(\(\): void => \{[\s\S]*?this\.endTemporarySpeedBoost\(\);/) && assert.match(s, /private beginTemporarySpeedBoost\(\): void \{[\s\S]*?PLAYER_SPEED_OPTIONS\[i\]\.label === '2\.0×'[\s\S]*?this\.engine\.setTemporarySpeedByIndex\(boostIndex\)/) && assert.match(s, /this\.showHud\('speed', '2\.0×', '长按倍速中', 0, 3600000\);/) && assert.match(s, /private endTemporarySpeedBoost\(\): void \{[\s\S]*?this\.engine\?\.restoreUserSpeed\(\);/) && assert.match(s, /this\.temporaryBoostActive && \(nextPhase !== PlayerPhase\.PLAYING \|\| this\.isBuffering \|\| this\.ended\)/) && assert.match(s, /this\.endTemporarySpeedBoost\(\);\s*this\.disposed = true;/)],
  ['AVPlayer临时倍速通过setSpeed枚举并监听speedDone确认；恢复用户原选speedIndex而非固定1.0×', 'MrdsApp/entry/src/main/ets/player/PlayerEngine.ets',
    (s) => assert.match(s, /p\.on\('speedDone', \(speed: number\) =>/) && assert.match(s, /p\.off\('speedDone'\);/) && assert.match(s, /setTemporarySpeedByIndex\(index: number\): boolean \{[\s\S]*?p\.setSpeed\(option\.speed\);[\s\S]*?temporarySpeed request=' \+ option\.label \+ ' userSpeed=' \+ PLAYER_SPEED_OPTIONS\[this\.speedIndex\]\.label/) && assert.match(s, /restoreUserSpeed\(\): void \{[\s\S]*?this\.temporarySpeedActive = false;[\s\S]*?const label: string = PLAYER_SPEED_OPTIONS\[this\.speedIndex\]\.label;[\s\S]*?this\.applyStoredSpeed\(p\);/) && assert.match(s, /speedDone value=' \+ speed\.toString\(\) \+ ' label=' \+ label/)],
  ['系统音量监视器只读：getVolumeByStream/streamVolumeChange，不包含任何系统音量 setter', 'MrdsApp/entry/src/main/ets/player/PlayerSystemVolumeMonitor.ets',
    (s) => assert.match(s, /getVolumeByStream\(this\.streamUsage\)/) && assert.match(s, /getMaxVolumeByStream\(this\.streamUsage\)/) && assert.match(s, /on\('streamVolumeChange', this\.streamUsage/) && assert.match(s, /off\('streamVolumeChange'/) && assert.doesNotMatch(s, /\.setVolume\(|\.mute\(|setAppVolumePercentage\(/)],
  ['AVPlayer 增益写入保留浮点连续值，不按整数档位取整', 'MrdsApp/entry/src/main/ets/player/PlayerEngine.ets',
    (s) => assert.match(s, /setVolume\(value: number\): void \{[\s\S]*?const next: number = clampNumber\(value, 0, 1\);[\s\S]*?p\.setVolume\(this\.muted \? 0\.0 : this\.volume\);/)],
  ['华为视频式亮度口径：HUD 显示窗口亮度值并缓存，进入恢复上次亮度，首次跟随系统显示值', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.doesNotMatch(s, /registerDisplayBrightnessListener|brightnessInfoChange|brightness actual=/) && assert.match(s, /AppStorage\.get<number>\('videoBrightness'\)/) && assert.match(s, /await win\.setWindowBrightness\(this\.brightnessTarget\);/) && assert.match(s, /brightness restored cached=' \+ this\.brightnessTarget\.toFixed\(4\)/) && assert.match(s, /this\.brightnessLevel = this\.brightnessTarget;[\s\S]*?console\.info\('\[MrdsPlayerUi\] brightness init from system display=' \+ this\.brightnessTarget\.toFixed\(4\)\)/) && assert.match(s, /AppStorage\.setOrCreate<number>\('videoBrightness', this\.brightnessLevel\);/) && assert.match(s, /this\.showHud\('brightness', '', '屏幕亮度', this\.brightnessLevel \* 100, HUD_HIDE_MS\);/) && assert.match(s, /private applyBrightness\(level: number\): void \{\s*this\.brightnessTarget = clampNumber\(level, 0\.01, 1\);\s*this\.brightnessLevel = this\.brightnessTarget;/)],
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
  ['播控无黑色渐变蒙层，底栏紧凑：移除 linearGradient、安全底距6vp、底栏定位预留84vp、进度行40vp操作行42vp', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => !s.includes('.linearGradient(') && !s.includes('0x8C000000') && !s.includes('0x80000000, 1.0') && assert.match(s, /return \(ctx !== null \? ctx\.px2vp\(this\.bottomAvoid\) : 0\) \+ 6;/) && assert.match(s, /this\.viewHeight - \(84 \+ this\.safeBottom\(\)\)/) && assert.match(s, /\.height\(42\)\s*\.padding\(\{ left: 7, right: 7 \}\)/)],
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
