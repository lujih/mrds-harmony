// 源码契约守卫：Node 环境无法直接执行 ArkTS，这些用例锁定自研播放器的关键架构不变量。
// 它们不替代真机/ArkTS 测试，但能防止已确认缺陷被回退成旧实现。
import assert from 'node:assert/strict';
import fs from 'node:fs';

// 断言成功后返回 true，确保 && 链中的后续契约全部执行；Runner 同时校验回调不得返回 false。
for (const name of ['match', 'doesNotMatch', 'ok', 'equal', 'strictEqual', 'deepEqual', 'notEqual']) {
  const original = assert[name].bind(assert);
  assert[name] = (...args) => {
    original(...args);
    return true;
  };
}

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
    (s) => ['const DOUBLE_TAP_SEEK_MS: number = 10000', "panMode = 'brightness'", "panMode = 'volume'", "this.panMode = 'seek'", 'const AUTO_HIDE_MS: number = 3500', 'toggleLock()'].every((part) => s.includes(part))],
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
    (s) => assert.match(s, /private lastAudibleSystemLevel: number = -1;/) && assert.match(s, /private toggleSystemMute\(\): void \{/) && assert.match(s, /this\.lastAudibleSystemLevel = this\.systemVolumeLevel;\s*target = minLevel;/) && assert.match(s, /target = this\.lastAudibleSystemLevel > minLevel \? this\.lastAudibleSystemLevel :/) && assert.match(s, /this\.systemVolumeLevel = target;\s*this\.systemVolumeMuted = target <= minLevel;/) && assert.match(s, /\.accessibilityText\(this\.systemVolumeMuted \? '取消静音' : '静音'\)[\s\S]*?this\.toggleSystemMute\(\);/)],
  ['长按倍速手势：LongPressGesture 500ms触发临时2.0×，正常抬手与onActionCancel都恢复并隐藏HUD', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /LongPressGesture\(\{ fingers: 1, repeat: true, duration: 500 \}\)/) && assert.match(s, /this\.beginTemporarySpeedBoost\(\);/) && assert.match(s, /\.onActionEnd\(\(\): void => \{\s*this\.endTemporarySpeedBoost\(\);/) && assert.match(s, /\.onActionCancel\(\(\): void => \{[\s\S]*?this\.endTemporarySpeedBoost\(\);/) && assert.match(s, /private beginTemporarySpeedBoost\(\): void \{[\s\S]*?PLAYER_SPEED_OPTIONS\[i\]\.label === '2\.0×'[\s\S]*?this\.engine\.setTemporarySpeedByIndex\(boostIndex\)/) && assert.match(s, /this\.showHud\('speed', '2\.0×', '长按倍速中', 0, 3600000\);/) && assert.match(s, /private endTemporarySpeedBoost\(\): void \{[\s\S]*?this\.engine\?\.restoreUserSpeed\(\);/) && assert.match(s, /this\.temporaryBoostActive && \(nextPhase !== PlayerPhase\.PLAYING \|\| this\.isBuffering \|\| this\.ended\)/) && assert.match(s, /aboutToDisappear\(\): void \{[\s\S]*?this\.disposed = true;/) && assert.doesNotMatch(s, /aboutToDisappear\(\): void \{[\s\S]*?this\.endTemporarySpeedBoost\(\);[\s\S]*?this\.disposed = true;/)],
  ['AVPlayer临时倍速通过setSpeed枚举并监听speedDone确认；恢复用户原选speedIndex而非固定1.0×', 'MrdsApp/entry/src/main/ets/player/PlayerEngine.ets',
    (s) => assert.match(s, /p\.on\('speedDone', \(speed: number\) =>/) && assert.match(s, /p\.off\('speedDone'\);/) && assert.match(s, /setTemporarySpeedByIndex\(index: number\): boolean \{[\s\S]*?p\.setSpeed\(option\.speed\);[\s\S]*?temporarySpeed request=' \+ option\.label \+ ' userSpeed=' \+ PLAYER_SPEED_OPTIONS\[this\.speedIndex\]\.label/) && assert.match(s, /restoreUserSpeed\(\): void \{[\s\S]*?this\.temporarySpeedActive = false;[\s\S]*?const label: string = PLAYER_SPEED_OPTIONS\[this\.speedIndex\]\.label;[\s\S]*?this\.applyStoredSpeed\(p\);/) && assert.match(s, /speedDone value=' \+ speed\.toString\(\) \+ ' label=' \+ label/)],
  ['沉浸光感应用级启用+能力分级：entry metadata enable，MaterialPolicy 仅支持时创建 uiMaterial.Toggle 材质并记录全局等级', 'MrdsApp/entry/src/main/module.json5',
    (s) => assert.match(s, /"type"\s*:\s*"entry"/) && assert.match(s, /"name"\s*:\s*"ohos\.arkui\.UIMaterial\.state"/) && assert.match(s, /"value"\s*:\s*"enable"/)],
  ['沉浸光感能力策略与设置页 Toggle 适配：支持设备 systemMaterial，不支持保留自定义品牌色开关；不在视频/GlassPanel上重复叠材质', 'MrdsApp/entry/src/main/ets/view/SettingsSwitchPill.ets',
    (s) => assert.match(s, /MaterialPolicy\.toggleMaterial\(\)/) && assert.match(s, /Toggle\(\{ type: ToggleType\.Switch, isOn: this\.isOn \}\)\s*\.systemMaterial\(this\.toggleMaterialObj\)\s*\.selectedColor\(C\.flame\)/) && assert.match(s, /\.hitTestBehavior\(HitTestMode\.None\)/) && fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/common/MaterialPolicy.ets', import.meta.url), 'utf8').includes('uiMaterial.isImmersiveMaterialSupported()') && fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/common/MaterialPolicy.ets', import.meta.url), 'utf8').includes('new uiMaterial.Material()') && assert.match(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/Index.ets', import.meta.url), 'utf8'), /MaterialPolicy\.logStatus\(\)/) && fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/SettingsPage.ets', import.meta.url), 'utf8').includes('SettingsSwitchPill')],
  ['离线下载中心：API26 AVDownloaderManager、默认仅WiFi、单任务串行队列、事件+轮询、持久复制、暂停/恢复/重试/删除、无对外导出', 'MrdsApp/entry/src/main/ets/service/VideoDownloadService.ets',
    (s) => assert.match(s, /static readonly MAX_TASKS: number = 20/) && assert.match(s, /private static wifiOnly: boolean = true/) && assert.match(s, /mgr\.allowsCellularAccess\(!VideoDownloadService\.wifiOnly\)/) && assert.match(s, /mgr\.onProgressChange\(progressHandler\)/) && assert.match(s, /mgr\.onStatusChange\(statusHandler\)/) && assert.match(s, /mgr\.offProgressChange\(progressCallback\)/) && assert.match(s, /mgr\.offStatusChange\(statusCallback\)/) && assert.match(s, /private static pump\(\): void \{[\s\S]*?if \(running > 0 \|\| next === null\)/) && assert.match(s, /mgr\.pauseDownloadTask\(t\.taskId\)/) && assert.match(s, /mgr\.resumeDownloadTask\(t\.taskId\)/) && assert.match(s, /static retry\(itemId: string, freshUrl: string = '', videoIndex: number = 0\): boolean/) && assert.match(s, /await fs\.rename\(staging, target\)/) && assert.match(s, /mgr\.removeDownloadTask\(taskId\)/) && assert.match(s, /deviceInfo\.sdkApiVersion >= 26/) && !s.includes('static exportVideo(') && !s.includes('mergedPath(') && !s.includes('captureKey(')],
  ['下载产品入口：详情页状态感知操作、应用内离线播放、设置页WiFi开关/列表/暂停恢复清理；VideoDownload启用且无导出按钮', 'MrdsApp/entry/src/main/ets/pages/SettingsPage.ets',
    (s) => assert.match(s, /private downloadSub\(\): string/) && assert.match(s, /this\.plainRow\('离线视频管理'/) && assert.match(s, /Nav\.push\('offline-video'/) && assert.match(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/OfflineVideoPage.ets', import.meta.url), 'utf8'), /this\.switchRow\('仅 Wi-Fi 下载'/) && assert.match(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/OfflineVideoPage.ets', import.meta.url), 'utf8'), /private async onTaskAction\(task: VideoDownload\): Promise<void>/) && assert.match(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/OfflineVideoPage.ets', import.meta.url), 'utf8'), /this\.taskRow\(task\)/) && assert.match(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/OfflineVideoPage.ets', import.meta.url), 'utf8'), /VideoDownloadService\.clearCompleted\(\)/) && fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/common/SiteConfig.ets', import.meta.url), 'utf8').includes('DOWNLOAD_ENABLED: boolean = true') && fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/DetailPage.ets', import.meta.url), 'utf8').includes('VideoDownloadService.statusLabel(task)') && !fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/DetailPage.ets', import.meta.url), 'utf8').includes('exportVideo')],
  ['离线视频播放：本地 m3u8 由回环服务提供分片与缓存密钥，目录媒体源保留为兼容分支，旧设备明确回退', 'MrdsApp/entry/src/main/ets/player/PlayerEngine.ets',
    (s) => assert.match(s, /new LocalMediaServer\(\)/) && assert.match(s, /await server\.start\(this\.videoDir\)/) && assert.match(s, /p\.url = this\.url;/) && assert.match(s, /media\.createMediaSourceWithDirectory\(this\.videoDir\)/) && assert.match(s, /deviceInfo\.sdkApiVersion < 26/) && fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/DetailPage.ets', import.meta.url), 'utf8').includes('const playlist: string = await VideoDownloadService.playlistOfAsync(this.itemId, this.activeVideo)') && fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/DetailPage.ets', import.meta.url), 'utf8').includes('params.videoDir = videoDir') && fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/PlayerPage.ets', import.meta.url), 'utf8').includes('this.engine.start(this.url, this.startMs, this.videoDir)') && fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/service/VideoDownloadService.ets', import.meta.url), 'utf8').includes('private static async cacheKey(dir: string)')],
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
    (s) => !s.includes('.stateStyles(') && assert.match(s, /this\.pressedRow = title;/) && assert.match(s, /TouchType\.Move \|\| event\.type === TouchType\.Up \|\| event\.type === TouchType\.Cancel/) && assert.match(s, /this\.pressedRow === row\.title \? Light\.pressed : 0x00000000/) && assert.match(s, /this\.releaseRowPress\(\);[\s\S]*?row\.action\(\);/)],
  ['设置页普通/开关选项按压后显式清零，不持续泛白', 'MrdsApp/entry/src/main/ets/pages/SettingsPage.ets',
    (s) => !s.includes('stateStyles') && assert.match(s, /this\.pressedRow === 'plain:' \+ title \? Light\.pressed : 0x00000000/) && assert.match(s, /this\.pressedRow === 'switch:' \+ title \? Light\.pressed : 0x00000000/) && assert.match(s, /TouchType\.Move \|\| event\.type === TouchType\.Up \|\| event\.type === TouchType\.Cancel/) && assert.match(s, /this\.releaseRowPress\(\);\s*onTap\(\);/)],
  ['播控无黑色渐变蒙层，底栏为 48vp 命中区：安全底距6vp、底栏定位预留98vp、进度条具备可读语义与快进快退按钮', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => !s.includes('.linearGradient(') && !s.includes('0x8C000000') && !s.includes('0x80000000, 1.0') && assert.match(s, /return \(ctx !== null \? ctx\.px2vp\(this\.bottomAvoid\) : 0\) \+ 6;/) && assert.match(s, /this\.viewHeight - \(98 \+ this\.safeBottom\(\)\)/) && assert.match(s, /constraintSize\(\{ minHeight: 48 \}\)/) && assert.match(s, /accessibilityRole\(AccessibilityRoleType\.PROGRESS\)/) && assert.match(s, /private skipBy\(deltaMs: number\): void/)],
  ['中央播放/暂停按钮缩小，HUD 改为单行紧凑胶囊', 'MrdsApp/entry/src/main/ets/view/player/PlayerHud.ets',
    (s) => assert.match(s, /Row\(\{ space: 7 \}\)/) && !s.includes('minWidth: 136') && !s.includes('.width(116)') && assert.match(s, /glyphSize: 18/) && assert.match(s, /\.borderRadius\(C\.pill\)/)],
  ['中央播放/暂停视觉 56vp（热区 72vp）且重播按钮不再是大色块', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /glyphSize: 26,[\s\S]*?\.width\(56\)\s*\.height\(56\)/) && assert.match(s, /\.width\(72\)\s*\.height\(72\)\s*\.accessibilityRole\(AccessibilityRoleType\.BUTTON\)\s*\.accessibilityText\(this\.phase/) && assert.match(s, /glyphSize: 24, glyphColor: C\.onFlame/)],
  ['引擎暴露音量/亮度/错误重试并兼容续播 Store', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /Store\.saveResume\(this\.resumeId, ms\)/) && assert.match(s, /setWindowBrightness\(/) && assert.match(s, /this\.engine\.retry\(\)/)],
  ['正文段落保留内链分段，点击时站内详情压栈、站外走浏览器', 'MrdsApp/entry/src/main/ets/service/SiteService.ets',
    (s) => assert.match(s, /private static segmentsOf\(html: string, base: string\): ContentSegment\[\]/) && assert.match(s, /blocks\.push\(\{ kind: 'text', text: r\.text, src: '', segments: SiteService\.segmentsOf\(r\.html, base\) \}\)/) && assert.match(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/view/DetailBody.ets', import.meta.url), 'utf8'), /Span\(seg\.text\)[\s\S]*?this\.onLink\(seg\.href\)/) && assert.match(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/DetailPage.ets', import.meta.url), 'utf8'), /private openContentLink\(href: string\): void \{[\s\S]*?href\.indexOf\('\/archives\/'\) >= 0[\s\S]*?Nav\.push\('detail', params\);/)],
  ['多视频离线缓存按内容 id + 视频序号隔离，目录名与断点键均区分视频', 'MrdsApp/entry/src/main/ets/service/VideoDownloadService.ets',
    (s) => assert.match(s, /videoIndex: number = 0;/) && assert.match(s, /static taskOf\(itemId: string, videoIndex: number = 0\): VideoDownload \| null/) && assert.match(s, /static async enqueue\(itemId: string, url: string, title: string, videoIndex: number = 0,[\s\S]*?videoTotal: number = 1\)/) && assert.match(s, /private static dirNameOf\(t: VideoDownload\): string \{[\s\S]*?t\.videoIndex > 0 \? base \+ '-v'/) && assert.match(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/DetailPage.ets', import.meta.url), 'utf8'), /VideoDownloadService\.enqueue\(this\.itemId, url, this\.detail\.title\.length > 0 \? this\.detail\.title : this\.fallbackTitle,\s*this\.activeVideo,/) && assert.match(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/OfflineVideoPage.ets', import.meta.url), 'utf8'), /detail\.videoUrls\[task\.videoIndex\]/ )],
  ['HttpClient 处理 CloudFront 403 JS 挑战：本机求 SHA-256 nonce，mdv Cookie 按域缓存并重试', 'MrdsApp/entry/src/main/ets/net/HttpClient.ets',
    (s) => assert.match(s, /private static isChallenge\(html: string\): boolean/) && assert.match(s, /if \(HttpClient\.isChallenge\(body\)\) \{[\s\S]*?solveChallenge\(body, current\)[\s\S]*?continue;/) && assert.match(s, /private static cookieFor\(url: string\): string/) && assert.match(s, /header\['Cookie'\] = cookie;/) && assert.match(s, /cryptoFramework\.createMd\('SHA256'\)/) && assert.match(s, /for \(let n = 0; n < HttpClient\.CHALLENGE_MAX_NONCE; n\+\+\) \{[\s\S]*?const md: cryptoFramework\.Md = cryptoFramework\.createMd\('SHA256'\);[\s\S]*?md\.updateSync\(input\);[\s\S]*?md\.digestSync\(\);/) && assert.match(s, /HttpClient\.putCookie\(url, n\);/)],
  ['Store 使用串行写队列并发布 storeReady', 'MrdsApp/entry/src/main/ets/service/Store.ets',
    (s) => assert.match(s, /writeQueue/) && assert.match(s, /storeReady/)],
  ['NetImage 监听 src 变化并实现复用回调', 'MrdsApp/entry/src/main/ets/view/NetImage.ets',
    (s) => assert.match(s, /@Watch\('onSrcChanged'\)\s+src/) && assert.match(s, /aboutToReuse\(/) && assert.match(s, /aboutToRecycle\(/)] ,
  ['播放设置面板使用系统 bindSheet：透明遮罩、竖屏自适应底部、横屏侧边半模态且不压暗画面', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => assert.match(s, /\.bindSheet\(\$\$this\.panelOpen, this\.playerSettingsSheet\(\), \{/) && assert.match(s, /preferType: this\.settingsAsSide\(\) \? SheetType\.SIDE : SheetType\.BOTTOM/) && assert.match(s, /height: this\.settingsAsSide\(\) \? SheetSize\.LARGE : SheetSize\.FIT_CONTENT/) && assert.match(s, /width: this\.settingsAsSide\(\) \? 300 : '100%'/) && assert.match(s, /maskColor: Color\.Transparent/) && assert.match(s, /enableOutsideInteractive: false/) && assert.match(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/view/player/PlayerSettingsSheet.ets', import.meta.url), 'utf8'), /@Prop compact: boolean = false;/) && !s.includes('if (this.panelOpen) {\n          PlayerSettingsSheet({')],
  ['续播迷你条使用非对称 TransitionEffect：进场淡入上移、收起/关闭下滑淡出', 'MrdsApp/entry/src/main/ets/pages/DetailPage.ets',
    (s) => assert.match(s, /private miniBarTransition: TransitionEffect = TransitionEffect\.asymmetric\(/) && assert.match(s, /TransitionEffect\.OPACITY\.animation\(\{ duration: Motion\.duration\(C\.durEnter\), curve: Curve\.EaseOut \}\)[\s\S]*?TransitionEffect\.translate\(\{ y: 24 \}\)/) && assert.match(s, /TransitionEffect\.OPACITY\.animation\(\{ duration: Motion\.duration\(C\.durExit\), curve: Curve\.EaseIn \}\)[\s\S]*?TransitionEffect\.translate\(\{ y: 18 \}\)/) && assert.match(s, /\.hitTestBehavior\(HitTestMode\.Transparent\)\s*\.transition\(this\.miniBarTransition\)/)],
  ['页面规则 v8 与线路配置解耦：线路种子与校验归 RouteConfig，ParserConfig 仅保留列表/详情/搜索选择器', 'MrdsApp/entry/src/main/ets/net/HttpClient.ets',
    (s) => {
      const p = JSON.parse(fs.readFileSync(new URL('../parser.json', import.meta.url), 'utf8'));
      assert.equal(p.version, 8);
      assert.equal(p.updatedAt, '2026-12-29');
      assert.equal(p.routes, undefined);
      const parser = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/service/ParserConfig.ets', import.meta.url), 'utf8');
      const routeConfig = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/service/RouteConfig.ets', import.meta.url), 'utf8');
      const resolver = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/service/DomainResolver.ets', import.meta.url), 'utf8');
      const site = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/common/SiteConfig.ets', import.meta.url), 'utf8');
      assert.match(parser, /version: 8,[\s\S]*?updatedAt: '2026-12-29'/);
      assert.doesNotMatch(parser, /RoutesRules|routes:\s*RoutesRules|static isValidRoutes|checkRoutes|checkHttpsUrl/);
      assert.doesNotMatch(parser, /homeway:|canonical:|suffixes:/);
      assert.match(routeConfig, /export interface RoutePool[\s\S]*?role: string;[\s\S]*?entry: string;[\s\S]*?targets: string\[\];/);
      assert.match(routeConfig, /schema:\s*2,[\s\S]*?sequence:\s*0,[\s\S]*?refreshAfterSec:\s*600/);
      assert.match(routeConfig, /private static isValidRoutePools\(routes: RoutePool\[\]\): boolean/);
      assert.match(routeConfig, /private static checkHttpsUrl\(raw: string\): boolean/);
      assert.match(resolver, /private static async probeTimed\(origin: string, guard: \(\) => boolean\): Promise<TimedCandidate \| null>/);
      assert.match(resolver, /verified\.sort\(\(a: TimedCandidate, b: TimedCandidate\): number => a\.latencyMs - b\.latencyMs\)/);
      assert.match(resolver, /private static async emergencyResolve\(guard: \(\) => boolean\): Promise<EmergencyResult>/);
      assert.match(resolver, /HOME_WAY: string = 'https:\/\/army\.rdsfxgry\.cc\/ybml\.html'/);
      assert.match(site, /DOMESTIC_LINE: string = 'https:\/\/mrds116\.com'/);
      return assert.match(s, /CHALLENGE_MAX_RETRIES: number = 3;/) && assert.match(s, /challengeRetries >= HttpClient\.CHALLENGE_MAX_RETRIES/);
    }],
  ['设置页同步线路后刷新当前线路快照：activeBase 为静态值，currentBase 必须用 @State 驱动重绘', 'MrdsApp/entry/src/main/ets/pages/SettingsPage.ets',
    (s) => assert.match(s, /@State currentBase: string = Store\.DEFAULT_BASE;/) &&
      assert.match(s, /private displayBase\(\): string \{\s*return this\.currentBase;/) &&
      assert.match(s, /private refreshRouteStatus\(\): void \{\s*const active: string = SiteService\.activeBaseUrl\(\);\s*const custom: string = Store\.customLine\(\);\s*const customOrigin: string = custom\.length > 0 \? HttpClient\.originOf\(custom\) : '';/) &&
      assert.match(s, /this\.currentBase = customOrigin\.length > 0 \? customOrigin : custom;/) &&
      assert.match(s, /await Store\.applyResolvedRoute\(picked, Store\.customLine\(\)\.length > 0\);[\s\S]*?SiteService\.resetActive\(\);[\s\S]*?this\.refreshRouteStatus\(\);/) &&
      assert.match(s, /finally \{\s*this\.discovering = false;/)],
  ['设置页后台隐私保护总开关：默认开启、Store 持久化，关闭后 PAUSED/HIDDEN 不启用遮罩或系统隐私模式', 'MrdsApp/entry/src/main/ets/service/Store.ets',
    (s) => {
      const settings = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/SettingsPage.ets', import.meta.url), 'utf8');
      const ability = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/entryability/EntryAbility.ets', import.meta.url), 'utf8');
      return assert.match(s, /getSync\('privacyProtectEnabled', true\)/) &&
        assert.match(s, /AppStorage\.setOrCreate<boolean>\('privacyProtectEnabled', privacyProtect\);/) &&
        assert.match(s, /static privacyProtectEnabled\(\): boolean \{[\s\S]*?AppStorage\.get<boolean>\('privacyProtectEnabled'\) \?\? true;/) &&
        assert.match(s, /static async setPrivacyProtect\(on: boolean\): Promise<void> \{[\s\S]*?await Store\.persistValue\('privacyProtectEnabled', on\);[\s\S]*?AppStorage\.setOrCreate<boolean>\('privacyProtectEnabled', on\);/) &&
        assert.match(settings, /@StorageProp\('privacyProtectEnabled'\) privacyProtectEnabled: boolean = true;/) &&
        assert.match(settings, /this\.switchRow\('后台隐私保护',[\s\S]*?Store\.setPrivacyProtect\(!this\.privacyProtectEnabled\);/) &&
        assert.match(ability, /PAUSED\)[\s\S]*?!Store\.privacyProtectEnabled\(\)[\s\S]*?skip paused mask/) &&
        assert.match(ability, /HIDDEN\)[\s\S]*?!Store\.privacyProtectEnabled\(\)[\s\S]*?skip hidden mask/);
    }],
  ['体验修正与职责拆分：关于页/设置页只读「页面解析规则」、不假同步、列表顺序统一、首页无硬编码分类、设置页四组', 'MrdsApp/entry/src/main/ets/pages/AboutPage.ets',
    (s) => {
      const list = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/ListPage.ets', import.meta.url), 'utf8');
      const settings = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/SettingsPage.ets', import.meta.url), 'utf8');
      const home = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/view/HomeTab.ets', import.meta.url), 'utf8');
      return !s.includes('stateStyles') &&
        assert.match(s, /@State pressedRow: string = '';/) &&
        assert.match(s, /private trackRowPress\(key: string, event: TouchEvent\): void/) &&
        assert.match(s, /private releaseRowPress\(\): void/) &&
        assert.ok(list.indexOf("label: '收藏'") > 0 && list.indexOf("label: '收藏'") < list.indexOf("label: '稍后再看'") && list.indexOf("label: '稍后再看'") < list.indexOf("label: '历史'")) &&
        !settings.includes('更新解析规则') && !settings.includes('refreshParser') &&
        assert.match(settings, /groupLabel\('数据与维护', '本机记录、页面规则与诊断'/) &&
        assert.match(settings, /this\.infoRow\('页面解析规则',[\s\S]*?列表 \/ 详情 \/ 搜索 · 内置 v[\s\S]*?随应用版本更新/) &&
        !settings.includes("infoRow('解析规则'") &&
        assert.match(s, /private pageRuleText\(\): string/) &&
        assert.match(s, /this\.factCell\(this\.pageRuleText\(\), '页面规则'\)/) &&
        (settings.match(/this\.groupLabel\(/g) || []).length === 4 &&
        assert.match(settings, /groupLabel\('网络与线路'/) && assert.match(settings, /groupLabel\('播放与隐私'/) &&
        assert.match(settings, /groupLabel\('离线与存储'/) && assert.match(settings, /groupLabel\('数据与维护'/) &&
        !home.includes('HomeChip') && !home.includes('CATEGORIES.slice') && !home.includes('chipScroller') &&
        assert.match(home, /FeedList\(\{\s*mode: 'home',\s*slug: '',\s*bottomInset: this\.wideLayout \? Layout\.railBottomClearance : Light\.tabFloatClearance\s*\}\)/);
    }],
  ['诊断底座：200 条事件环形缓冲、评论/播放失败持久化、首内容耗时、诊断页路由与埋点接入', 'MrdsApp/entry/src/main/ets/service/Diag.ets',
    (s) => {
      const player = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/player/PlayerEngine.ets', import.meta.url), 'utf8');
      const http = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/net/HttpClient.ets', import.meta.url), 'utf8');
      const feed = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/view/FeedList.ets', import.meta.url), 'utf8');
      const ability = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/entryability/EntryAbility.ets', import.meta.url), 'utf8');
      const settings = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/SettingsPage.ets', import.meta.url), 'utf8');
      const routes = fs.readFileSync(new URL('../MrdsApp/entry/src/main/resources/base/profile/router_map.json', import.meta.url), 'utf8');
      assert.ok(fs.existsSync(new URL('../MrdsApp/entry/src/main/ets/pages/DiagPage.ets', import.meta.url)));
      return assert.match(s, /MAX_EVENTS: number = 200;/) &&
        assert.match(s, /static record\(kind: string, stage: string, ok: boolean/) &&
        assert.match(s, /static eventList\(\): DiagEvent\[\]/) &&
        assert.match(s, /getSync\('commentFail', 0\)/) && assert.match(s, /put\('commentFail', Diag\.commentFailCount\)/) &&
        assert.match(s, /getSync\('firstContent', 0\)/) && assert.match(s, /put\('firstContent', Diag\.firstContentMs\)/) &&
        assert.match(s, /put\('events', JSON\.stringify\(Diag\.events\)\)/) &&
        assert.match(player, /Diag\.playerError\('playback error code=/) &&
        assert.match(http, /Diag\.netStage\('request', true,/) && assert.match(http, /Diag\.netStage\('challenge', true,/) &&
        assert.match(feed, /Diag\.firstContentReady\(\);/) &&
        assert.match(ability, /Diag\.markLaunchStart\(\);/) &&
        assert.match(settings, /Nav\.push\('diag', new Object\(\)\);/) &&
        assert.match(routes, /"name": "diag"/) && assert.match(routes, /DiagBuilder/);
    }],
  ['M0 性能样本：Feed 取数/解析、图片命中与分段耗时、播放准备/首播/缓冲、首内容按进程记录', 'MrdsApp/entry/src/main/ets/service/Diag.ets',
    (s) => {
      const feed = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/service/FeedService.ets', import.meta.url), 'utf8');
      const image = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/service/ImageLoader.ets', import.meta.url), 'utf8');
      const player = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/player/PlayerEngine.ets', import.meta.url), 'utf8');
      return assert.match(s, /class DiagPerfStat/) &&
        assert.match(s, /perfStats: DiagPerfStat\[\] = \[\]/) &&
        assert.match(s, /getSync\('perfStats', '\[\]'\)/) && assert.match(s, /put\('perfStats', JSON\.stringify\(Diag\.perfStats\)\)/) &&
        assert.match(s, /static feedLoad\(kind: string, page: number, ok: boolean, fetchMs: number, parseMs: number/) &&
        assert.match(s, /static imageLoadDone\(ok: boolean, durationMs: number\)/) &&
        assert.match(s, /static playerPrepared\(sourceKind: string, durationMs: number\)/) &&
        assert.match(s, /static playerFirstPlay\(sourceKind: string, durationMs: number\)/) &&
        assert.match(s, /static playerBufferEnd\(sourceKind: string, durationMs: number\)/) &&
        assert.match(s, /if \(Diag\.contentMeasured\)/) && assert.match(s, /Diag\.contentMeasured = true;/) &&
        assert.match(s, /性能样本（累计，清空诊断可重置）/) &&
        assert.match(feed, /return FeedService\.loadPage\(path, page, 'home'\);/) &&
        assert.match(feed, /Diag\.feedLoad\(kind, page, true, fetchMs, parseMs, result\.items\.length, false\);/) &&
        assert.match(feed, /Diag\.feedLoad\(kind, page, false, fetchMs, parseMs, 0, false\);/) &&
        assert.match(image, /private static activeDownloads: Map<string, number>/) &&
        assert.match(image, /Diag\.imageMemHit\(\);/) && assert.match(image, /Diag\.imageInflightJoin\(\);/) &&
        assert.match(image, /Diag\.imageDiskHit\(\);/) && assert.match(image, /Diag\.imageNetworkLoad\(\);/) &&
        assert.match(image, /Diag\.imageLoadDone\(ok, Date\.now\(\) - startedAt\);/) &&
        assert.match(image, /Diag\.imageDownloadDone\(ok, Date\.now\(\) - startedAt, duplicate\);/) &&
        assert.match(image, /Diag\.imageNormalizeDone\(ok, Date\.now\(\) - startedAt\);/) &&
        assert.match(image, /Diag\.imageDecodeDone\(ok, Date\.now\(\) - startedAt\);/) &&
        assert.match(player, /private beginPerfSource\(\): void/) &&
        assert.match(player, /Diag\.playerSourceStart\(this\.perfSourceKind\);/) &&
        assert.match(player, /Diag\.playerInitialized\(this\.perfSourceKind, this\.perfElapsed\(\)\);/) &&
        assert.match(player, /Diag\.playerPrepared\(this\.perfSourceKind, this\.perfElapsed\(\)\);/) &&
        assert.match(player, /Diag\.playerFirstPlay\(this\.perfSourceKind, this\.perfElapsed\(\)\);/) &&
        assert.match(player, /Diag\.playerBufferStart\(this\.perfSourceKind\);/) &&
        assert.match(player, /Diag\.playerBufferEnd\(this\.perfSourceKind, elapsed\);/) &&
        assert.match(player, /if \(this\.perfSourceAt > 0 && this\.perfFirstPlaying && !this\.perfBuffering\)/);
    }],
  ['离线视频管理增强：状态排序、已完成项可直接播放、密钥缺失提示、删除二次确认', 'MrdsApp/entry/src/main/ets/pages/OfflineVideoPage.ets',
    (s) => assert.match(s, /items\.sort\(\(a: VideoDownload, b: VideoDownload\): number =>/) &&
      assert.match(s, /private statusRank\(task: VideoDownload\): number/) &&
      assert.match(s, /private async openTask\(task: VideoDownload\): Promise<void>/) &&
      assert.match(s, /VideoDownloadService\.keyReadyOfAsync\(task\.itemId, task\.videoIndex\)/) &&
      assert.match(s, /VideoDownloadService\.playlistOfAsync\(task\.itemId, task\.videoIndex\)/) &&
      assert.match(s, /const params: PlayerParams = new PlayerParams\(\);/) &&
      assert.match(s, /Nav\.push\('player', params\);/) &&
      assert.match(s, /private async confirmRemove\(task: VideoDownload\): Promise<void>/) &&
      assert.match(s, /title: '删除离线视频'/) &&
      assert.match(s, /this\.taskAction\('播放', '播放离线视频：' \+ this\.taskTitle\(task\), true, false,/) &&
      assert.match(s, /this\.taskAction\('删除', '删除离线视频：' \+ this\.taskTitle\(task\), false, true,/)],
  ['离线视频管理后续：批量暂停/继续/清理失败、孤儿目录清理、筛选与存储占用、批量缓存收藏进度可取消', 'MrdsApp/entry/src/main/ets/service/VideoDownloadService.ets',
    (s) => {
      const page = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/OfflineVideoPage.ets', import.meta.url), 'utf8');
      const settings = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/SettingsPage.ets', import.meta.url), 'utf8');
      return assert.match(s, /private static batchPaused: boolean = false;/) &&
        assert.match(s, /static pauseAll\(\): number \{/) && assert.match(s, /static resumeAll\(\): number \{/) &&
        assert.match(s, /static clearFailed\(\): number \{/) && assert.match(s, /static async cleanupOrphans\(\): Promise<number> \{/) &&
        assert.match(s, /if \(VideoDownloadService\.batchPaused \|\|/) &&
        assert.match(page, /@State filter: string = 'all';/) &&
        assert.match(page, /private filterCount\(key: string\): number/) &&
        assert.match(page, /this\.filterChip\('下载中', 'active'\)/) &&
        assert.match(page, /this\.overviewCard\(\)/) &&
        assert.match(page, /this\.bulkAction\('暂停全部'/) && assert.match(page, /this\.bulkAction\('继续全部'/) &&
        assert.match(page, /this\.bulkAction\('清理失败'/) && assert.match(page, /this\.bulkAction\('清理残留'/) &&
        assert.match(settings, /@State batchCacheRunning: boolean = false;/) &&
        assert.match(settings, /@State batchCacheDone: number = 0;/) &&
        assert.match(settings, /private batchCacheCancel: boolean = false;/) &&
        assert.match(settings, /if \(this\.batchCacheRunning\) \{[\s\S]*?this\.batchCacheCancel = true;/) &&
        assert.match(settings, /if \(this\.batchCacheCancel\) \{\s*break;\s*\}/);
    }],
  ['UI 可访问性底线：无低倍 maxFontScale 封顶、交互边界令牌、动效尊重系统减弱动效', 'MrdsApp/entry/src/main/ets/common/Theme.ets',
    (s) => {
      const dir = new URL('../MrdsApp/entry/src/main/ets/', import.meta.url);
      const files = fs.readdirSync(dir, { recursive: true })
        .map((f) => String(f).replace(/\\/g, '/'))
        .filter((f) => f.endsWith('.ets'));
      const capped = files.filter((f) => fs.readFileSync(new URL(f, dir), 'utf8').includes('.maxFontScale('));
      const motion = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/common/Motion.ets', import.meta.url), 'utf8');
      const search = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/view/SearchTab.ets', import.meta.url), 'utf8');
      return assert.deepEqual(capped, []) &&
        assert.match(s, /static readonly faint: string = '#958E84';/) &&
        assert.match(s, /static readonly lineStrong: string = '#6B6B76';/) &&
        assert.match(motion, /accessibility\.isAnimationReduceEnabledSync\(\)/) &&
        assert.match(motion, /static duration\(ms: number\): number/) &&
        assert.match(search, /this\.searchFocused \? C\.flameSoft : C\.lineStrong/);
    }],
  ['搜索诚实降级：推荐搜索/全部推荐词/编辑精选，不含伪热度条与假“完整榜单”', 'MrdsApp/entry/src/main/ets/view/SearchTab.ets',
    (s) => s.includes('推荐搜索') && s.includes('全部推荐词') && s.includes('编辑精选关键词') &&
      !s.includes('TRENDING') && !s.includes('完整榜单') && !s.includes('heatWidth') && !s.includes('近 24 小时')],
  ['频道固定目录：无“按今日更新排序”、无序号/slug 噪音，支持宽屏 3 列', 'MrdsApp/entry/src/main/ets/view/CategoryTab.ets',
    (s) => s.includes('全部频道 · 固定目录') && !s.includes('按今日更新排序') && !s.includes('rankOf') &&
      !s.includes('slug.toUpperCase') && s.includes('gridCols === 3') && s.includes('accessibilityRole(AccessibilityRoleType.BUTTON)')],
  ['破坏性批量操作二次确认：离线批量清除与诊断清空', 'MrdsApp/entry/src/main/ets/pages/OfflineVideoPage.ets',
    (s) => {
      const diag = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/DiagPage.ets', import.meta.url), 'utf8');
      return assert.match(s, /private async confirmClearCompleted\(\): Promise<void>/) &&
        assert.match(s, /this\.confirmClearCompleted\(\);/) &&
        assert.match(diag, /private async confirmClear\(\): Promise<void>/) &&
        assert.match(diag, /await Diag\.clearAll\(\);/) &&
        assert.match(diag, /this\.confirmClear\(\);/);
    }],
  ['播放器首次手势引导与 48vp 快退/快进：可重看、可朗读、Store 持久化', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => {
      const store = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/service/Store.ets', import.meta.url), 'utf8');
      return s.includes('playerGuide()') && s.includes('guideRow(') && s.includes('dismissGuide()') &&
        s.includes("快退 10 秒") && s.includes("快进 10 秒") && s.includes('onShowGuide') &&
        assert.match(s, /0xB3000000[\s\S]{0,160}BLOCK_HIERARCHY/) &&
        assert.match(store, /playerGuideSeen/) && assert.match(s, /AccessibilityRoleType\.PROGRESS/);
    }],
  ['FeedList 计数口径与错误恢复：已加载/刷新于，初始错误与页脚共用三动作', 'MrdsApp/entry/src/main/ets/view/FeedList.ets',
    (s) => s.includes("已加载 ") && s.includes("刷新于 ") &&
      (s.match(/this\.errorActions\(\)/g) || []).length >= 2 &&
      !s.includes("LATEST · ") && !s.includes("RESULTS · ")],
  ['诊断耗时治理：首内容异常值不落库、长耗时转秒并标注、性能样本可折叠', 'MrdsApp/entry/src/main/ets/service/Diag.ets',
    (s) => {
      const page = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/DiagPage.ets', import.meta.url), 'utf8');
      return s.includes('ms > 120000') && s.includes('异常偏大') && s.includes('durationText') &&
        page.includes('perfExpanded') && page.includes('性能样本（累计）');
    }],
  ['短视频流入口位于五页签中间，前台状态经 AppStorage 下发', 'MrdsApp/entry/src/main/ets/pages/Index.ets',
    (s) => assert.match(s, /ShortVideoTab\(\)/) && assert.match(s, /tabBarStyle\('视频'/) &&
      assert.match(s, /AppStorage\.setOrCreate<number>\('mainTabIndex'/) &&
      assert.match(s, /AppStorage\.setOrCreate<boolean>\('mainNavBarVisible'/) &&
      assert.match(s, /onNavBarStateChange\(\(isVisible: boolean\)/)],
  ['短视频流错误态：原始异常转中文友好提示并保留错误详情，加载态有线路提示，重试按钮 48vp', 'MrdsApp/entry/src/main/ets/view/ShortVideoTab.ets',
    (s) => assert.match(s, /function friendlyLoadError\(raw: string\): string/) &&
      assert.match(s, /return '网络连接超时，请检查网络后重试';/) &&
      assert.match(s, /return '无法解析站点地址，请检查网络或切换线路';/) &&
      assert.match(s, /const friendly: string = friendlyLoadError\(msg\);/) &&
      assert.match(s, /this\.loadErrorDetail = msg\.length > 0 && msg !== friendly \? msg : '';/) &&
      assert.match(s, /Text\('错误详情：' \+ this\.loadErrorDetail\)/) &&
      assert.match(s, /正在选择可用线路并解析视频/) &&
      assert.match(s, /const RETRY_BUTTON_HEIGHT: number = 48;/) &&
      assert.match(s, /\.accessibilityText\('重新加载视频流'\)/)],
  ['短视频流竖向 Swiper：LazyForEach + cachedCount(1) + onAnimationStart 索引驱动 + 分页解析缓冲 3 条', 'MrdsApp/entry/src/main/ets/view/ShortVideoTab.ets',
    (s) => assert.match(s, /const SHORT_VIDEO_AHEAD: number = 3;/) && assert.match(s, /LazyForEach\(this\.source/) &&
      assert.match(s, /\.vertical\(true\)/) && assert.match(s, /\.cachedCount\(1\)/) &&
      assert.match(s, /\.onAnimationStart\(\(_index: number, targetIndex: number/) &&
      assert.match(s, /this\.applySwiperIndex\(targetIndex\);/) &&
      assert.match(s, /await SiteService\.loadVideoUrls\(candidate\.url\)/) &&
      assert.match(s, /@StorageProp\('mainTabIndex'\)/) && assert.match(s, /@StorageProp\('mainNavBarVisible'\)/) &&
      assert.match(s, /return this\.mainTabIndex === 2 && this\.mainNavBarVisible;/)],
  ['短视频卡片：静默预加载、仅当前项循环播放、按片源比例自适应播放面', 'MrdsApp/entry/src/main/ets/view/ShortVideoCard.ets',
    (s) => assert.match(s, /this\.engine\.setLoop\(true\);/) &&
      assert.match(s, /this\.engine\.start\(this\.activeVideoUrl, 0, '', false\);/) &&
      assert.match(s, /this\.index === this\.curIndex && this\.active/) &&
      assert.match(s, /private applyPlaybackState\(\): void/) &&
      assert.match(s, /this\.engine\.setScaleByIndex\(0\);/) &&
      assert.match(s, /private stageWidth\(\): number/) && assert.match(s, /private stageHeight\(\): number/)],
  ['短视频流去掉上下黑幕：不使用渐变遮罩，操作按钮 Block 阻止穿透手势层', 'MrdsApp/entry/src/main/ets/view/ShortVideoCard.ets',
    (s) => assert.doesNotMatch(s, /scrims\(|linearGradient\(/) &&
      (s.match(/HitTestMode\.Block/g) || []).length >= 6 &&
      assert.match(s, /if \(this\.phase === PlayerPhase\.PLAYING \|\| this\.phase === PlayerPhase\.LOADING\)/)],
  ['短视频流评论弹层：约 70% 高度、透明遮罩，横屏片源避让状态栏与弹层，底部输入栏固定', 'MrdsApp/entry/src/main/ets/view/ShortVideoCard.ets',
    (s) => assert.match(s, /return Math\.round\(base \* 0\.70\);/) &&
      assert.match(s, /height: this\.commentsSheetHeight\(\)/) &&
      assert.match(s, /maskColor: Color\.Transparent/) &&
      assert.match(s, /if \(this\.isLandscapeVideo\(\)\) \{\s*return FlexAlign\.Start;/) &&
      assert.match(s, /private stageTopInset\(\): number/) &&
      assert.match(s, /if \(this\.sheetOpen\) \{\s*return this\.topInset\(\);/) &&
      assert.match(s, /\.padding\(\{ top: this\.stageTopInset\(\) \}\)/) &&
      assert.match(s, /private sheetStageMaxHeight\(\): number/) &&
      assert.match(s, /this\.sheetStageMaxHeight\(\) \* this\.videoAspectW \/ this\.videoAspectH/) &&
      assert.match(s, /private submitCommentDraft\(\): void/) &&
      assert.match(s, /List\(\{ space: 14 \}\)/)],
  ['短视频流横屏片源避让右侧操作栏：底边对齐操作栏上方、实测栏高、顶部标题底沿兜底、状态提示跟随画面中心', 'MrdsApp/entry/src/main/ets/view/ShortVideoCard.ets',
    (s) => assert.match(s, /const STAGE_OVERLAY_GAP: number = 12;/) &&
      assert.match(s, /const TOP_BAR_BLOCK: number = 40;/) &&
      assert.match(s, /const BOTTOM_ROW_FALLBACK_H: number = 258;/) &&
      assert.match(s, /@State bottomRowH: number = 0;/) &&
      assert.match(s, /private bottomOverlayTop\(\): number \{[\s\S]*?return this\.cardH - this\.bottomClearance - rowH;/) &&
      assert.match(s, /private topBarBottom\(\): number \{\s*return this\.topInset\(\) \+ TOP_BAR_BLOCK;/) &&
      assert.match(s, /private landscapeStageMaxHeight\(\): number \{[\s\S]*?this\.bottomOverlayTop\(\) - STAGE_OVERLAY_GAP/) &&
      assert.match(s, /return Math\.max\(1, Math\.min\(naturalW, Math\.floor\(this\.landscapeStageMaxHeight\(\) \* this\.videoAspectW \/ this\.videoAspectH\)\)\);/) &&
      assert.match(s, /const limitBottom: number = this\.bottomOverlayTop\(\) - STAGE_OVERLAY_GAP;\s*return Math\.max\(this\.topBarBottom\(\), limitBottom - this\.stageHeight\(\)\);/) &&
      assert.match(s, /\.onAreaChange\(\(_oldArea: Area, newArea: Area\): void => \{\s*const h: number = Number\(newArea\.height\);/) &&
      assert.match(s, /\.padding\(\{ bottom: this\.bottomClearance \}\)/) &&
      assert.match(s, /private stateOffsetY\(\): number \{[\s\S]*?this\.stageTopInset\(\) \+ this\.stageHeight\(\) \/ 2 - this\.cardH \/ 2;/) &&
      (s.match(/\.offset\(\{ y: this\.stateOffsetY\(\) \}\)/g) || []).length >= 3],
  ['短视频流底部手势提示随暂停状态切换，「查看详情」触控热区 48vp 并带朗读语义', 'MrdsApp/entry/src/main/ets/view/ShortVideoCard.ets',
    (s) => assert.match(s, /private gestureHint\(\): string \{\s*return this\.userPaused \? '轻点继续 · 双击收藏' : '轻点暂停 · 双击收藏';/) &&
      assert.match(s, /Text\(this\.gestureHint\(\)\)/) &&
      assert.match(s, /const DETAIL_TOUCH_HEIGHT: number = 48;/) &&
      assert.match(s, /\.height\(DETAIL_TOUCH_HEIGHT\)/) &&
      assert.match(s, /\.accessibilityText\('查看详情'\)/)],
  ['收藏按钮内联读取 @State isFav，收藏后心形填充并变红', 'MrdsApp/entry/src/main/ets/view/ShortVideoCard.ets',
    (s) => assert.match(s, /this\.isFav = added;/) &&
      assert.match(s, /if \(this\.isFav\) \{\s*SymIcon\(\{ glyph: \$r\('sys\.symbol\.heart_fill'\), glyphSize: 22, glyphColor: C\.flame/) &&
      assert.match(s, /Text\(this\.isFav \? '已收藏' : '收藏'\)/)],
  ['PlayerEngine 静默预加载与循环：autoPlay 默认 true 兼容旧调用，loop 在 prepared 后应用', 'MrdsApp/entry/src/main/ets/player/PlayerEngine.ets',
    (s) => assert.match(s, /start\(url: string, startMs: number, videoDir: string = '', autoPlay: boolean = true\): void/) &&
      assert.match(s, /this\.applyLoop\(p\);/) && assert.match(s, /p\.loop = this\.loopEnabled;/)],
  ['SiteService 轻量视频地址解析供短视频流使用（不解析整篇正文）', 'MrdsApp/entry/src/main/ets/service/SiteService.ets',
    (s) => assert.match(s, /static async loadVideoUrls\(url: string\): Promise<string\[\]> \{[\s\S]*?SiteService\.videoUrlsOf\(html\);/)],
  ['自定义线路优先：同步只刷新候选池，不清除自定义线路，且 discovering 在 finally 复位', 'MrdsApp/entry/src/main/ets/pages/SettingsPage.ets',
    (s) => {
      const auto = s.match(/private async autoDiscover\(\): Promise<void> \{[\s\S]*?\}\s*private async switchLine/);
      assert.ok(auto, '未定位 autoDiscover');
      assert.doesNotMatch(auto[0], /Store\.setCustomLine\(''\)/);
      assert.match(auto[0], /const hasCustom: boolean = Store\.customLine\(\)\.length > 0;/);
      assert.match(auto[0], /if \(hasCustom\) \{[\s\S]*?SiteService\.resetActive\(\);\s*this\.refreshRouteStatus\(\);/);
      assert.match(auto[0], /finally \{\s*this\.discovering = false;\s*\}/);
    }],
  ['自定义线路优先：点自定义行不清配置，切其他线路需确认，保存时规范化域名并优先显示自定义线路', 'MrdsApp/entry/src/main/ets/pages/SettingsPage.ets',
    (s) => {
      const sw = s.match(/private async switchLine\(url: string\): Promise<void> \{[\s\S]*?\}\s*\/\*\* 统一线路检测/);
      assert.ok(sw, '未定位 switchLine');
      assert.match(sw[0], /target === custom/);
      assert.match(sw[0], /const decision: number = await this\.askConfirm\('切换线路',/);
      assert.match(sw[0], /if \(decision !== 1\) \{\s*return;\s*\}/);
      assert.match(sw[0], /await Store\.applyResolvedRoute\(target, hadCustom\);/);
      const rr = s.match(/private refreshRouteStatus\(\): void \{[\s\S]*?const st: RouteStatus = DomainResolver\.status\(\);/);
      assert.ok(rr, '未定位 refreshRouteStatus');
      assert.match(rr[0], /const custom: string = Store\.customLine\(\);/);
      assert.match(rr[0], /this\.currentBase = customOrigin\.length > 0 \? customOrigin : custom;/);
      assert.match(s, /const origin: string = v\.length > 0 \? HttpClient\.originOf\(v\) : '';/);
      assert.match(s, /message: '线路地址无效，请填写完整域名'/);
    }],
  ['SiteService 自定义线路成功时固定 activeBase 为自定义 origin，不被 canonical/lineOf/缓存旧 url 改写', 'MrdsApp/entry/src/main/ets/service/SiteService.ets',
    (s) => {
      assert.match(s, /const isCustomSeed: boolean = custom\.length > 0 && seed === custom;/);
      assert.match(s, /const rawCustom: string = Store\.customLine\(\);\s*const customOrigin: string = rawCustom\.length > 0 \? HttpClient\.originOf\(rawCustom\) : '';\s*const custom: string = customOrigin\.length > 0 \? customOrigin : rawCustom;/);
      assert.match(s, /if \(isCustomSeed\) \{[\s\S]*?origin = custom;[\s\S]*?\} else \{[\s\S]*?HttpClient\.declaredOrigin\(r\.html\)/);
      assert.match(s, /if \(custom\.length > 0 && !retried\) \{\s*seeds\.push\(custom\);\s*\}/);
      assert.match(s, /seeds\.push\(Store\.baseUrl\(\)\);/);
    }],
  ['DomainResolver force=true 时即使存在自定义线路也刷新官方候选，返回前仍将 custom 置顶', 'MrdsApp/entry/src/main/ets/service/DomainResolver.ets',
    (s) => {
      const routes = s.match(/static async routes\(force: boolean = false, ignoreCustom: boolean = false,[\s\S]*?\/\*\* 正常：/);
      assert.ok(routes, '未定位 routes');
      assert.match(routes[0], /const custom: string = ignoreCustom \? '' : DomainResolver\.customRoute\(\);/);
      assert.match(routes[0], /if \(!force && custom\.length > 0\) \{/);
      assert.match(routes[0], /if \(force\) \{[\s\S]*?DomainResolver\.invalidate\(\);/);
      assert.match(routes[0], /const task: Promise<DomainResolveOutcome> = DomainResolver\.resolve\(guard\);/);
      assert.match(routes[0], /const outcome: DomainResolveOutcome = await task;/);
      assert.match(routes[0], /const currentCustom: string = ignoreCustom \? '' : DomainResolver\.customRoute\(\);/);
      assert.match(routes[0], /return DomainResolver\.dedupe\(\[currentCustom\]\.concat\(routes\)\);/);
      assert.match(routes[0], /if \(!guard\(\)\) \{\s*return DomainResolver\.cache\.slice\(0\);\s*\}/);
      assert.match(s, /private static customRoute\(\): string \{[\s\S]*?HttpClient\.originOf\(raw\);/);
      assert.match(s, /if \(Store\.customLine\(\)\.length === 0 && DomainResolver\.labelOf\(Store\.baseUrl\(\)\)\.length === 0\) \{\s*Store\.setBase\(DomainResolver\.bestTarget\)/);
    }],
  ['向下兼容 HarmonyOS 6.0(API20)：保留 target26，材质/下载按API能力保护，HDS/亮度读取保留降级', 'MrdsApp/build-profile.json5',
    (s) => {
      const sdkField = (name) => {
        const m = s.match(new RegExp(`${name}\\s*:\\s*(['"])([^'"]+)\\1`));
        return m ? m[2] : '';
      };
      assert.equal(sdkField('targetSdkVersion'), '26.0.0');
      assert.equal(sdkField('compatibleSdkVersion'), '6.0.0(20)');
      assert.ok(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/Index.ets', import.meta.url), 'utf8').includes('MaterialPolicy.isHdsFloatingMaterialSupported()'));
      assert.ok(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/Index.ets', import.meta.url), 'utf8').includes('if (this.hdsFloatingSupported)'));
      assert.ok(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/common/MaterialPolicy.ets', import.meta.url), 'utf8').includes('ApiCapabilities.isApi26Available()'));
      assert.ok(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/common/MaterialPolicy.ets', import.meta.url), 'utf8').includes('deviceInfo.sdkApiVersion >= 23'));
      assert.ok(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/service/VideoDownloadService.ets', import.meta.url), 'utf8').includes('deviceInfo.sdkApiVersion >= 26'));
      assert.ok(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/PlayerPage.ets', import.meta.url), 'utf8').includes('brightness legacy fallback: follow system until gesture'));
      return true;
    }],
  ['EntryAbility 只做最小预启动并加载页面；业务服务在隐私同意后由 AppRuntime 初始化', 'MrdsApp/entry/src/main/ets/entryability/EntryAbility.ets',
    (s) => {
      const runtime = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/service/AppRuntime.ets', import.meta.url), 'utf8');
      const consent = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/service/ConsentStore.ets', import.meta.url), 'utf8');
      assert.match(s, /await ConsentStore\.init\(this\.context\)/);
      assert.match(s, /await windowStage\.loadContent\('pages\/Index'\)/);
      assert.doesNotMatch(s, /ParserConfig\.init|RouteConfig\.init|VideoDownloadService\.init|OfflineService\.init|DomainResolver\.init/);
      assert.match(runtime, /ConsentStore\.isAccepted\(\)/);
      assert.match(runtime, /await Promise\.all\(\[/);
      assert.match(runtime, /ImageLoader\.scheduleStartupMaintenance\(\)/);
      assert.match(consent, /privacyAcceptedVersion/);
      assert.match(consent, /AppStorage\.setOrCreate<boolean>\('privacyAccepted', accepted\)/);
      assert.match(consent, /removePreferencesFromCache/);
    }],
  ['后台隐私保护：PAUSED/HIDDEN 开启、SHOWN/RESUMED/前台关闭，保存回调引用并成对注销', 'MrdsApp/entry/src/main/ets/entryability/EntryAbility.ets',
    (s) => {
      const index = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/Index.ets', import.meta.url), 'utf8');
      assert.match(s, /stage\.on\('windowStageLifecycleEvent', handler\)/);
      assert.match(s, /event === window\.WindowStageLifecycleEventType\.PAUSED[\s\S]*?getWindowStatus\(\)[\s\S]*?status !== window\.WindowStatusType\.FLOATING[\s\S]*?status !== window\.WindowStatusType\.SPLIT_SCREEN[\s\S]*?AppStorage\.setOrCreate<boolean>\('showPrivacyMask', true\);[\s\S]*?this\.setPrivacyModeSafely\(true, seq\);/) &&
        assert.match(s, /event === window\.WindowStageLifecycleEventType\.HIDDEN[\s\S]*?AppStorage\.setOrCreate<boolean>\('showPrivacyMask', true\);[\s\S]*?this\.setPrivacyModeSafely\(true, seq\);/) &&
        assert.match(s, /event === window\.WindowStageLifecycleEventType\.SHOWN \|\|[\s\S]*?WindowStageLifecycleEventType\.RESUMED[\s\S]*?AppStorage\.setOrCreate<boolean>\('showPrivacyMask', false\);[\s\S]*?this\.setPrivacyModeSafely\(false, seq\);/) &&
        assert.match(s, /await win\.setWindowPrivacyMode\(enabled\);/) &&
        assert.match(s, /onWindowStageWillDestroy\(windowStage: window\.WindowStage\)/) &&
        assert.match(s, /stage\.off\('windowStageLifecycleEvent', stageHandler\)/) &&
        assert.match(s, /win\.off\('avoidAreaChange', handler\)/) &&
        assert.match(s, /this\.mainWindow = win;[\s\S]*?this\.setPrivacyModeSafely\(true, seq\);/);
      assert.match(fs.readFileSync(new URL('../MrdsApp/entry/src/main/module.json5', import.meta.url), 'utf8'), /ohos\.permission\.PRIVACY_WINDOW/);
      assert.match(fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/common/PrivacyMask.ets', import.meta.url), 'utf8'), /@StorageProp\('showPrivacyMask'\) showPrivacyMask: boolean = false;/);
      assert.match(index, /if \(!this\.privacyAccepted\) \{[\s\S]*?PrivacyGate\([\s\S]*?\} else if \(!this\.businessReady\)[\s\S]*?\} else if \(!this\.ageAccepted\)/);
    }],
  ['图片缓存启动与每次写入不再同步扫描整个目录', 'MrdsApp/entry/src/main/ets/service/ImageLoader.ets',
    (s) => assert.doesNotMatch(s, /listFileSync|statSync|enforceDiskLimit/) &&
      assert.match(s, /static scheduleStartupMaintenance\(\): void/) &&
      assert.match(s, /scheduleDiskMaintenance\(\): void/) &&
      assert.match(s, /await fs\.listFile\(ImageLoader\.diskDir\)/) &&
      assert.match(s, /await fs\.unlink\(entry\.path\)/)],
  ['权限清单恢复 GET_NETWORK_INFO 支持系统下载器识别网络类型，隐私政策同步披露', 'MrdsApp/entry/src/main/module.json5',
    (s) => {
      const policy = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/common/PrivacyPolicy.ets', import.meta.url), 'utf8');
      assert.match(s, /ohos\.permission\.GET_NETWORK_INFO/);
      assert.match(policy, /ohos\.permission\.GET_NETWORK_INFO：供系统下载器识别当前网络类型/);
      assert.match(s, /ohos\.permission\.INTERNET/);
      assert.match(s, /ohos\.permission\.VIBRATE/);
      assert.match(s, /ohos\.permission\.PRIVACY_WINDOW/);
    }],
  ['离线缓存落盘前正确判断文件存在并创建嵌套目录', 'MrdsApp/entry/src/main/ets/service/VideoDownloadService.ets',
    (s) => assert.match(s, /private static async existsAsync\(path: string\): Promise<boolean> \{\s*try \{[\s\S]*?return await fs\.access\(path\);[\s\S]*?\} catch \(e\) \{\s*return false;\s*\}\s*\}/) &&
      assert.match(s, /if \(!\(await VideoDownloadService\.existsAsync\(dp\)\)\) \{\s*await fs\.mkdir\(dp\);\s*\}\s*await VideoDownloadService\.copyDirAsync\(sp, dp\);/) &&
      assert.match(s, /await fs\.copyFile\(sp, dp\);/)],
  ['崩溃订阅处理 null 返回且入口不再注册', 'MrdsApp/entry/src/main/ets/service/AppRuntime.ets',
    (s) => {
      const ability = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/entryability/EntryAbility.ets', import.meta.url), 'utf8');
      assert.match(s, /hiAppEvent\.addWatcher\(watcher\)/);
      assert.match(s, /if \(result === null\)/);
      assert.match(s, /AppRuntime\.crashWatcher = watcher/);
      assert.doesNotMatch(ability, /hiAppEvent/);
    }],
  ['启动日志不输出用户线路地址，旧公开 base 日志已移除', 'MrdsApp/entry/src/main/ets/entryability/EntryAbility.ets',
    (s) => assert.doesNotMatch(s, /base=%\{public\}s/) &&
      assert.doesNotMatch(s, /Store\.baseUrl\(\)/) &&
      assert.match(s, /onWindowStageWillDestroy\(windowStage: window\.WindowStage\)/)],
  ['隐私门展示共享完整政策并提供同意与拒绝', 'MrdsApp/entry/src/main/ets/view/PrivacyGate.ets',
    (s) => {
      const policy = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/common/PrivacyPolicy.ets', import.meta.url), 'utf8');
      assert.match(policy, /PRIVACY_POLICY_VERSION/);
      assert.match(policy, /PRIVACY_POLICY_CHAPTERS/);
      assert.match(s, /PRIVACY_POLICY_CHAPTERS/);
      assert.match(s, /我已阅读并同意上述说明/);
      assert.match(s, /不同意并退出/);
      assert.doesNotMatch(s, /FeedList|HdsNavigation|ShortVideoTab/);
    }],
  ['Index 监听授权变化并在销毁后使旧异步失效', 'MrdsApp/entry/src/main/ets/pages/Index.ets',
    (s) => {
      assert.match(s, /@StorageProp\('privacyAccepted'\) @Watch\('onPrivacyAcceptedChanged'\)/);
      assert.match(s, /aboutToDisappear\(\): void \{[\s\S]*?this\.pageActive = false;[\s\S]*?this\.bootSeq\+\+;/);
      assert.match(s, /onPrivacyAcceptedChanged\(\): void \{\s*this\.resumeBusinessIfAuthorized\(\);/);
      assert.match(s, /!this\.pageActive \|\| !ConsentStore\.isAccepted\(\)/);
      assert.match(s, /if \(AppRuntime\.isReady\(\)\) \{\s*this\.businessReady = true;/);
      const resume = s.slice(s.indexOf('private resumeBusinessIfAuthorized'), s.indexOf('private async acceptPrivacy'));
      assert.match(resume, /this\.startBusiness\(\);/);
      const startBusiness = s.slice(s.indexOf('private async startBusiness'), s.indexOf('private switchTo'));
      assert.doesNotMatch(startBusiness, /if \(AppRuntime\.isReady\(\)\)/);
      assert.match(startBusiness, /this\.runtimeStartRequested = true;/);
    }],
  ['AppRuntime 业务启动绑定窗口会话并处理首次线路快照变化', 'MrdsApp/entry/src/main/ets/service/AppRuntime.ets',
    (s) => {
      assert.match(s, /static beginWindowSession\(context: common\.UIAbilityContext\): number/);
      assert.match(s, /static completeWindowConsent\(sessionId: number\): void/);
      assert.match(s, /static endWindowSession\(sessionId: number\): void/);
      assert.match(s, /sessionConsentReady = false/);
      assert.match(s, /static onForeground\(\): void/);
      assert.match(s, /AppRuntime\.refreshRoutesForSession\(sessionId\)/);
      assert.match(s, /await Store\.init\(context, \(\): boolean => AppRuntime\.isSessionActive\(sessionId\)\)/);
      assert.match(s, /const routeRefresh: Promise<RouteConfigRefreshResult> = RouteConfig\.refresh\(false\);/);
      const afterResolverInit = s.slice(s.indexOf('await DomainResolver.init(context);'));
      assert.ok(afterResolverInit.indexOf('consumeRouteRefresh(routeRefresh, sessionId)') >= 0);
      assert.match(afterResolverInit, /DomainResolver\.force\(\)/);
      assert.match(s, /sequence <= AppRuntime\.lastRouteProbeSequence/);
      assert.match(s, /AppRuntime\.pendingRouteSequence = sequence/);
      assert.match(s, /if \(!AppRuntime\.isSessionActive\(sessionId\)\) \{\s*return false;\s*\}[\s\S]*?AppRuntime\.ready = true;/);
    }],
  ['图片缓存保护限定单次读写路径，并发写入触发补扫', 'MrdsApp/entry/src/main/ets/service/ImageLoader.ets',
    (s) => {
      assert.match(s, /diskProtectedPaths: Map<string, number>/);
      assert.doesNotMatch(s, /diskProtectedPaths\.add\(/);
      assert.doesNotMatch(s, /diskProtectedPaths\.clear\(/);
      assert.match(s, /diskMutationSeq\+\+/);
      assert.match(s, /diskMaintenanceRequested = true/);
      assert.match(s, /ImageLoader\.protectDiskPath\(path\)/);
      assert.match(s, /ImageLoader\.releaseDiskPath\(path\)/);
      assert.match(s, /ImageLoader\.protectDiskPath\(target\)/);
      assert.match(s, /diskPathTails: Map<string, Promise<void>>/);
      assert.match(s, /enqueueDiskPath\(entry\.path/);
      assert.match(s, /mergeScannedTotal\(total, scannedSizes, scanStartSeq\)/);
      assert.match(s, /finishDiskMaintenance\(finalTotal\)/);
      assert.match(s, /diskPathMutationSeq: Map<string, number>/);
      assert.match(s, /diskPathMutationBytes: Map<string, number>/);
      assert.match(s, /diskPathMutationBytes\.set\(protectedPath, bytes\)/);
      assert.match(s, /private static scheduleDiskSweep\(protectedPath: string\): void/);
      assert.match(s, /private static async runDiskSweep\(protectedPath: string\): Promise<void>/);
      assert.match(s, /diskPathMutationSeq\.clear\(\)/);
    }],
  ['VideoDownloadService.init 在管理器异步创建后再次校验会话', 'MrdsApp/entry/src/main/ets/service/VideoDownloadService.ets',
    (s) => {
      assert.match(s, /static async init\(ctx: common\.UIAbilityContext, isActive: \(\) => boolean/);
      const afterCreate = s.slice(s.indexOf('await media.createAVDownloaderManager();'));
      assert.match(afterCreate, /if \(!isActive\(\) \|\| token !== VideoDownloadService\.activeInitToken\)/);
      assert.match(afterCreate, /VideoDownloadService\.manager = mgr/);
      assert.match(afterCreate, /return true;/);
    }],
  ['线路解析在等待旧任务、探测和应急发布页前均校验会话', 'MrdsApp/entry/src/main/ets/service/DomainResolver.ets',
    (s) => {
      assert.match(s, /static setSessionGuard\(guard: \(\) => boolean\): void/);
      assert.match(s, /static async force\(isActive\?: \(\) => boolean\): Promise<string>/);
      assert.match(s, /DomainResolver\.probePools\(RouteConfig\.routes\(\), guard\)/);
      assert.match(s, /DomainResolver\.emergencyResolve\(guard\)/);
      assert.match(s, /probeTimed\(origin: string, guard: \(\) => boolean\)/);
      assert.match(s, /discoverEntry\(role: string, label: string, entry: string, guard: \(\) => boolean\)/);
      assert.match(s, /if \(!guard\(\)\) \{\s*return new DomainResolveOutcome\(DomainResolver\.cache\.slice\(0\), false, true\);/);
      assert.match(s, /private static resolveEpoch: number = 0;/);
      assert.match(s, /const epoch: number = \+\+DomainResolver\.resolveEpoch;/);
    }],
  ['离线队列在每张图片与重试前校验授权，失效时暂停而非取消', 'MrdsApp/entry/src/main/ets/service/OfflineService.ets',
    (s) => {
      assert.match(s, /static setAuthorizationGuard\(guard: \(\) => boolean\): void/);
      assert.match(s, /if \(!OfflineService\.isAuthorized\(\)\)/);
      assert.match(s, /pauseForAuthorization\(job\)/);
      assert.match(s, /job\.status = 'queued';/);
      assert.match(s, /ImageLoader\.saveTo\(images\[i\], file, \(\): boolean => OfflineService\.isAuthorized\(\)\)/);
    }],
  ['Store.init 返回成功状态，完整读取后才提交并发布', 'MrdsApp/entry/src/main/ets/service/Store.ets',
    (s) => {
      assert.match(s, /static async init\(context: common\.UIAbilityContext, isActive: \(\) => boolean = \(\): boolean => true\): Promise<boolean>/);
      assert.match(s, /成功后才统一替换内存/);
      assert.match(s, /success && isActive\(\)/);
      assert.match(s, /console\.error\('Store\.init failed'\);\s*return false;/);
    }],
  ['AppRuntime 传播 Store 失败并处理线路 activeBase 与全局授权守卫', 'MrdsApp/entry/src/main/ets/service/AppRuntime.ets',
    (s) => {
      assert.match(s, /const storeOk: boolean = await Store\.init\(context, \(\): boolean => AppRuntime\.isSessionActive\(sessionId\)\);/);
      assert.match(s, /if \(!storeOk \|\| !AppRuntime\.isSessionActive\(sessionId\)\)/);
      assert.match(s, /const windowGuard: \(\) => boolean = \(\): boolean => AppRuntime\.isSessionAuthorized\(sessionId\);/);
      assert.match(s, /DomainResolver\.setSessionGuard\(windowGuard\)/);
      assert.match(s, /OfflineService\.setAuthorizationGuard\(windowGuard\)/);
      assert.match(s, /HttpClient\.setSessionGuard\(windowGuard\)/);
      assert.match(s, /SiteService\.setSessionGuard\(windowGuard\)/);
      assert.match(s, /VideoDownloadService\.setAuthorizationGuard\(windowGuard\)/);
      assert.match(s, /ImageLoader\.setSessionGuard\(windowGuard\)/);
      assert.match(s, /UpdateService\.setSessionGuard\(windowGuard\)/);
      assert.match(s, /DomainResolver\.force\(\(\): boolean => AppRuntime\.isSessionAuthorized\(sessionId\)\)/);
      assert.match(s, /SiteService\.resetActive\(\)/);
    }],
  ['HttpClient 在重试、跳转、网关页与缓存发布前校验会话，授权失效抛出中止异常', 'MrdsApp/entry/src/main/ets/net/HttpClient.ets',
    (s) => {
      assert.match(s, /export class HttpAbortedError extends Error/);
      assert.match(s, /static setSessionGuard\(guard: \(\) => boolean\): void/);
      assert.match(s, /await HttpClient\.once\(current, ref, connectTimeout, readTimeout, extraHeaders, budget, guard\);\s*if \(!guard\(\)\) \{\s*throw new HttpAbortedError\(\);/);
      assert.match(s, /if \(HttpClient\.isAborted\(e as Error\) \|\| !guard\(\)\) \{\s*throw new HttpAbortedError\(\);/);
      assert.match(s, /await HttpClient\.sleep\(150 \+ hop \* 220\);\s*if \(!guard\(\)\) \{\s*throw new HttpAbortedError\(\);/);
      assert.match(s, /await HttpClient\.fetchPageBudget\(url, referer, budgetMs, headers, guard\) :\s*await HttpClient\.fetchPage\(url, referer, headers, guard\)/);
      assert.match(s, /await HttpCache\.write\(cacheKey, r\.html, r\.etag, r\.lastModified, r\.url\);\s*if \(!guard\(\)\) \{\s*throw new HttpAbortedError\(\);\s*\}/);
    }],
  ['SiteService 每次线路回退请求与 activeBase 发布前校验会话，失效立即中止', 'MrdsApp/entry/src/main/ets/service/SiteService.ets',
    (s) => {
      assert.match(s, /static setSessionGuard\(guard: \(\) => boolean\): void/);
      assert.match(s, /for \(let i = 0; i < seeds\.length; i\+\+\) \{\s*if \(!guard\(\)\) \{\s*throw new HttpAbortedError\(\);/);
      assert.match(s, /if \(!guard\(\)\) \{\s*throw new HttpAbortedError\(\);\s*\}\s*if \(session === SiteService\.session && origin !== SiteService\.activeBase\)/);
      assert.match(s, /if \(\(e as Error\)\.name === 'HttpAbortedError' \|\| !guard\(\)\) \{\s*throw new HttpAbortedError\(\);/);
      assert.match(s, /SiteService\.request\(path, requireContent, allowCacheFallback, true, guard\)/);
    }],
  ['设置页与信息流仅在 force applied 且页面仍然存活时继续业务请求', 'MrdsApp/entry/src/main/ets/pages/SettingsPage.ets',
    (s) => {
      const feed = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/view/FeedList.ets', import.meta.url), 'utf8');
      assert.match(s, /private pageActive: boolean = true;/);
      assert.match(s, /aboutToDisappear\(\): void \{\s*this\.pageActive = false;\s*\}/);
      assert.match(s, /DomainResolver\.force\(\(\): boolean => this\.pageActive\)\.then\(\(status: string\): void => \{[\s\S]*?if \(status === 'applied'\) \{\s*this\.probeAll\(\);/);
      assert.match(feed, /private pageActive: boolean = true;/);
      assert.match(feed, /aboutToDisappear\(\): void \{\s*this\.pageActive = false;\s*\}/);
      assert.match(feed, /if \(!this\.pageActive \|\| status !== 'applied'\) \{\s*return;\s*\}\s*this\.fetchNext\(this\.seq, this\.items\.length === 0\);/);
    }],
  ['ImageLoader saveTo/download 在磁盘读取后与每次内部重试前校验授权', 'MrdsApp/entry/src/main/ets/service/ImageLoader.ets',
    (s) => {
      const save = s.slice(s.indexOf('static async saveTo'), s.indexOf('static async loadLocal'));
      const download = s.slice(s.indexOf('private static async download('), s.indexOf('private static sleep('));
      assert.match(save, /isActive\?: \(\) => boolean/);
      assert.match(save, /const guard: \(\) => boolean = ImageLoader\.resolveGuard\(isActive\);/);
      assert.match(save, /await ImageLoader\.readDisk\(url\);\s*if \(!guard\(\)\) \{\s*return false;\s*\}/);
      assert.match(save, /await ImageLoader\.download\(url, guard\)/);
      assert.match(download, /const guard: \(\) => boolean = isActive !== undefined \? isActive : ImageLoader\.sessionGuard;/);
      assert.match(download, /for \(let attempt = 0; attempt < 3; attempt\+\+\) \{\s*if \(!guard\(\)\) \{\s*return undefined;\s*\}/);
      assert.match(download, /await req\.request\(url, opts\);\s*if \(!guard\(\)\) \{\s*return undefined;\s*\}/);
      assert.match(download, /await ImageLoader\.sleep\(150 \+ attempt \* 250\);\s*if \(!guard\(\)\) \{\s*return undefined;\s*\}/);
    }],
  ['VideoDownload 视频队列在每轮调度前校验授权并用初始化代次隔离旧管理器回滚', 'MrdsApp/entry/src/main/ets/service/VideoDownloadService.ets',
    (s) => {
      assert.match(s, /private static authorizationGuard: \(\) => boolean/);
      assert.match(s, /static resumeQueue\(\): void/);
      assert.match(s, /private static pump\(\): void \{\s*if \(VideoDownloadService\.batchPaused \|\| !VideoDownloadService\.isReady\(\) \|\|\s*VideoDownloadService\.manager === null \|\| !VideoDownloadService\.isAuthorized\(\)\)/);
      assert.match(s, /token !== VideoDownloadService\.activeInitToken/);
      assert.match(s, /const currentAttempt: boolean = token === VideoDownloadService\.activeInitToken;/);
      assert.match(s, /const ownsManager: boolean = VideoDownloadService\.manager === null \|\|/);
    }],
  ['AppRuntime 待处理线路快照只在业务 ready 后串行消费且只保留最高序号', 'MrdsApp/entry/src/main/ets/service/AppRuntime.ets',
    (s) => {
      const flush = s.match(/private static flushPendingRouteProbe\(sessionId: number\): void \{[\s\S]*?\n  \}/);
      assert.ok(flush, '未定位 flushPendingRouteProbe');
      assert.match(flush[0], /if \(!AppRuntime\.ready \|\| AppRuntime\.inFlightRouteSequence !== 0\)/);
      assert.match(s, /if \(!AppRuntime\.ready \|\| !AppRuntime\.isSessionAuthorized\(sessionId\) \|\|\s*AppRuntime\.inFlightRouteSequence !== 0\) \{\s*AppRuntime\.queuePendingRoute\(sequence\);/);
      assert.match(s, /AppRuntime\.flushPendingRouteProbe\(AppRuntime\.activeSessionId\);\s*\}\)\.catch/);
      assert.match(s, /HttpClient\.setSessionGuard\(/);
      assert.match(s, /SiteService\.setSessionGuard\(/);
      assert.match(s, /VideoDownloadService\.setAuthorizationGuard\(/);
      assert.match(s, /VideoDownloadService\.resumeQueue\(\);/);
    }],
  ['普通图片加载统一会话授权，按窗口代次隔离 in-flight 并在读盘后复核', 'MrdsApp/entry/src/main/ets/service/ImageLoader.ets',
    (s) => {
      assert.match(s, /private static sessionGuard: \(\) => boolean = \(\): boolean => true;/);
      assert.match(s, /private static sessionEpoch: number = 0;/);
      assert.match(s, /static setSessionGuard\(guard: \(\) => boolean\): void \{[\s\S]*?ImageLoader\.inflight\.clear\(\);/);
      assert.match(s, /static async load\(url: string, targetWidth: number,\s*isActive\?: \(\) => boolean\)/);
      assert.match(s, /const runningKey: string = ImageLoader\.sessionEpoch\.toString\(\) \+ '\|' \+ key;/);
      assert.match(s, /ImageLoader\.loadInternal\(url, targetWidth, key, guard\)/);
      const internal = s.slice(s.indexOf('private static async loadInternal('), s.indexOf('private static async normalize('));
      assert.match(internal, /await ImageLoader\.readDisk\(url\);\s*if \(!guard\(\)\) \{\s*return undefined;\s*\}/);
      assert.match(internal, /await ImageLoader\.download\(url, guard\)/);
    }],
  ['视频任务加载与恢复使用独立快照，校验通过后才提交全局并持久化', 'MrdsApp/entry/src/main/ets/service/VideoDownloadService.ets',
    (s) => {
      assert.match(s, /class DownloadRestoreResult/);
      assert.match(s, /private static async load\(isActive: \(\) => boolean,\s*token: number\): Promise<VideoDownload\[\] \| null>/);
      assert.match(s, /const loadedTasks: VideoDownload\[\] \| null = await VideoDownloadService\.load\(isActive, token\);/);
      assert.match(s, /const restored: DownloadRestoreResult \| null =\s*await VideoDownloadService\.recover\(loadedTasks, mgr, isActive, token\);/);
      assert.match(s, /VideoDownloadService\.tasks = restored\.tasks;/);
      const recover = s.slice(s.indexOf('private static async recover('), s.indexOf('private static refreshLegacyKey('));
      assert.doesNotMatch(recover, /VideoDownloadService\.tasks\.splice|VideoDownloadService\.persist\(|startFinish\(/);
      assert.match(recover, /if \(!valid\(\)\) \{\s*return null;\s*\}/);
    }],
  ['更新检查在 RCP 首次请求、HTTP 回退和实际发送前校验会话与页面 guard', 'MrdsApp/entry/src/main/ets/service/UpdateService.ets',
    (s) => {
      const about = fs.readFileSync(new URL('../MrdsApp/entry/src/main/ets/pages/AboutPage.ets', import.meta.url), 'utf8');
      assert.match(s, /static setSessionGuard\(guard: \(\) => boolean\): void/);
      assert.match(s, /static async latest\(proxy\?: UpdateProxy, isActive\?: \(\) => boolean\)/);
      assert.match(s, /static async viaRcp\(isActive: \(\) => boolean\)/);
      assert.match(s, /static async viaHttp\(proxy: UpdateProxy, isActive: \(\) => boolean\)/);
      assert.match(s, /const response = await session\.fetch\(new rcp\.Request\(RELEASE_API, 'GET', UpdateService\.headers\(\)\)\);\s*if \(!isActive\(\)\)/);
      assert.match(s, /const response: http\.HttpResponse = await request\.request\(RELEASE_API, options\);\s*if \(!isActive\(\)\)/);
      assert.match(s, /viaRcp\(guard\)[\s\S]*?if \(!guard\(\)\) \{\s*throw UpdateService\.aborted\(\);\s*\}[\s\S]*?viaHttp\(useProxy, guard\)/);
      assert.match(s, /static async check\(proxy\?: UpdateProxy, isActive\?: \(\) => boolean\)/);
      assert.match(about, /UpdateService\.check\(proxy, \(\): boolean => !this\.disposed\)/);
    }],
  ['年龄确认写入失败被捕获并显示重试提示，保存期间禁止重复提交', 'MrdsApp/entry/src/main/ets/pages/Index.ets',
    (s) => {
      assert.match(s, /@State ageSaving: boolean = false;/);
      assert.match(s, /@State ageError: string = '';/);
      const confirm = s.match(/private async confirmAge\(\): Promise<void> \{[\s\S]*?\n  \}/);
      assert.ok(confirm, '未定位 confirmAge');
      assert.match(confirm[0], /if \(this\.ageSaving\) \{\s*return;\s*\}/);
      assert.match(confirm[0], /try \{\s*await Store\.setAgeAccepted\(\);\s*\} catch \(e\) \{[\s\S]*?this\.ageError = /);
      assert.match(confirm[0], /finally \{\s*this\.ageSaving = false;\s*\}/);
      assert.match(s, /\.enabled\(!this\.ageSaving\)/);
      assert.match(s, /onClick\(\(\) => \{\s*this\.confirmAge\(\);/);
    }],
  ['业务 Store 的旧数字版本与 ConsentStore 字符串政策版本分键存储', 'MrdsApp/entry/src/main/ets/service/Store.ets',
    (s) => {
      assert.match(s, /AppStorage\.setOrCreate<number>\('legacyPrivacyAcceptedVersion', privacyVersion\);/);
      assert.doesNotMatch(s, /AppStorage\.setOrCreate<number>\('privacyAcceptedVersion'/);
      assert.match(s, /static privacyAcceptedVersion\(\): number \{\s*return AppStorage\.get<number>\('legacyPrivacyAcceptedVersion'\) \?\? 0;/);
      assert.match(s, /AppStorage\.setOrCreate<number>\('legacyPrivacyAcceptedVersion', version\);/);
    }]
  ,['平板响应式断点与窗口级口径：三档 + browseWidth/browseSidePad/centeredPad/heroHeightFor + railBottomClearance', 'MrdsApp/entry/src/main/ets/common/Layout.ets',
    (s) => s.includes('static readonly wideMin: number = 1080;') && s.includes('static readonly wideWidth: number = 1040;') &&
      s.includes('static readonly mediumWidth: number = 800;') && s.includes('static readonly readWidth: number = 800;') &&
      s.includes('static readonly navRailWidth: number = 96;') && s.includes('static readonly railBottomClearance: number = 24;') &&
      s.includes('static centeredPad(width: number, maxWidth: number): number') &&
      s.includes('static browseWidth(width: number, wideMode: boolean): number') &&
      s.includes('static browseSidePad(width: number, wideMode: boolean): number') &&
      s.includes('static heroHeightFor(width: number, wideMode: boolean): number')],
  ['平板宽屏导航：按系统能力恒定分支，每支单一 HdsTabs 动态切 vertical/barPosition（跨 1080vp 不重建页签子树）', 'MrdsApp/entry/src/main/ets/pages/Index.ets',
    (s) => s.includes('if (this.hdsFloatingSupported) {') &&
      assert.match(s, /\.vertical\(this\.wideNav\)/) &&
      assert.match(s, /\.barPosition\(this\.wideNav \? BarPosition\.Start : BarPosition\.End\)/) &&
      assert.match(s, /\.barWidth\(this\.wideNav \? Layout\.navRailWidth : '100%'\)/) &&
      assert.match(s, /\.barBackgroundColor\(this\.wideNav \? C\.ground : Color\.Transparent\)/) &&
      assert.match(s, /\.barFloatingStyle\(this\.wideNav \? undefined : \{/) &&
      (s.match(/HdsTabs\(\{/g) || []).length === 2 &&
      !s.includes('if (this.wideNav) {')],
  ['平板断点口径统一：Index 根列按窗口宽度发布 wideLayout / windowWidthVp，页面不再各自按内容区宽度自判', 'MrdsApp/entry/src/main/ets/pages/Index.ets',
    (s) => s.includes("AppStorage.setOrCreate<number>('windowWidthVp', width);") &&
      s.includes("AppStorage.setOrCreate<boolean>('wideLayout', wide);") &&
      s.includes('if (wide !== this.wideNav) {')],
  ['首页信息流平板形态：窗口级 wideLayout 驱动横向头条/骨架；首帧按侧栏口径播种内容宽', 'MrdsApp/entry/src/main/ets/view/FeedList.ets',
    (s) => s.includes("@StorageProp('wideLayout') @Watch('onWideLayoutChanged') wide: boolean = false;") &&
      s.includes("AppStorage.get<number>('windowWidthVp')") &&
      s.includes('this.sidePad = Layout.browseSidePad(width, this.wide);') &&
      s.includes('this.heroH = Layout.heroHeightFor(width, this.wide);') &&
      s.includes("PostHero({ item: this.items[0], wide: this.wide, heroHeight: this.heroH })") &&
      s.includes("PostRow({ item: item }).reuseId('post-row')")],
  ['头条卡/行卡宽屏：PostRow 直接订阅 AppStorage.wideLayout（避开 LazyForEach 复用节点 @Prop 不更新）；行高走 T.titleLine / T.rowTitleLine', 'MrdsApp/entry/src/main/ets/view/PostCard.ets',
    (s) => s.includes("@StorageProp('wideLayout') wide: boolean = false;") &&
      s.includes('.lineHeight(this.wide ? T.titleLine : T.rowTitleLine)') &&
      s.includes('this.wide ? C.fsHeroWide : C.fsHero') &&
      s.includes('this.wide ? 84 : 64') &&
      s.includes('this.wide ? C.fsTitle : C.fsRowTitle') &&
      s.includes('this.wide ? C.fsLg : C.fsTitle')],
  ['频道固定目录：窗口级 wideLayout 驱动 2/3/4 列，main 的「不是动态排序」口径保留', 'MrdsApp/entry/src/main/ets/view/CategoryTab.ets',
    (s) => s.includes('不是动态排序') && !s.includes('按今日更新排序') &&
      s.includes("@StorageProp('wideLayout') @Watch('onWideLayoutChanged') wideLayout: boolean = false;") &&
      s.includes('Layout.browseSidePad(width, this.wideLayout)') &&
      s.includes('const contentWidth: number = Layout.browseWidth(width, this.wideLayout);') &&
      s.includes('this.gridCols >= 4 ? 72 : 64') && s.includes("return '1fr 1fr 1fr 1fr';")],
  ['搜索推荐词宽屏双列：窗口级 wideLayout 驱动，侧栏模式底部不再保留悬浮栏净空', 'MrdsApp/entry/src/main/ets/view/SearchTab.ets',
    (s) => s.includes("@StorageProp('wideLayout') @Watch('onWideLayoutChanged') wideLayout: boolean = false;") &&
      s.includes(".width(this.wideLayout ? '50%' : '100%')") &&
      s.includes('Layout.browseSidePad(width, this.wideLayout)') &&
      s.includes('Layout.railBottomClearance : Light.tabFloatClearance')],
  ['我的页宽屏双栏：窗口级 wideLayout 驱动双栏与字号；侧栏模式页脚底部净空收敛', 'MrdsApp/entry/src/main/ets/view/MineTab.ets',
    (s) => s.includes("@StorageProp('wideLayout') @Watch('onWideLayoutChanged') wide: boolean = false;") &&
      s.includes('Row({ space: 20 })') && s.includes('.layoutWeight(5)') && s.includes('.layoutWeight(6)') &&
      s.includes('this.wide ? C.fsMastheadWide : C.fsMasthead') && s.includes('Layout.railBottomClearance : Light.tabFloatClearance')],
  ['短视频平板舞台与侧栏净空：≥720vp 收进 600vp 居中竖列；侧栏模式只留 railBottomClearance', 'MrdsApp/entry/src/main/ets/view/ShortVideoTab.ets',
    (s) => s.includes('Layout.shortVideoWidth') && s.includes('this.tabletColumn = Layout.isMedium(width);') &&
      s.includes("@StorageProp('wideLayout') wideLayout: boolean = false;") &&
      s.includes('Layout.railBottomClearance : 56 + 14')],
  ['短视频卡片首帧尺寸按窗口口径与 600vp 舞台播种（侧栏模式下不再用整屏宽建 surface）', 'MrdsApp/entry/src/main/ets/view/ShortVideoCard.ets',
    (s) => s.includes("AppStorage.get<number>('windowWidthVp')") && s.includes('Layout.navRailWidth') &&
      s.includes('contentW >= Layout.compactMax ? Layout.shortVideoWidth : contentW')],
  ['阅读/设置类页面保持 800vp 行宽；详情页加载/错误态也使用 readSidePad 对齐', 'MrdsApp/entry/src/main/ets/pages/DetailPage.ets',
    (s) => {
      const pages = ['DetailPage', 'SettingsPage', 'OfflineVideoPage', 'DiagPage', 'AboutPage', 'PrivacyPage', 'ListPage'];
      const okPages = pages.every((p) =>
        fs.readFileSync(new URL(`../MrdsApp/entry/src/main/ets/pages/${p}.ets`, import.meta.url), 'utf8').includes('Layout.readSidePad(width)'));
      return okPages && s.includes('left: C.pageH + this.sidePad,') && s.includes('right: C.pageH + this.sidePad,');
    }],
  ['详情页头图重设计：顶栏之下的 4:3 圆角封面版画，标题/元信息落到图下地面色（fsDisplay/T.displayLine，最多 3 行）', 'MrdsApp/entry/src/main/ets/pages/DetailPage.ets',
    (s) => s.includes('.aspectRatio(4 / 3)') && !s.includes('.height(400)') && !s.includes('0xB308080A') &&
      !s.includes('alignContent: Alignment.BottomStart') &&
      assert.match(s, /\.padding\(\{ top: 56 \+ this\.getUIContext\(\)\.px2vp\(this\.topAvoid\), left: 0, right: 0, bottom: 18 \}\)/) &&
      assert.match(s, /\.fontSize\(C\.fsDisplay\)[\s\S]{0,200}?\.lineHeight\(T\.displayLine\)/) &&
      s.includes('// 元信息紧跟标题：频道 · 作者 · 日期 · 图数')],
  ['手机端短视频亮背景可读性：文字投影色走 Light.videoTextShadowColor，加载/缓冲态加深色文字底衬', 'MrdsApp/entry/src/main/ets/view/ShortVideoCard.ets',
    (s) => s.includes('Light.videoTextShadowColor') && !s.includes('0xE6000000') &&
      assert.match(s, /LoadingProgress\(\)[\s\S]{0,900}?\.backgroundColor\(Light\.videoTextScrim\)\s*\.borderRadius\(C\.radiusXL\)/) &&
      assert.match(s, /\.width\(52\)\s*\.height\(52\)\s*\.borderRadius\(C\.pill\)\s*\.backgroundColor\(Light\.videoTextScrim\)/)],
  ['手机端播放器：重播标签与加载提示加视频文字底衬，保留 SiteService 引入', 'MrdsApp/entry/src/main/ets/pages/PlayerPage.ets',
    (s) => s.includes("import { SiteService } from '../service/SiteService';") &&
      s.includes("import { C, Light } from '../common/Theme';") &&
      assert.match(s, /Row\(\) \{\s*Text\('重新播放'\)[\s\S]{0,700}?\.backgroundColor\(Light\.videoTextScrim\)\s*\.borderRadius\(C\.pill\)/) &&
      assert.match(s, /Text\(this\.phase === PlayerPhase\.LOADING \? '正在准备视频…' : '缓冲中…'\)[\s\S]{0,600}?\.backgroundColor\(Light\.videoTextScrim\)\s*\.borderRadius\(C\.radiusXL\)/)],
  ['视频/光晕令牌真源：videoTextScrim、videoTextShadowColor、glowFadeClear/glowFadeOpaque 均登记在 Theme.Light', 'MrdsApp/entry/src/main/ets/common/Theme.ets',
    (s) => s.includes("static readonly videoTextScrim: string = '#B3000000';") &&
      s.includes("static readonly videoTextShadowColor: string = '#E6000000';") &&
      s.includes("static readonly glowFadeClear: string = '#000A0A0C';") &&
      s.includes("static readonly glowFadeOpaque: string = '#FF0A0A0C';")],
  ['环境光晕渐隐层改用 Light.glowFadeClear / glowFadeOpaque 令牌（不再新增裸色值）', 'MrdsApp/entry/src/main/ets/view/LightChrome.ets',
    (s) => s.includes('[Light.glowFadeClear, 0.0]') && s.includes('[Light.glowFadeOpaque, 0.72]') &&
      !s.includes('0x000A0A0C') && !s.includes('0xFF0A0A0C')],
  ['字阶行高令牌：T.rowTitleLine 22 / T.titleLine 24 / T.displayLine 32', 'MrdsApp/entry/src/main/ets/common/Theme.ets',
    (s) => s.includes('static readonly rowTitleLine: number = 22;') &&
      s.includes('static readonly titleLine: number = 24;') &&
      s.includes('static readonly displayLine: number = 32;')],
  ['设置页「后台隐私保护」副标单行可容纳，不再折出孤字', 'MrdsApp/entry/src/main/ets/pages/SettingsPage.ets',
    (s) => s.includes('多任务/后台隐藏页面，前台截屏正常') && !s.includes('多任务/后台隐藏页面，前台截屏不受影响')],
  ['隐私合规章节胶囊：选中态为朱砂实心时不叠 COMPONENT_THICK 模糊，避免压暗底色与近黑字对比不足', 'MrdsApp/entry/src/main/ets/pages/PrivacyPage.ets',
    (s) => s.includes('.backgroundBlurStyle(i === this.activeChapter ? BlurStyle.NONE : BlurStyle.COMPONENT_THICK)')],
  ['刊头与标题平板字号令牌：fsMastheadWide 38 / fsHeroWide 26 / fsStatWide 28 / mastheadTrackWide -1.7 / heroLineWide 36', 'MrdsApp/entry/src/main/ets/common/Theme.ets',
    (s) => s.includes('static readonly fsMastheadWide: number = 38;') && s.includes('static readonly fsHeroWide: number = 26;') &&
      s.includes('static readonly fsStatWide: number = 28;') && s.includes('static readonly mastheadTrackWide: number = -1.7;') &&
      s.includes('static readonly heroLineWide: number = 36;')],
  ['刊头组件按 wide 切换大字号与字距；我的页自绘刊头同步', 'MrdsApp/entry/src/main/ets/view/PageMasthead.ets',
    (s) => s.includes('@Prop wide: boolean = false;') && s.includes('this.wide ? C.fsMastheadWide : C.fsMasthead') &&
      s.includes('this.wide ? T.mastheadTrackWide : T.mastheadTrack')]
];
let failed = 0;
for (const [name, file, check] of checks) {
  try {
    const target = new URL(`../${file}`, import.meta.url);
    assert.ok(fs.existsSync(target), `缺少文件 ${file}`);
    const result = check(read(file));
    assert.notEqual(result, false, `契约返回 false：${name}`);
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
