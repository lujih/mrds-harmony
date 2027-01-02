import { HdsNavDestination } from '@kit.UIDesignKit';
import { window, display } from '@kit.ArkUI';
import { AVVolumePanel } from '@kit.AudioKit';
import { common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { PlayerParams } from '../model/Nav';
import { Store } from '../service/Store';
import { SiteService } from '../service/SiteService';
import { C, Light } from '../common/Theme';
import { SymIcon } from '../view/SymIcon';
import { PlayerEngine, PlayerPhase } from '../player/PlayerEngine';
import { PlayerSystemVolumeMonitor } from '../player/PlayerSystemVolumeMonitor';
import { PlayerHud } from '../view/player/PlayerHud';
import { PlayerSettingsSheet } from '../view/player/PlayerSettingsSheet';
import {
  PLAYER_DEFAULT_SPEED_INDEX,
  PLAYER_SCALE_OPTIONS,
  PLAYER_SPEED_OPTIONS,
  clampNumber,
  clampSeekMs,
  formatPlaybackTime,
  gestureSeekTarget,
  msToPercent,
  seekDeltaMs,
  trackRatio
} from '../player/PlayerOptions';
import { Nav } from '../service/Nav';

const PLAYER_BG: string = '#000000';
const AUTO_HIDE_MS: number = 3500;
const HUD_HIDE_MS: number = 1100;
const SEEK_FLASH_MS: number = 1300;
const DOUBLE_TAP_SEEK_MS: number = 10000;
const VOLUME_STEP_FALLBACK_VP: number = 60;
const VOLUME_STEP_MIN_VP: number = 20;
const GLASS_DARK: string = '#6616161A';
const GLASS_MEDIUM: string = '#3316161A';
const GLASS_BORDER: string = '#2EFFFFFF';

/** 仅接收 XComponent 的 surface 生命周期，再交给页面引擎。 */
class PlayerSurfaceController extends XComponentController {
  surfaceCreated: (surfaceId: string) => void = (surfaceId: string): void => {
  };
  surfaceDestroyed: (surfaceId: string) => void = (surfaceId: string): void => {
  };

  onSurfaceCreated(surfaceId: string): void {
    this.surfaceCreated(surfaceId);
  }

  onSurfaceDestroyed(surfaceId: string): void {
    this.surfaceDestroyed(surfaceId);
  }
}

/**
 * 自研全屏视频播放器（AVPlayer + XComponent）。
 *
 * 交互：
 * - 单击画面切换播控显隐；播放中 3.5s 自动隐藏，暂停/拖动/设置面板时保持显示；
 * - 中央播放/暂停/重播；双击左/右两侧快退/快进 10s，双击中央播放暂停；
 * - 进度条：缓冲/已播双轨，点击定位、拖动实时预览时间气泡，松手后精确 seek；
 * - 左侧竖滑调窗口亮度、右侧竖滑调媒体音量；横滑预览目标时间，松手 seek；
 * - 倍速（0.5×–3.0×）与画面比例（适应/铺满/拉伸）底部设置面板；
 * - 屏幕锁定只保留解锁按钮；横屏/竖屏切换由宿主统一管理窗口；返回键先退出全屏。
 */
@Component
export struct PlayerPage {
  incoming: Object = new Object();

  @StorageProp('topAvoid') topAvoid: number = 0;
  @StorageProp('bottomAvoid') bottomAvoid: number = 0;
  @StorageProp('leftAvoid') leftAvoid: number = 0;
  @StorageProp('rightAvoid') rightAvoid: number = 0;

  @State phase: string = PlayerPhase.LOADING;
  @State positionMs: number = 0;
  @State durationMs: number = 0;
  @State bufferedPercent: number = 0;
  @State isBuffering: boolean = false;
  @State ended: boolean = false;
  @State errorMessage: string = '';
  @State speedIndex: number = PLAYER_DEFAULT_SPEED_INDEX;
  @State temporaryBoostActive: boolean = false;
  @State scaleIndex: number = 0;
  @State volumeValue: number = 1;
  @State muted: boolean = false;
  @State videoWidth: number = 0;
  @State videoHeight: number = 0;

  @State controlsVisible: boolean = true;
  @State locked: boolean = false;
  @State panelOpen: boolean = false;
  @State isLandscape: boolean = false;
  @State guideVisible: boolean = false;

  @State isScrubbing: boolean = false;
  @State scrubMs: number = 0;
  @State progressWidth: number = 0;

  @State hudVisible: boolean = false;
  @State hudKind: string = 'volume';
  @State hudTitle: string = '';
  @State hudSubtitle: string = '';
  @State hudPercent: number = 0;
  @State systemVolumePercent: number = 0;
  @State systemVolumeMuted: boolean = false;
  @State systemVolumeLevel: number = 0;

  private uiContext: UIContext | null = null;
  private engine: PlayerEngine | null = null;
  private systemVolumeMonitor: PlayerSystemVolumeMonitor | null = null;
  private systemVolumeMin: number = 0;
  private systemVolumeMax: number = 15;
  private lastAudibleSystemLevel: number = -1;
  private surfaceController: PlayerSurfaceController = new PlayerSurfaceController();
  private title: string = '';
  private url: string = '';
  private videoDir: string = '';
  private itemId: string = '';
  private resumeId: string = '';
  private startMs: number = 0;
  private disposed: boolean = false;
  /** 在线地址时效签名过期时，用于重新解析最新视频地址的帖子页 URL 与视频序号。 */
  private pageUrl: string = '';
  private videoIndex: number = 0;
  private onlineUrlRefreshing: boolean = false;
  private onlineUrlRefreshed: boolean = false;

  private win: window.Window | null = null;
  private windowReady: Promise<void> = Promise.resolve();
  private windowOp: Promise<void> = Promise.resolve();
  private restoreStarted: boolean = false;
  private baselineLayoutFullScreen: boolean = true;
  private baselineBrightness: number = -1;
  private baselineKeepScreenOn: boolean = false;
  private baselineOrientation: window.Orientation = window.Orientation.UNSPECIFIED;
  private brightnessLevel: number = 0.5;
  private brightnessTarget: number = 0.5;
  private brightnessAppliedAt: number = 0;
  private brightnessThrottleTimer: number = -1;
  private brightnessInFlight: boolean = false;
  private brightnessPending: boolean = false;
  private brightnessApplyPromise: Promise<void> | null = null;
  private brightnessFollowsSystem: boolean = true;

  private hideTimer: number = -1;
  private hudTimer: number = -1;
  private tickTimer: number = -1;
  private lastSaveAt: number = 0;
  private lastTickSavePos: number = 0;
  private completionSaved: boolean = false;
  private wasPlaying: boolean = false;
  private lastPhase: string = PlayerPhase.LOADING;
  private lastToggleAt: number = 0;
  @State sliderDragging: boolean = false;

  @State viewWidth: number = 0;
  @State viewHeight: number = 0;
  private panStartX: number = 0;
  private panStartY: number = 0;
  private panMode: string = '';
  private panStartPosition: number = 0;
  private panStartVolume: number = 1;
  private panStartBrightness: number = 0.5;
  private appliedVolumeSteps: number = 0;
  private volumeStepLength: number = VOLUME_STEP_FALLBACK_VP;
  private panResumeAfter: boolean = false;
  private panOptions: PanGestureOptions = new PanGestureOptions({ direction: PanDirection.All, distance: 6 });

  aboutToAppear(): void {
    this.disposed = false;
    this.restoreStarted = false;
    this.locked = false;
    this.temporaryBoostActive = false;
    this.panelOpen = false;
    this.guideVisible = !Store.playerGuideSeen();
    this.controlsVisible = true;
    this.hudVisible = false;
    this.isLandscape = false;
    this.isScrubbing = false;
    this.sliderDragging = false;
    this.phase = PlayerPhase.LOADING;
    this.lastPhase = PlayerPhase.LOADING;
    this.wasPlaying = false;
    this.lastToggleAt = 0;
    this.completionSaved = false;
    this.lastSaveAt = 0;
    this.lastTickSavePos = 0;
    this.uiContext = this.getUIContext();
    const params: PlayerParams = this.incoming as PlayerParams;
    if (params !== undefined && params !== null) {
      this.url = params.url ?? '';
      this.videoDir = params.videoDir ?? '';
      this.title = params.title ?? '';
      this.itemId = params.id ?? '';
      this.resumeId = params.resumeId !== undefined && params.resumeId.length > 0 ? params.resumeId : this.itemId;
      this.startMs = params.startMs ?? 0;
      this.pageUrl = params.pageUrl ?? '';
      this.videoIndex = params.videoIndex ?? 0;
    }
    this.surfaceController.surfaceCreated = (surfaceId: string): void => {
      this.engine?.attachSurface(surfaceId);
    };
    this.surfaceController.surfaceDestroyed = (surfaceId: string): void => {
      this.engine?.detachSurface(surfaceId);
    };
    this.engine = new PlayerEngine((): void => {
      this.syncFromEngine();
    });
    this.systemVolumePercent = 0;
    this.systemVolumeMuted = false;
    this.systemVolumeLevel = 0;
    this.lastAudibleSystemLevel = -1;
    this.systemVolumeMonitor = new PlayerSystemVolumeMonitor((percent: number, level: number, minLevel: number,
      maxLevel: number, updateUi: boolean): void => {
      this.onSystemVolumeChanged(percent, level, minLevel, maxLevel, updateUi);
    });
    this.systemVolumeMonitor.initialize();
    this.windowReady = this.prepareWindow();
    this.startSaveTicker();
    this.engine.start(this.url, this.startMs, this.videoDir);
    this.scheduleHide();
  }

  aboutToDisappear(): void {
    if (this.disposed) {
      return;
    }
    this.disposed = true;
    this.clearHideTimer();
    this.clearHudTimer();
    this.clearBrightnessTimer();
    if (this.tickTimer >= 0) {
      clearInterval(this.tickTimer);
      this.tickTimer = -1;
    }
    this.saveFinalResume();
    const monitor: PlayerSystemVolumeMonitor | null = this.systemVolumeMonitor;
    this.systemVolumeMonitor = null;
    if (monitor !== null) {
      monitor.release();
    }
    const e: PlayerEngine | null = this.engine;
    if (e !== null) {
      e.release();
    }
    this.restoreWindowBaseline();
  }

  // ---------------------------------------------------------------------------
  // 引擎 → 页面状态
  // ---------------------------------------------------------------------------

  private syncFromEngine(): void {
    const e: PlayerEngine | null = this.engine;
    if (this.disposed || e === null) {
      return;
    }
    const nextPhase: string = e.getPhase();
    const prevPhase: string = this.lastPhase;
    const playing: boolean = e.isPlaying();
    if (this.phase !== nextPhase) {
      this.phase = nextPhase;
    }
    if (this.positionMs !== e.getPositionMs() && !this.isScrubbing) {
      this.positionMs = e.getPositionMs();
    }
    if (this.durationMs !== e.getDurationMs()) {
      this.durationMs = e.getDurationMs();
    }
    if (this.bufferedPercent !== e.getBufferedPercent()) {
      this.bufferedPercent = e.getBufferedPercent();
    }
    if (this.isBuffering !== e.isBuffering()) {
      this.isBuffering = e.isBuffering();
    }
    if (this.ended !== e.isEnded()) {
      this.ended = e.isEnded();
    }
    if (this.speedIndex !== e.getSpeedIndex()) {
      this.speedIndex = e.getSpeedIndex();
    }
    if (this.scaleIndex !== e.getScaleIndex()) {
      this.scaleIndex = e.getScaleIndex();
    }
    // 音量手势进行中只更新本地 UI 目标；结束才一次性写入 AVPlayer，不能被周期性 sync 覆盖。
    if (this.panMode !== 'volume') {
      if (this.volumeValue !== e.getVolume()) {
        this.volumeValue = e.getVolume();
      }
      if (this.muted !== e.isMuted()) {
        this.muted = e.isMuted();
      }
    }
    if (this.videoWidth !== e.getVideoWidth() || this.videoHeight !== e.getVideoHeight()) {
      this.videoWidth = e.getVideoWidth();
      this.videoHeight = e.getVideoHeight();
    }
    const err: string = e.getErrorMessage();
    if (this.errorMessage !== err) {
      this.errorMessage = err;
    }

    if (nextPhase !== prevPhase) {
      this.lastPhase = nextPhase;
      this.onPhaseTransition(prevPhase, nextPhase);
    }
    if (this.temporaryBoostActive && (nextPhase !== PlayerPhase.PLAYING || this.isBuffering || this.ended)) {
      this.endTemporarySpeedBoost();
    }
    if (playing && !this.isScrubbing && !this.locked && !this.panelOpen && this.controlsVisible &&
      this.hideTimer < 0 && nextPhase === PlayerPhase.PLAYING) {
      this.scheduleHide();
    }
    if (this.wasPlaying && !playing) {
      if (nextPhase === PlayerPhase.PAUSED) {
        this.persistPosition(false);
      }
    }
    this.wasPlaying = playing;
  }

  private onPhaseTransition(previous: string, next: string): void {
    if (this.disposed) {
      return;
    }
    if (next === PlayerPhase.ERROR) {
      this.clearHideTimer();
      this.controlsVisible = true;
      this.panelOpen = false;
      this.isScrubbing = false;
      this.sliderDragging = false;
      this.engine?.setScrubbing(false);
      this.refreshOnlineUrlOnce();
      return;
    }
    if (next === PlayerPhase.ENDED) {
      this.clearHideTimer();
      this.controlsVisible = true;
      this.isScrubbing = false;
      this.sliderDragging = false;
      this.engine?.setScrubbing(false);
      if (!this.completionSaved) {
        this.completionSaved = true;
        this.saveResumeValue(0);
      }
      return;
    }
    if (next === PlayerPhase.PAUSED) {
      if (previous === PlayerPhase.PLAYING) {
        this.persistPosition(false);
      }
      this.clearHideTimer();
      if (!this.locked) {
        this.controlsVisible = true;
      }
      return;
    }
    if (next === PlayerPhase.PLAYING) {
      this.onlineUrlRefreshed = false;
      this.scheduleHide();
    } else if (next === PlayerPhase.LOADING) {
      this.clearHideTimer();
      this.controlsVisible = true;
    }
  }

  // ---------------------------------------------------------------------------
  // 续播持久化
  // ---------------------------------------------------------------------------

  private startSaveTicker(): void {
    if (this.tickTimer >= 0) {
      return;
    }
    this.tickTimer = setInterval((): void => {
      if (this.disposed) {
        return;
      }
      const e: PlayerEngine | null = this.engine;
      if (e === null || !e.isPlaying()) {
        return;
      }
      const now: number = Date.now();
      if (now - this.lastSaveAt >= 5000) {
        this.persistPosition(false);
      }
    }, 500);
  }

  private resumeCandidate(): number {
    const e: PlayerEngine | null = this.engine;
    if (e === null || this.itemId.length === 0) {
      return 0;
    }
    if (e.isEnded() || this.ended) {
      return 0;
    }
    const pos: number = e.getPositionMs();
    const duration: number = e.getDurationMs();
    if (!Number.isFinite(pos) || pos < 1000) {
      return 0;
    }
    if (duration > 0 && pos >= duration - 1500) {
      return 0;
    }
    return Math.round(pos);
  }

  private saveResumeValue(ms: number): void {
    if (this.resumeId.length === 0) {
      return;
    }
    Store.saveResume(this.resumeId, ms).catch((): void => {
    });
  }

  private persistPosition(finalSave: boolean): void {
    if (this.itemId.length === 0 || this.engine === null) {
      return;
    }
    const value: number = this.resumeCandidate();
    if (value === 0 && !finalSave) {
      return;
    }
    if (!finalSave && Math.abs(value - this.lastTickSavePos) < 1500) {
      return;
    }
    this.lastSaveAt = Date.now();
    this.lastTickSavePos = value;
    this.saveResumeValue(value);
  }

  private saveFinalResume(): void {
    if (this.itemId.length === 0) {
      return;
    }
    const value: number = this.resumeCandidate();
    this.saveResumeValue(value);
    AppStorage.setOrCreate<string>('playerLastId', this.resumeId);
    AppStorage.setOrCreate<number>('playerLastPos', value);
    AppStorage.setOrCreate<number>('playerClosed', Date.now());
  }

  // ---------------------------------------------------------------------------
  // 窗口基线 / 横竖屏 / 亮度 / 常亮
  // ---------------------------------------------------------------------------

  private async prepareWindow(): Promise<void> {
    try {
      const ctx: common.UIAbilityContext | undefined = this.uiContext?.getHostContext() as common.UIAbilityContext;
      if (ctx === undefined || ctx === null) {
        return;
      }
      const win: window.Window = await window.getLastWindow(ctx);
      this.win = win;
      const props: window.WindowProperties = win.getWindowProperties();
      this.baselineLayoutFullScreen = props.isLayoutFullScreen;
      this.baselineBrightness = props.brightness;
      this.baselineKeepScreenOn = props.isKeepScreenOn;
      // 页面挂载即保持常亮（包括加载、缓冲、暂停与结束态），直到本页销毁恢复宿主基线。
      try {
        await win.setWindowKeepScreenOn(true);
        console.info('[MrdsPlayerUi] keepScreenOn=true mounted');
      } catch (e) {
        console.warn('[MrdsPlayerUi] keepScreenOn enable failed');
      }
      this.brightnessFollowsSystem = this.baselineBrightness < 0 || this.baselineBrightness > 1;
      const savedBrightness: number | undefined = AppStorage.get<number>('videoBrightness');
      const hasSaved: boolean = savedBrightness !== undefined && savedBrightness !== null &&
        Number.isFinite(savedBrightness);
      let brightnessWindowOwned: boolean = true;
      if (hasSaved) {
        this.brightnessTarget = clampNumber(savedBrightness as number, 0.01, 1);
        this.brightnessLevel = this.brightnessTarget;
        await win.setWindowBrightness(this.brightnessTarget);
        console.info('[MrdsPlayerUi] brightness restored cached=' + this.brightnessTarget.toFixed(4));
      } else if (!this.brightnessFollowsSystem) {
        this.brightnessTarget = clampNumber(this.baselineBrightness, 0.01, 1);
        this.brightnessLevel = this.brightnessTarget;
        console.info('[MrdsPlayerUi] brightness init window=' + this.brightnessTarget.toFixed(4));
      } else {
        const displayBrightness: number | null = this.readDisplayBrightnessPosition();
        this.brightnessTarget = displayBrightness !== null ? clampNumber(displayBrightness, 0.01, 1) : 0.5;
        this.brightnessLevel = this.brightnessTarget;
        if (displayBrightness !== null) {
          await win.setWindowBrightness(this.brightnessTarget);
          console.info('[MrdsPlayerUi] brightness init from system display=' + this.brightnessTarget.toFixed(4));
        } else {
          // API20~25 老设备：亮度位置查询不可用时保持跟随系统，不在进页时强制写50%。
          brightnessWindowOwned = false;
          console.info('[MrdsPlayerUi] brightness legacy fallback: follow system until gesture');
        }
      }
      this.brightnessFollowsSystem = !brightnessWindowOwned;
      try {
        this.baselineOrientation = win.getPreferredOrientation();
      } catch (e) {
        this.baselineOrientation = window.Orientation.UNSPECIFIED;
      }
    } catch (e) {
      console.warn('[MrdsPlayer] window baseline unavailable');
    }
  }

  private queueWindowMode(landscape: boolean): void {
    const runOp = (): Promise<void> => this.applyWindowModeInternal(landscape);
    this.windowOp = this.windowOp.then(runOp, runOp);
  }

  private async applyWindowModeInternal(landscape: boolean): Promise<void> {
    await this.windowReady;
    const win: window.Window | null = this.win;
    if (win === null) {
      return;
    }
    try {
      if (landscape) {
        await win.setWindowLayoutFullScreen(true);
        await win.setWindowSystemBarEnable([]);
        await win.setPreferredOrientation(window.Orientation.LANDSCAPE);
      } else {
        await win.setPreferredOrientation(window.Orientation.PORTRAIT);
        await win.setWindowSystemBarEnable(['status', 'navigation']);
        await win.setWindowSystemBarProperties(PlayerPage.transparentBars());
        await win.setWindowLayoutFullScreen(this.baselineLayoutFullScreen);
      }
    } catch (e) {
      console.warn('[MrdsPlayer] window mode change failed');
    }
  }

  private static transparentBars(): window.SystemBarProperties {
    const props: window.SystemBarProperties = {
      statusBarColor: '#00000000',
      statusBarContentColor: '#FFFFFF',
      navigationBarColor: '#00000000',
      navigationBarContentColor: '#FFFFFF'
    };
    return props;
  }

  private async restoreWindowBaseline(): Promise<void> {
    if (this.restoreStarted) {
      return;
    }
    this.restoreStarted = true;
    await this.windowReady;
    await this.windowOp.catch((): void => {
    });
    const pendingBrightness: Promise<void> | null = this.brightnessApplyPromise;
    if (pendingBrightness !== null) {
      await pendingBrightness.catch((): void => {
      });
    }
    const win: window.Window | null = this.win;
    if (win === null) {
      return;
    }
    try {
      await win.setPreferredOrientation(this.baselineOrientation);
      await win.setWindowSystemBarEnable(['status', 'navigation']);
      await win.setWindowSystemBarProperties(PlayerPage.transparentBars());
      await win.setWindowLayoutFullScreen(this.baselineLayoutFullScreen);
      // 退出播放页必须交还系统亮度；固定写 -1，避免显式窗口亮度残留影响其他页面。
      await win.setWindowBrightness(-1);
      await win.setWindowKeepScreenOn(this.baselineKeepScreenOn);
      console.info('[MrdsPlayerUi] window restored brightness=-1 keepScreenOn=' + String(this.baselineKeepScreenOn));
    } catch (e) {
      console.warn('[MrdsPlayer] window restore failed');
    }
  }

  private readDisplayBrightnessPosition(): number | null {
    if (deviceInfo.sdkApiVersion < 22) {
      return null;
    }
    try {
      const defaultDisplay: display.Display = display.getDefaultDisplaySync();
      const info: display.BrightnessInfo = display.getBrightnessInfo(defaultDisplay.id);
      if (info !== undefined && info !== null && typeof info.brightnessPosition === 'number' &&
        Number.isFinite(info.brightnessPosition)) {
        return clampNumber(info.brightnessPosition, 0, 1);
      }
    } catch (e) {
      console.warn('[MrdsPlayerUi] display brightness info unavailable');
    }
    return null;
  }

  private clearBrightnessTimer(): void {
    if (this.brightnessThrottleTimer >= 0) {
      clearTimeout(this.brightnessThrottleTimer);
      this.brightnessThrottleTimer = -1;
    }
  }

  private applyBrightness(level: number): void {
    this.brightnessTarget = clampNumber(level, 0.01, 1);
    this.brightnessLevel = this.brightnessTarget;
    this.requestBrightnessApply(false);
  }

  /** 亮度手势结束：立即补齐最后一个值，保证显示值与窗口实际生效值一致。 */
  private flushBrightness(): void {
    this.requestBrightnessApply(true);
  }

  private requestBrightnessApply(immediate: boolean): void {
    if (this.disposed || this.win === null) {
      return;
    }
    if (this.brightnessThrottleTimer >= 0) {
      if (!immediate) {
        return;
      }
      this.clearBrightnessTimer();
    }
    if (this.brightnessInFlight) {
      this.brightnessPending = true;
      return;
    }
    const elapsed: number = Date.now() - this.brightnessAppliedAt;
    const delay: number = immediate ? 0 : Math.max(0, 70 - elapsed);
    if (delay > 0) {
      this.brightnessThrottleTimer = setTimeout((): void => {
        this.brightnessThrottleTimer = -1;
        this.dispatchBrightness();
      }, delay);
      return;
    }
    this.dispatchBrightness();
  }

  private dispatchBrightness(): void {
    const win: window.Window | null = this.win;
    if (this.disposed || win === null) {
      return;
    }
    if (this.brightnessInFlight) {
      this.brightnessPending = true;
      return;
    }
    this.brightnessInFlight = true;
    this.brightnessPending = false;
    this.brightnessAppliedAt = Date.now();
    this.brightnessFollowsSystem = false;
    const target: number = this.brightnessTarget;
    try {
      const operation: Promise<void> = win.setWindowBrightness(target);
      this.brightnessApplyPromise = operation;
      operation.then((): void => {
        this.brightnessInFlight = false;
        if (this.brightnessApplyPromise === operation) {
          this.brightnessApplyPromise = null;
        }
        if (this.disposed) {
          return;
        }
        if (this.brightnessPending || Math.abs(this.brightnessTarget - target) >= 0.0001) {
          this.brightnessPending = false;
          this.dispatchBrightness();
        } else {
          let windowValue: number = -1;
          try {
            windowValue = win.getWindowProperties().brightness;
          } catch (e) {
          }
          console.info('[MrdsPlayerUi] brightness applied=' + target.toFixed(4) +
            ' window=' + windowValue.toFixed(4));
        }
      }).catch((): void => {
        this.brightnessInFlight = false;
        this.brightnessPending = false;
        if (this.brightnessApplyPromise === operation) {
          this.brightnessApplyPromise = null;
        }
        this.brightnessFollowsSystem = true;
        if (!this.disposed && this.panMode !== 'brightness') {
          const actual: number | null = this.readDisplayBrightnessPosition();
          if (actual !== null) {
            this.brightnessLevel = actual;
            this.brightnessTarget = actual;
          }
        }
      });
    } catch (e) {
      this.brightnessInFlight = false;
      this.brightnessPending = false;
      this.brightnessApplyPromise = null;
      this.brightnessFollowsSystem = true;
    }
  }

  private toggleOrientation(): void {
    if (this.locked || this.panelOpen) {
      return;
    }
    this.isLandscape = !this.isLandscape;
    this.queueWindowMode(this.isLandscape);
    this.bumpControls();
  }

  private leavePage(): void {
    if (this.disposed) {
      return;
    }
    this.clearHideTimer();
    Nav.pop();
  }

  // ---------------------------------------------------------------------------
  // 自动隐藏 / HUD
  // ---------------------------------------------------------------------------

  private clearHideTimer(): void {
    if (this.hideTimer >= 0) {
      clearTimeout(this.hideTimer);
      this.hideTimer = -1;
    }
  }

  private scheduleHide(): void {
    this.clearHideTimer();
    if (this.disposed || this.locked || this.panelOpen || this.isScrubbing || this.phase !== PlayerPhase.PLAYING ||
      this.engine === null || !this.engine.isPlaying()) {
      return;
    }
    this.hideTimer = setTimeout((): void => {
      this.hideTimer = -1;
      if (this.disposed || this.locked || this.panelOpen || this.isScrubbing || this.phase !== PlayerPhase.PLAYING) {
        return;
      }
      if (this.engine !== null && this.engine.isPlaying()) {
        this.controlsVisible = false;
      }
    }, AUTO_HIDE_MS);
  }

  private bumpControls(): void {
    if (this.disposed || this.locked) {
      return;
    }
    this.controlsVisible = true;
    this.scheduleHide();
  }

  private clearHudTimer(): void {
    if (this.hudTimer >= 0) {
      clearTimeout(this.hudTimer);
      this.hudTimer = -1;
    }
  }

  private showHud(kind: string, title: string, subtitle: string, percent: number, duration: number): void {
    this.clearHudTimer();
    this.hudKind = kind;
    this.hudTitle = title;
    this.hudSubtitle = subtitle;
    this.hudPercent = percent;
    this.hudVisible = true;
    this.hudTimer = setTimeout((): void => {
      this.hudTimer = -1;
      this.hudVisible = false;
    }, duration);
  }

  // ---------------------------------------------------------------------------
  // 播控动作
  // ---------------------------------------------------------------------------

  private onBackgroundTap(): void {
    if (this.locked || this.panelOpen) {
      return;
    }
    if (this.phase === PlayerPhase.ERROR) {
      this.controlsVisible = true;
      return;
    }
    if (this.controlsVisible) {
      this.clearHideTimer();
      this.controlsVisible = false;
    } else {
      this.controlsVisible = true;
      this.scheduleHide();
    }
  }

  private togglePlayback(): void {
    if (this.engine === null) {
      return;
    }
    const now: number = Date.now();
    if (now - this.lastToggleAt < 350) {
      return;
    }
    this.lastToggleAt = now;
    this.completionSaved = false;
    this.engine.togglePlay();
    if (!this.locked) {
      this.controlsVisible = true;
      this.scheduleHide();
    }
  }

  private replayVideo(): void {
    if (this.engine === null) {
      return;
    }
    this.completionSaved = false;
    this.engine.replay();
    this.bumpControls();
  }

  private retryVideo(): void {
    if (this.engine === null) {
      return;
    }
    this.controlsVisible = true;
    this.engine.retry();
  }

  /**
   * 在线播放失败（常见为 m3u8 时效签名过期）时，重新请求详情页取最新视频地址并以新地址重试一次。
   * 离线播放或拿不到新地址时保持原来的错误态，不自动循环重试。
   */
  private refreshOnlineUrlOnce(): void {
    if (this.disposed || this.videoDir.length > 0 || this.pageUrl.length === 0 ||
      this.onlineUrlRefreshing || this.onlineUrlRefreshed) {
      return;
    }
    this.onlineUrlRefreshing = true;
    this.onlineUrlRefreshed = true;
    SiteService.loadVideoUrls(this.pageUrl).then((urls: string[]): void => {
      this.onlineUrlRefreshing = false;
      if (this.disposed || urls.length === 0) {
        return;
      }
      let next: string = urls[0];
      if (this.videoIndex >= 0 && this.videoIndex < urls.length) {
        next = urls[this.videoIndex];
      }
      const e: PlayerEngine | null = this.engine;
      if (next.length === 0 || e === null || next === this.url) {
        return;
      }
      this.url = next;
      this.errorMessage = '';
      e.retryWithUrl(next);
    }).catch((): void => {
      this.onlineUrlRefreshing = false;
    });
  }

  private toggleLock(): void {
    this.locked = !this.locked;
    this.clearHideTimer();
    if (this.locked) {
      this.panelOpen = false;
      this.controlsVisible = false;
      try {
        this.getUIContext().getPromptAction().showToast({ message: '屏幕已锁定，点击左侧锁按钮解锁', duration: 1600 });
      } catch (e) {
      }
    } else {
      this.controlsVisible = true;
      this.scheduleHide();
    }
  }

  private openSettings(): void {
    if (this.locked) {
      return;
    }
    this.panelOpen = true;
    this.controlsVisible = true;
    this.clearHideTimer();
  }

  private closeSettings(): void {
    this.panelOpen = false;
  }

  /** bindSheet 完全收起后恢复自动隐藏计时（用户点关闭、侧滑返回、点外部遮罩都会走到这里）。 */
  private onSettingsSheetDisappeared(): void {
    if (this.disposed) {
      return;
    }
    this.panelOpen = false;
    this.scheduleHide();
  }

  /** 横屏且窗口宽度大于 600vp 时用侧边半模态，把主要画面留在左侧。 */
  private settingsAsSide(): boolean {
    return this.isLandscape && this.viewWidth > 600;
  }

  private onSpeedSelected(index: number): void {
    if (this.engine === null || index < 0 || index >= PLAYER_SPEED_OPTIONS.length) {
      return;
    }
    if (this.temporaryBoostActive) {
      this.endTemporarySpeedBoost();
    }
    this.engine.setSpeedByIndex(index);
    this.syncFromEngine();
  }

  /** 长按500ms：临时切至固定的2.0×枚举倍速，不改写用户选择的倍速。 */
  private beginTemporarySpeedBoost(): void {
    if (this.disposed || this.temporaryBoostActive || this.engine === null || this.locked || this.panelOpen ||
      this.phase !== PlayerPhase.PLAYING || this.isBuffering || this.ended) {
      return;
    }
    let boostIndex: number = -1;
    for (let i = 0; i < PLAYER_SPEED_OPTIONS.length; i++) {
      if (PLAYER_SPEED_OPTIONS[i].label === '2.0×') {
        boostIndex = i;
        break;
      }
    }
    if (boostIndex < 0 || !this.engine.setTemporarySpeedByIndex(boostIndex)) {
      return;
    }
    this.temporaryBoostActive = true;
    this.clearHideTimer();
    this.controlsVisible = false;
    this.showHud('speed', '2.0×', '长按倍速中', 0, 3600000);
  }

  /** 正常抬手 onActionEnd 与被打断 onActionCancel 共用：恢复用户原选倍速并收起提示。 */
  private endTemporarySpeedBoost(): void {
    if (!this.temporaryBoostActive) {
      return;
    }
    this.temporaryBoostActive = false;
    this.engine?.restoreUserSpeed();
    if (this.hudKind === 'speed') {
      this.clearHudTimer();
      if (this.hudVisible) {
        this.hudVisible = false;
      }
    }
  }

  private onScaleSelected(index: number): void {
    if (this.engine === null || index < 0 || index >= PLAYER_SCALE_OPTIONS.length) {
      return;
    }
    this.engine.setScaleByIndex(index);
    this.syncFromEngine();
  }

  /** 底部扬声器按钮：经隐藏的 AVVolumePanel 真实切换系统媒体静音，恢复时回到上次可听档位。 */
  private toggleSystemMute(): void {
    const minLevel: number = this.systemVolumeMin;
    const maxLevel: number = Math.max(minLevel + 1, this.systemVolumeMax);
    const span: number = Math.max(1, maxLevel - minLevel);
    let target: number = minLevel;
    if (this.systemVolumeLevel <= minLevel) {
      target = this.lastAudibleSystemLevel > minLevel ? this.lastAudibleSystemLevel :
        minLevel + Math.max(1, Math.round(span / 2));
    } else {
      this.lastAudibleSystemLevel = this.systemVolumeLevel;
      target = minLevel;
    }
    target = clampNumber(target, minLevel, maxLevel);
    // 隐藏 AVVolumePanel 在页面存续期间持续挂载，直接更新绑定档位即可由系统真实写入。
    this.systemVolumeLevel = target;
    this.systemVolumeMuted = target <= minLevel;
    this.systemVolumePercent = (target - minLevel) / span;
    this.showHud('volume', '', this.systemVolumeMuted ? '已静音' : '系统音量', this.systemVolumePercent * 100, HUD_HIDE_MS);
    console.info('[MrdsPlayerUi] system mute toggle target=' + target.toString() + '/' + maxLevel.toString() +
      ' restoreCache=' + this.lastAudibleSystemLevel.toString());
    this.bumpControls();
  }

  /** 系统媒体音量回调：来源为 AVVolumePanel / 硬件音量键 / 控制中心，同步档位与自定义 HUD。 */
  private onSystemVolumeChanged(percent: number, level: number, minLevel: number, maxLevel: number,
    updateUi: boolean): void {
    if (this.disposed) {
      return;
    }
    const nextPercent: number = clampNumber(percent, 0, 1);
    this.systemVolumeMin = minLevel;
    this.systemVolumeMax = maxLevel;
    if (level > minLevel) {
      this.lastAudibleSystemLevel = level;
    }
    if (this.systemVolumeLevel !== level) {
      this.systemVolumeLevel = level;
    }
    if (Math.abs(nextPercent - this.systemVolumePercent) >= 0.0001) {
      this.systemVolumePercent = nextPercent;
    }
    const nextMuted: boolean = level <= minLevel;
    if (this.systemVolumeMuted !== nextMuted) {
      this.systemVolumeMuted = nextMuted;
    }
    if (updateUi && !this.disposed) {
      // updateUi=true 表示系统将显示原生音量条（如物理按键）；隐藏自定义 HUD，避免双条叠加。
      if (this.hudVisible && this.hudKind === 'volume') {
        this.clearHudTimer();
        this.hudVisible = false;
      }
    }
    // 系统音量路线：只同步系统档位状态，不调用 AVPlayer.setVolume 叠加增益。
  }


  // ---------------------------------------------------------------------------
  // 进度条
  // ---------------------------------------------------------------------------

  private displayPositionMs(): number {
    return this.isScrubbing ? this.scrubMs : this.positionMs;
  }

  private currentTimeText(): string {
    return formatPlaybackTime(this.displayPositionMs());
  }

  private durationText(): string {
    return formatPlaybackTime(this.durationMs);
  }

  private playedPercent(): number {
    return msToPercent(this.displayPositionMs(), this.durationMs);
  }

  private thumbCenterX(): number {
    const width: number = this.progressWidth;
    if (width <= 14) {
      return 0;
    }
    return 7 + trackRatio(this.displayPositionMs(), this.durationMs) * (width - 14);
  }

  private playedTrackWidth(): number {
    return this.thumbCenterX();
  }

  private bufferedTrackWidth(): number {
    const width: number = this.progressWidth;
    if (width <= 14) {
      return 0;
    }
    const percent: number = Math.max(this.bufferedPercent, this.playedPercent());
    return 7 + clampNumber(percent, 0, 100) / 100 * (width - 14);
  }

  private sliderEnabled(): boolean {
    return this.durationMs > 0 && !this.locked && !this.panelOpen && this.phase !== PlayerPhase.ERROR &&
      this.phase !== PlayerPhase.LOADING;
  }

  private bubbleX(): number {
    const width: number = this.progressWidth;
    if (width <= 0) {
      return 0;
    }
    return clampNumber(this.thumbCenterX() - 34, 0, Math.max(0, width - 68));
  }

  private msFromSeekX(x: number): number {
    const width: number = this.progressWidth;
    if (width <= 14 || this.durationMs <= 0) {
      return 0;
    }
    const fraction: number = clampNumber((x - 7) / (width - 14), 0, 1);
    return fraction * this.durationMs;
  }

  private onSeekTouch(event: TouchEvent): void {
    if (!this.sliderEnabled()) {
      return;
    }
    if (event.touches.length === 0 && event.changedTouches.length === 0) {
      return;
    }
    const localX: number = event.touches.length > 0 ? event.touches[0].x : event.changedTouches[0].x;
    const targetMs: number = this.msFromSeekX(localX);
    if (event.type === TouchType.Down) {
      this.beginSliderDrag(targetMs);
    } else if (event.type === TouchType.Move) {
      if (this.isScrubbing) {
        this.updateSliderDrag(targetMs);
      }
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (this.isScrubbing) {
        this.finishSliderDrag(targetMs);
      }
    }
  }

  private beginSliderDrag(ms: number): void {
    if (this.engine === null || this.durationMs <= 0) {
      return;
    }
    this.clearHideTimer();
    this.controlsVisible = true;
    this.sliderDragging = true;
    this.isScrubbing = true;
    this.scrubMs = clampSeekMs(ms, this.durationMs);
    this.panResumeAfter = this.engine.isPlaying() || this.engine.isEnded();
    this.engine.setScrubbing(true);
    this.engine.pause();
  }

  private updateSliderDrag(ms: number): void {
    if (!this.isScrubbing) {
      return;
    }
    this.scrubMs = clampSeekMs(ms, this.durationMs);
  }

  private finishSliderDrag(ms: number): void {
    if (!this.isScrubbing || this.engine === null) {
      return;
    }
    const target: number = clampSeekMs(ms, this.durationMs);
    this.scrubMs = target;
    this.sliderDragging = false;
    this.isScrubbing = false;
    this.engine.setScrubbing(false);
    if (this.panResumeAfter) {
      this.completionSaved = false;
    }
    this.engine.seekTo(target, this.panResumeAfter);
    this.panResumeAfter = false;
    this.controlsVisible = true;
    this.scheduleHide();
  }

  private clickSeek(ms: number): void {
    if (this.engine === null || this.durationMs <= 0) {
      return;
    }
    const target: number = clampSeekMs(ms, this.durationMs);
    const resume: boolean = this.engine.isPlaying() || this.engine.isEnded();
    this.completionSaved = false;
    this.bumpControls();
    this.engine.seekTo(target, resume);
  }

  // ---------------------------------------------------------------------------
  // 手势
  // ---------------------------------------------------------------------------

  private onGestureTap(): void {
    if (this.locked || this.panelOpen) {
      return;
    }
    this.onBackgroundTap();
  }

  /** 显式快退/快进按钮：为双击手势提供可朗读、可点击的等价操作。 */
  private skipBy(deltaMs: number): void {
    if (this.locked || this.panelOpen || this.engine === null || this.phase === PlayerPhase.ERROR ||
      this.phase === PlayerPhase.LOADING || this.durationMs <= 0) {
      return;
    }
    this.completionSaved = false;
    this.engine.seekRelative(deltaMs);
    this.showHud(deltaMs < 0 ? 'backward' : 'forward', deltaMs < 0 ? '快退 10 秒' : '快进 10 秒', '',
      0, SEEK_FLASH_MS);
    this.bumpControls();
  }

  private dismissGuide(): void {
    this.guideVisible = false;
    Store.setPlayerGuideSeen();
    this.controlsVisible = true;
    this.bumpControls();
    this.scheduleHide();
  }

  private showGuide(): void {
    this.panelOpen = false;
    this.guideVisible = true;
    this.controlsVisible = false;
  }

  private onDoubleTap(event?: GestureEvent): void {
    if (this.locked || this.panelOpen || this.engine === null || this.phase === PlayerPhase.ERROR ||
      this.phase === PlayerPhase.LOADING || this.durationMs <= 0) {
      return;
    }
    let tapX: number = this.viewWidth / 2;
    if (event !== undefined && event.fingerList !== undefined && event.fingerList.length > 0) {
      tapX = event.fingerList[0].localX;
    }
    const width: number = this.viewWidth > 0 ? this.viewWidth : 420;
    if (tapX < width * 0.32) {
      this.completionSaved = false;
      this.engine.seekRelative(-DOUBLE_TAP_SEEK_MS);
      this.showHud('backward', '快退 10 秒', '', 0, SEEK_FLASH_MS);
    } else if (tapX > width * 0.68) {
      this.completionSaved = false;
      this.engine.seekRelative(DOUBLE_TAP_SEEK_MS);
      this.showHud('forward', '快进 10 秒', '', 0, SEEK_FLASH_MS);
    } else {
      this.togglePlayback();
    }
  }

  private onPanStart(event?: GestureEvent): void {
    this.panMode = '';
    this.panStartX = 0;
    this.panStartY = 0;
    if (event !== undefined && event.fingerList !== undefined && event.fingerList.length > 0) {
      this.panStartX = event.fingerList[0].localX;
      this.panStartY = event.fingerList[0].localY;
    }
  }

  private onPanUpdate(event?: GestureEvent): void {
    if (this.locked || this.panelOpen || this.engine === null || event === undefined ||
      event.fingerList === undefined || event.fingerList.length === 0) {
      return;
    }
    const x: number = event.fingerList[0].localX;
    const y: number = event.fingerList[0].localY;
    const dx: number = x - this.panStartX;
    const dy: number = y - this.panStartY;
    if (this.panMode.length === 0) {
      if (Math.abs(dx) < 8 && Math.abs(dy) < 8) {
        return;
      }
      if (Math.abs(dx) > Math.abs(dy)) {
        if (this.phase === PlayerPhase.ERROR || this.phase === PlayerPhase.LOADING || this.durationMs <= 0) {
          return;
        }
        this.panMode = 'seek';
        this.panStartPosition = this.engine.getPositionMs();
        this.panResumeAfter = this.engine.isPlaying() || this.engine.isEnded();
        this.isScrubbing = true;
        this.scrubMs = this.panStartPosition;
        this.controlsVisible = false;
        this.clearHideTimer();
        this.engine.setScrubbing(true);
        this.engine.pause();
        this.logPanMode();
      } else {
        const width: number = this.viewWidth > 0 ? this.viewWidth : 1;
        if (this.panStartX <= width / 2) {
          this.panMode = 'brightness';
          this.panStartBrightness = this.brightnessLevel;
        } else {
          this.panMode = 'volume';
          this.panStartVolume = this.systemVolumeLevel;
          this.appliedVolumeSteps = 0;
          const levelCount: number = Math.max(1, this.systemVolumeMax - this.systemVolumeMin + 1);
          if (this.viewHeight > 0) {
            // 自适应步长：滑满一屏恰好覆盖全部音量档位，且不低于20vp以免过于灵敏。
            this.volumeStepLength = Math.max(VOLUME_STEP_MIN_VP, this.viewHeight / levelCount);
          } else {
            this.volumeStepLength = VOLUME_STEP_FALLBACK_VP;
          }
          console.info('[MrdsPlayerUi] volume step length=' + this.volumeStepLength.toFixed(2) + 'vp levels=' +
            levelCount.toString());
        }
        this.logPanMode();
      }
    }
    const width: number = this.viewWidth > 0 ? this.viewWidth : 420;
    const height: number = this.viewHeight > 0 ? this.viewHeight : 800;
    if (this.panMode === 'seek') {
      this.scrubMs = gestureSeekTarget(this.panStartPosition, dx, width, this.durationMs);
      this.showHud('seek', formatPlaybackTime(this.scrubMs), '/ ' + formatPlaybackTime(this.durationMs), 0, HUD_HIDE_MS);
    } else if (this.panMode === 'volume') {
      const span: number = Math.max(1, this.systemVolumeMax - this.systemVolumeMin);
      // 增量步进：累计上滑距离（-dy）除以步长后向零取整，只有跨过完整步长才产生档位差。
      const rawSteps: number = Math.trunc((-dy) / this.volumeStepLength);
      if (rawSteps !== this.appliedVolumeSteps) {
        const delta: number = rawSteps - this.appliedVolumeSteps;
        this.appliedVolumeSteps = rawSteps;
        // 在系统当前档位上增减本次跨步差值；边界外溢不累积，回滑一步立即响应。
        const nextLevel: number = clampNumber(this.systemVolumeLevel + delta,
          this.systemVolumeMin, this.systemVolumeMax);
        if (nextLevel !== this.systemVolumeLevel) {
          // 更新绑定给 AVVolumePanel 的 volumeLevel，由系统组件真实写入媒体音量档位。
          this.systemVolumeLevel = nextLevel;
        }
        console.info('[MrdsPlayerUi] volume rawSteps=' + rawSteps.toString() + ' delta=' + delta.toString() +
          ' target=' + nextLevel.toString() + '/' + this.systemVolumeMax.toString());
      }
      const currentLevel: number = this.systemVolumeLevel;
      const levelPercent: number = (currentLevel - this.systemVolumeMin) / span;
      this.showHud('volume', '', currentLevel <= this.systemVolumeMin ? '已静音' : '系统音量', levelPercent * 100, HUD_HIDE_MS);
    } else if (this.panMode === 'brightness') {
      const next: number = clampNumber(this.panStartBrightness + dy / (-height * 0.62), 0.01, 1);
      this.applyBrightness(next);
      this.showHud('brightness', '', '屏幕亮度', this.brightnessLevel * 100, HUD_HIDE_MS);
    }
  }

  private onPanEnd(): void {
    const mode: string = this.panMode;
    this.panMode = '';
    if (mode === 'seek' && this.engine !== null && this.isScrubbing) {
      const target: number = clampSeekMs(this.scrubMs, this.durationMs);
      const resume: boolean = this.panResumeAfter;
      this.isScrubbing = false;
      this.panResumeAfter = false;
      this.engine.setScrubbing(false);
      if (resume) {
        this.completionSaved = false;
      }
      this.engine.seekTo(target, resume);
      this.controlsVisible = true;
      this.scheduleHide();
    } else if (mode === 'brightness') {
      // PanGesture 已结束，允许系统亮度事件回写实际值；立即应用最后一次连续目标。
      AppStorage.setOrCreate<number>('videoBrightness', this.brightnessLevel);
      this.flushBrightness();
    } else if (mode === 'volume') {
      // 系统音量由 AVVolumePanel 写入并持久化；不叠加 AVPlayer.setVolume，结束后收起面板。
      console.info('[MrdsPlayerUi] system volume gesture level=' + this.systemVolumeLevel.toString() +
        '/' + this.systemVolumeMax.toString());
    }
  }

  private logPanMode(): void {
    if (this.panMode === 'seek') {
      console.info('[MrdsPlayerUi] gesture=seek');
    } else if (this.panMode === 'brightness') {
      console.info('[MrdsPlayerUi] gesture=brightness');
    } else if (this.panMode === 'volume') {
      console.info('[MrdsPlayerUi] gesture=volume');
    }
  }

  // ---------------------------------------------------------------------------
  // 布局文本
  // ---------------------------------------------------------------------------

  private safeTop(): number {
    const ctx: UIContext | null = this.uiContext;
    return (ctx !== null ? ctx.px2vp(this.topAvoid) : 0) + 6;
  }

  private safeBottom(): number {
    const ctx: UIContext | null = this.uiContext;
    return (ctx !== null ? ctx.px2vp(this.bottomAvoid) : 0) + 6;
  }

  private safeLeft(): number {
    const ctx: UIContext | null = this.uiContext;
    return (ctx !== null ? ctx.px2vp(this.leftAvoid) : 0) + 14;
  }

  private safeRight(): number {
    const ctx: UIContext | null = this.uiContext;
    return (ctx !== null ? ctx.px2vp(this.rightAvoid) : 0) + 14;
  }

  private bottomBarY(): number {
    return Math.max(0, this.viewHeight - (98 + this.safeBottom()));
  }

  private lockButtonY(): number {
    return Math.max(0, this.viewHeight / 2 - 24);
  }

  private currentSpeedLabel(): string {
    if (this.speedIndex < 0 || this.speedIndex >= PLAYER_SPEED_OPTIONS.length) {
      return '1.0×';
    }
    return PLAYER_SPEED_OPTIONS[this.speedIndex].label;
  }

  private currentScaleLabel(): string {
    if (this.scaleIndex < 0 || this.scaleIndex >= PLAYER_SCALE_OPTIONS.length) {
      return '适应';
    }
    return PLAYER_SCALE_OPTIONS[this.scaleIndex].label;
  }

  private sourceInfo(): string {
    let result: string = '';
    if (this.videoWidth > 0 && this.videoHeight > 0) {
      result = this.videoWidth.toString() + ' × ' + this.videoHeight.toString();
    }
    if (this.durationMs > 0) {
      result = result.length > 0 ? result + ' · ' + formatPlaybackTime(this.durationMs) : formatPlaybackTime(this.durationMs);
    }
    if (result.length === 0) {
      result = '网络视频';
    }
    if (this.videoWidth <= 0 && this.durationMs > 0) {
      result = '网络视频 · ' + formatPlaybackTime(this.durationMs);
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // UI：顶栏 / 中央 / 底部 / HUD / 设置
  // ---------------------------------------------------------------------------

  @Builder
  topBar() {
    Row({ space: 8 }) {
      Stack() {
        SymIcon({ glyph: $r('sys.symbol.chevron_left'), glyphSize: C.iconL, glyphColor: C.paper, glyphWeight: 700 })
      }
      .width(48)
      .height(48)
      .borderRadius(C.pill)
      .backgroundColor(GLASS_MEDIUM)
      .accessibilityRole(AccessibilityRoleType.BACK_BUTTON)
      .accessibilityText('返回')
      .onClick((): void => {
        this.leavePage();
      })

      Text(this.title.length > 0 ? this.title : '正在播放')
        .fontSize(C.fsTitle)
        .fontWeight(600)
        .fontColor(C.paper)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .textShadow({ radius: 8, color: 0x99000000, offsetX: 0, offsetY: 1 })
        .layoutWeight(1)
        .margin({ left: 4 })
    }
    .width('100%')
    .padding({ left: this.safeLeft(), right: this.safeRight(), top: this.safeTop(), bottom: 8 })
    .alignItems(VerticalAlign.Center)
    .position({ x: 0, y: 0 })
  }

  @Builder
  skipButton(glyph: Resource, label: string, deltaMs: number) {
    Stack({ alignContent: Alignment.Center }) {
      SymIcon({ glyph: glyph, glyphSize: 24, glyphColor: C.paper, glyphWeight: 600 })
    }
    .width(48)
    .height(48)
    .borderRadius(C.pill)
    .backgroundColor(GLASS_DARK)
    .border({ width: 1, color: GLASS_BORDER })
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(label)
    .onClick((): void => {
      this.skipBy(deltaMs);
    })
  }

  @Builder
  centerPlayButton() {
    Row({ space: 16 }) {
      if (!this.isBuffering) {
        this.skipButton($r('sys.symbol.gobackward_10'), '快退 10 秒', -DOUBLE_TAP_SEEK_MS)
      }
      Stack() {
        if (this.isBuffering) {
          LoadingProgress()
            .width(44)
            .height(44)
            .color(C.paper)
        } else {
          Stack() {
            SymIcon({
              glyph: this.phase === PlayerPhase.PLAYING ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'),
              glyphSize: 26,
              glyphColor: this.phase === PlayerPhase.PLAYING ? C.paper : C.onFlame,
              glyphWeight: 700
            })
          }
          .width(56)
          .height(56)
          .borderRadius(C.pill)
          .backgroundColor(this.phase === PlayerPhase.PLAYING ? GLASS_DARK : C.flame)
          .border({ width: 1, color: this.phase === PlayerPhase.PLAYING ? GLASS_BORDER : C.flame })
          .shadow({ radius: 12, color: 0x59000000, offsetX: 0, offsetY: 4 })
        }
      }
      .width(72)
      .height(72)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(this.phase === PlayerPhase.PLAYING ? '暂停' : '播放')
      .onClick((): void => {
        this.togglePlayback();
      })
      if (!this.isBuffering) {
        this.skipButton($r('sys.symbol.goforward_10'), '快进 10 秒', DOUBLE_TAP_SEEK_MS)
      }
    }
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  replayButton() {
    Column({ space: 10 }) {
      Stack() {
        SymIcon({ glyph: $r('sys.symbol.arrow_counterclockwise'), glyphSize: 24, glyphColor: C.onFlame, glyphWeight: 700 })
      }
      .width(56)
      .height(56)
      .borderRadius(C.pill)
      .backgroundColor(C.flame)
      .shadow({ radius: 12, color: 0x59000000, offsetX: 0, offsetY: 4 })
      .accessibilityText('重新播放')
      .onClick((): void => {
        this.replayVideo();
      })

      // 重播标签压深色底衬：视频定格画面亮度不可控，白字直接叠在亮路面/白墙上会读不清
      Row() {
        Text('重新播放')
          .fontSize(C.fsSub)
          .fontWeight(600)
          .fontColor(C.paper)
          .textShadow({ radius: 6, color: 0xCC000000, offsetX: 0, offsetY: 1 })
      }
      .padding({ left: 12, right: 12, top: 5, bottom: 5 })
      .backgroundColor(Light.videoTextScrim)
      .borderRadius(C.pill)
    }
  }

  @Builder
  loadingOverlay() {
    Column({ space: 12 }) {
      LoadingProgress()
        .width(42)
        .height(42)
        .color(C.paper)
      Text(this.phase === PlayerPhase.LOADING ? '正在准备视频…' : '缓冲中…')
        .fontSize(C.fsSub)
        .fontWeight(500)
        .fontColor(C.paperSoft)
        .textShadow({ radius: 6, color: 0xCC000000, offsetX: 0, offsetY: 1 })
    }
    .padding({ left: 20, right: 20, top: 14, bottom: 14 })
    .backgroundColor(Light.videoTextScrim)
    .borderRadius(C.radiusXL)
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  errorOverlay() {
    Column({ space: 10 }) {
      Stack() {
        SymIcon({ glyph: $r('sys.symbol.xmark_circle_fill'), glyphSize: 36, glyphColor: C.flameSoft, glyphWeight: 600 })
      }
      .width(64)
      .height(64)
      .borderRadius(C.pill)
      .backgroundColor(GLASS_DARK)
      .border({ width: 1, color: GLASS_BORDER })

      Text('播放遇到问题')
        .fontSize(C.fsTitle)
        .fontWeight(700)
        .fontColor(C.paper)
        .margin({ top: 4 })
      Text(this.errorMessage.length > 0 ? this.errorMessage : '视频加载或播放出错，请稍后重试')
        .fontSize(C.fsSub)
        .fontColor(C.muted)
        .textAlign(TextAlign.Center)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ left: 36, right: 36 })

      Row({ space: 12 }) {
        Row({ space: 6 }) {
          SymIcon({ glyph: $r('sys.symbol.arrow_clockwise'), glyphSize: C.iconM, glyphColor: C.onFlame, glyphWeight: 700 })
          Text('重试')
            .fontSize(C.fsBodySm)
            .fontWeight(700)
            .fontColor(C.onFlame)
          }
          .constraintSize({ minHeight: 48 })
        .padding({ left: 20, right: 20, top: 12, bottom: 12 })
        .borderRadius(C.pill)
        .backgroundColor(C.flame)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText('重试播放')
        .onClick((): void => {
          this.retryVideo();
        })

        Row() {
          Text('返回')
            .fontSize(C.fsBodySm)
            .fontWeight(600)
            .fontColor(C.paper)
        }
        .constraintSize({ minHeight: 48 })
        .padding({ left: 22, right: 22, top: 12, bottom: 12 })
        .borderRadius(C.pill)
        .backgroundColor(GLASS_DARK)
        .border({ width: 1, color: GLASS_BORDER })
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText('返回详情')
        .onClick((): void => {
          this.leavePage();
        })
      }
      .margin({ top: 10 })
    }
    .padding({ left: 16, right: 16, top: 20, bottom: 20 })
    .borderRadius(C.radiusXL)
    .backgroundColor(0xD916161A)
    .border({ width: 1, color: GLASS_BORDER })
    .shadow({ radius: 24, color: 0x80000000, offsetX: 0, offsetY: 8 })
  }

  @Builder
  seekBar() {
    Stack({ alignContent: Alignment.TopStart }) {
      Row()
        .width('100%')
        .height(4)
        .backgroundColor(0x3DFFFFFF)
        .borderRadius(C.pill)
        .position({ x: 0, y: 22 })
      Row()
        .width(this.bufferedTrackWidth())
        .height(4)
        .backgroundColor(0x7AFFFFFF)
        .borderRadius(C.pill)
        .position({ x: 0, y: 22 })
      Row()
        .width(this.playedTrackWidth())
        .height(4)
        .backgroundColor(C.flame)
        .borderRadius(C.pill)
        .position({ x: 0, y: 22 })

      // 自绘拇指：半透明光晕 + 暖白圆点，拖动时略放大反馈。
      if (this.durationMs > 0) {
        Row()
          .width(20)
          .height(20)
          .borderRadius(C.pill)
          .backgroundColor(0x33F4502F)
          .position({ x: this.thumbCenterX() - 10, y: 14 })
          .enabled(false)
        Row()
          .width(this.isScrubbing ? 18 : 14)
          .height(this.isScrubbing ? 18 : 14)
          .borderRadius(C.pill)
          .backgroundColor(C.paper)
          .shadow({ radius: 8, color: 0x80000000, offsetX: 0, offsetY: 2 })
          .position({ x: this.thumbCenterX() - (this.isScrubbing ? 9 : 7), y: this.isScrubbing ? 15 : 17 })
          .enabled(false)
      }

      if (this.sliderDragging) {
        Row() {
          Text(formatPlaybackTime(this.scrubMs))
            .fontSize(C.fsSub)
            .fontWeight(700)
            .fontColor(C.paper)
            .fontFeature('"tnum" 1')
        }
        .height(30)
        .padding({ left: 10, right: 10 })
        .borderRadius(C.radiusS)
        .backgroundColor(0xF01A1A1F)
        .border({ width: 1, color: 0x33FFFFFF })
        .position({ x: this.bubbleX(), y: 0 })
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height(48)
    .hitTestBehavior(HitTestMode.Block)
    .enabled(this.sliderEnabled())
    .accessibilityRole(AccessibilityRoleType.PROGRESS)
    .accessibilityText('播放进度 ' + formatPlaybackTime(this.positionMs) + '，总时长 ' + formatPlaybackTime(this.durationMs))
    .accessibilityDescription('当前播放进度；可使用画面中央两侧的快退或快进 10 秒按钮调整')
    .onTouch((event: TouchEvent): void => {
      this.onSeekTouch(event);
    })
    .onAreaChange((_oldArea: Area, newArea: Area): void => {
      const measured: number = Number(newArea.width);
      if (measured > 0 && measured !== this.progressWidth) {
        this.progressWidth = measured;
      }
    })
  }

  @Builder
  bottomBar() {
    Column({ space: 0 }) {
      // 华为视频式进度行：时间分列进度条两端，细线直接叠在画面上，不使用大块深色底。
      Row({ space: 4 }) {
        Text(this.currentTimeText())
          .fontSize(C.fsSub)
          .fontWeight(600)
          .fontColor(C.paper)
          .fontFeature('"tnum" 1')
          .constraintSize({ minWidth: this.isLandscape ? 62 : 54 })
          .textShadow({ radius: 5, color: 0xCC000000, offsetX: 0, offsetY: 1 })

        Stack() {
          this.seekBar()
        }
        .height(48)
        .layoutWeight(1)

        Text(this.durationText())
          .fontSize(C.fsSub)
          .fontWeight(500)
          .fontColor(C.paperSoft)
          .fontFeature('"tnum" 1')
          .constraintSize({ minWidth: this.isLandscape ? 62 : 54 })
          .textAlign(TextAlign.End)
          .textShadow({ radius: 5, color: 0xCC000000, offsetX: 0, offsetY: 1 })
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .alignItems(VerticalAlign.Center)

      // 底部操作行：只保留轻量文字/图标，不使用深色胶囊背景，避免遮挡画面。
      Row({ space: 2 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymIcon({
            glyph: this.ended ? $r('sys.symbol.arrow_counterclockwise') :
              (this.phase === PlayerPhase.PLAYING ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill')),
            glyphSize: 24,
            glyphColor: C.paper,
            glyphWeight: 700
          })
        }
        .width(48)
        .height(48)
        .borderRadius(C.pill)
        .backgroundColor(Color.Transparent)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(this.ended ? '重新播放' : (this.phase === PlayerPhase.PLAYING ? '暂停' : '播放'))
        .onClick((): void => {
          this.togglePlayback();
        })

        Blank()

        Text(this.currentSpeedLabel())
          .fontSize(this.isLandscape ? 15 : C.fsBodySm)
          .fontWeight(600)
          .fontColor(this.speedIndex === PLAYER_DEFAULT_SPEED_INDEX ? C.paper : C.flameSoft)
          .fontFeature('"tnum" 1')
          .constraintSize({ minHeight: 48 })
          .padding({ left: 7, right: 7, top: 12, bottom: 12 })
          .textAlign(TextAlign.Center)
          .textShadow({ radius: 5, color: 0xCC000000, offsetX: 0, offsetY: 1 })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('播放速度 ' + this.currentSpeedLabel())
          .onClick((): void => {
            this.openSettings();
          })

        Text(this.currentScaleLabel())
          .fontSize(this.isLandscape ? 15 : C.fsBodySm)
          .fontWeight(500)
          .fontColor(C.paper)
          .constraintSize({ minHeight: 48 })
          .padding({ left: 7, right: 7, top: 12, bottom: 12 })
          .textAlign(TextAlign.Center)
          .textShadow({ radius: 5, color: 0xCC000000, offsetX: 0, offsetY: 1 })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('画面比例 ' + this.currentScaleLabel())
          .onClick((): void => {
            this.openSettings();
          })

        Stack({ alignContent: Alignment.Center }) {
          SymIcon({
            glyph: this.systemVolumeMuted ? $r('sys.symbol.speaker_slash_fill') : $r('sys.symbol.speaker_wave_2_fill'),
            glyphSize: this.isLandscape ? 21 : C.iconM,
            glyphColor: this.systemVolumeMuted ? C.flameSoft : C.paper,
            glyphWeight: 600
          })
        }
        .width(48)
        .height(48)
        .borderRadius(C.pill)
        .backgroundColor(Color.Transparent)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(this.systemVolumeMuted ? '取消静音' : '静音')
        .onClick((): void => {
          this.toggleSystemMute();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymIcon({
            glyph: this.isLandscape ? $r('sys.symbol.rectangle_portrait') : $r('sys.symbol.fullscreen'),
            glyphSize: this.isLandscape ? 21 : C.iconM,
            glyphColor: C.paper,
            glyphWeight: 600
          })
        }
        .width(48)
        .height(48)
        .borderRadius(C.pill)
        .backgroundColor(Color.Transparent)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(this.isLandscape ? '退出全屏' : '全屏')
        .onClick((): void => {
          this.toggleOrientation();
        })
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: this.safeLeft(), right: this.safeRight(), bottom: this.safeBottom() })
  }

  @Builder
  lockButton() {
    Stack() {
      SymIcon({
        glyph: this.locked ? $r('sys.symbol.lock_fill') : $r('sys.symbol.lock_open'),
        glyphSize: 21,
        glyphColor: C.paper,
        glyphWeight: 600
      })
    }
    .width(48)
    .height(48)
    .borderRadius(C.pill)
    .backgroundColor(Color.Transparent)
    .shadow({ radius: 6, color: 0x99000000, offsetX: 0, offsetY: 1 })
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.locked ? '解锁屏幕' : '锁定屏幕')
    .onClick((): void => {
      this.toggleLock();
    })
  }

  @Builder
  hudOverlay() {
    PlayerHud({
      kind: this.hudKind,
      title: this.hudTitle,
      subtitle: this.hudSubtitle,
      percent: this.hudPercent
    })
  }

  @Builder
  guideRow(title: string, desc: string) {
    Row({ space: 12 }) {
      Text(title)
        .fontSize(C.fsSub)
        .fontWeight(700)
        .fontColor(C.paper)
        .width(92)
      Text(desc)
        .fontSize(C.fsSub)
        .fontColor(C.muted)
        .lineHeight(22)
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  /** 首次进入播放器展示的手势引导；只展示一次，可在播放设置面板重看。 */
  @Builder
  playerGuide() {
    Column({ space: 12 }) {
      Text('播放操作')
        .fontSize(C.fsHero)
        .fontWeight(800)
        .fontColor(C.paper)
      Text('这些手势在播放画面上生效')
        .fontSize(C.fsSub)
        .fontColor(C.muted)
      Column({ space: 10 }) {
        this.guideRow('单击画面', '显示或隐藏播控')
        this.guideRow('中央按钮', '播放 / 暂停；两侧按钮快退或快进 10 秒')
        this.guideRow('双击两侧', '快退 / 快进 10 秒')
        this.guideRow('左右竖滑', '左侧调亮度，右侧调音量')
        this.guideRow('横向滑动', '预览并跳转播放进度')
        this.guideRow('长按画面', '临时 2× 倍速，松开恢复')
        this.guideRow('锁屏按钮', '锁定触控，防止误触')
      }
      .width('100%')
      .margin({ top: 4 })

      Text('知道了')
        .fontSize(C.fsBodySm)
        .fontWeight(700)
        .fontColor(C.onFlame)
        .width('100%')
        .constraintSize({ minHeight: 48 })
        .padding({ top: 12, bottom: 12 })
        .textAlign(TextAlign.Center)
        .backgroundColor(C.flame)
        .borderRadius(C.pill)
        .margin({ top: 6 })
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText('知道了，关闭播放手势说明')
        .onClick((): void => {
          this.dismissGuide();
        })
    }
    .width('88%')
    .constraintSize({ maxWidth: 440 })
    .padding(20)
    .backgroundColor(0xF218181C)
    .border({ width: 1, color: GLASS_BORDER })
    .borderRadius(C.radiusXL)
    .shadow({ radius: 24, color: 0x80000000, offsetX: 0, offsetY: 8 })
  }

  @Builder
  playerSettingsSheet() {
    PlayerSettingsSheet({
      speedIndex: this.speedIndex,
      scaleIndex: this.scaleIndex,
      sourceInfo: this.sourceInfo(),
      compact: this.isLandscape,
      onSpeedSelect: (index: number): void => {
        this.onSpeedSelected(index);
      },
      onScaleSelect: (index: number): void => {
        this.onScaleSelected(index);
      },
      onShowGuide: (): void => {
        this.showGuide();
      }
    })
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Center }) {
        XComponent({
          id: 'mrds-native-player-surface',
          type: XComponentType.SURFACE,
          controller: this.surfaceController
        })
          .width('100%')
          .height('100%')
          .backgroundColor(PLAYER_BG)

        // 手势捕获层：位于画面之上、具体控件之下；控件自身区域由上层节点优先消费。
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(Color.Transparent)
          .enabled(!this.locked && !this.panelOpen && !this.guideVisible && this.phase !== PlayerPhase.ERROR)
          .gesture(
            GestureGroup(GestureMode.Exclusive,
              TapGesture({ count: 2 })
                .onAction((event?: GestureEvent): void => {
                  this.onDoubleTap(event);
                }),
              TapGesture({ count: 1 })
                .onAction((): void => {
                  this.onGestureTap();
                }),
              LongPressGesture({ fingers: 1, repeat: true, duration: 500 })
                .onAction((): void => {
                  // repeat 会连续触发，beginTemporarySpeedBoost 内部幂等，仅首次切2.0×。
                  this.beginTemporarySpeedBoost();
                })
                .onActionEnd((): void => {
                  this.endTemporarySpeedBoost();
                })
                .onActionCancel((): void => {
                  // 退后台、旋转、输入源切换等被打断也必须恢复用户原选倍速。
                  this.endTemporarySpeedBoost();
                }),
              PanGesture(this.panOptions)
                .onActionStart((event?: GestureEvent): void => {
                  this.onPanStart(event);
                })
                .onActionUpdate((event?: GestureEvent): void => {
                  this.onPanUpdate(event);
                })
                .onActionEnd((): void => {
                  this.onPanEnd();
                })
            )
          )

        if (this.controlsVisible && !this.locked && !this.guideVisible && this.phase !== PlayerPhase.ERROR) {
          // 顶栏只占顶部自身高度，不铺满全屏，避免拦截中央手势层。
          this.topBar()
        }

        if (this.phase === PlayerPhase.ERROR) {
          this.errorOverlay()
        } else if (this.phase === PlayerPhase.LOADING) {
          this.loadingOverlay()
        } else if (this.isBuffering) {
          if (!this.guideVisible) {
            this.centerPlayButton()
          }
        } else if (this.phase === PlayerPhase.ENDED && this.controlsVisible && !this.locked) {
          if (!this.guideVisible) {
            this.replayButton()
          }
        } else if (this.controlsVisible && !this.locked && !this.guideVisible) {
          this.centerPlayButton()
        }

        if (this.controlsVisible && !this.locked && !this.guideVisible && this.phase !== PlayerPhase.ERROR &&
          this.phase !== PlayerPhase.LOADING) {
          Column() {
            this.bottomBar()
          }
          .width('100%')
          .position({ x: 0, y: this.bottomBarY() })
        }

        if (this.locked || (this.controlsVisible && !this.guideVisible && this.phase !== PlayerPhase.ERROR)) {
          Row() {
            this.lockButton()
          }
          .width(48)
          .height(48)
          .position({ x: this.safeLeft(), y: this.lockButtonY() })
        }

        if (this.systemVolumeMonitor !== null && this.systemVolumeMonitor.isReady()) {
          AVVolumePanel({
            volumeLevel: this.systemVolumeLevel,
            volumeParameter: { position: { x: -1, y: -1 } }
          })
            .height(1)
        }

        if (this.hudVisible) {
          this.hudOverlay()
        }

        if (this.guideVisible && this.phase !== PlayerPhase.ERROR) {
          Column() {
            this.playerGuide()
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .backgroundColor(0xB3000000)
          // 遮罩自身和子按钮都必须响应触摸：Block 会连“知道了”一起阻断（实测点不掉）
          .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
        }

      }
      .width('100%')
      .height('100%')
      .backgroundColor(PLAYER_BG)
      .onAreaChange((_oldArea: Area, newArea: Area): void => {
        const width: number = Number(newArea.width);
        const height: number = Number(newArea.height);
        if (width > 0 && height > 0) {
          this.viewWidth = width;
          this.viewHeight = height;
        }
      })
      // 半模态系统面板：竖屏底部自适应高度、横屏侧边单列；透明遮罩不压暗画面，
      // 点外部/返回/下拉关闭由系统处理，$$ 双向绑定同步 panelOpen。
      .bindSheet($$this.panelOpen, this.playerSettingsSheet(), {
        preferType: this.settingsAsSide() ? SheetType.SIDE : SheetType.BOTTOM,
        height: this.settingsAsSide() ? SheetSize.LARGE : SheetSize.FIT_CONTENT,
        width: this.settingsAsSide() ? 300 : '100%',
        dragBar: true,
        showClose: true,
        title: { title: '播放设置', subtitle: '倍速与画面缩放即时生效' },
        backgroundColor: 0xFF1A1A1F,
        maskColor: Color.Transparent,
        enableOutsideInteractive: false,
        onDisappear: (): void => {
          this.onSettingsSheetDisappeared();
        }
      })
    }
    .hideTitleBar(true)
    .width('100%')
    .height('100%')
    .backgroundColor(PLAYER_BG)
    .onShown((): void => {
      if (this.disposed) {
        return;
      }
      this.engine?.setActive(true);
      this.controlsVisible = true;
      this.scheduleHide();
    })
    .onHidden((): void => {
      if (this.disposed) {
        return;
      }
      this.clearHideTimer();
      this.persistPosition(false);
      this.engine?.handlePageHidden();
    })
    .onBackPressed((): boolean => {
      if (this.panelOpen) {
        this.closeSettings();
        return true;
      }
      if (this.isLandscape) {
        this.isLandscape = false;
        this.queueWindowMode(false);
        this.bumpControls();
        return true;
      }
      return false;
    })
  }
}

/** routerMap 入口 */
@Builder
export function PlayerBuilder(name: string, param: Object) {
  PlayerPage({ incoming: param })
}
