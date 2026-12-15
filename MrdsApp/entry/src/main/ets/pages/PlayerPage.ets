import { HdsNavDestination } from '@kit.UIDesignKit';
import { window, UIContext } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { UIVideo, VideoController, ComponentController, IVideoData } from '@hw-agconnect/ui-video';
import { PlayerParams } from '../model/Nav';
import { Store } from '../service/Store';

/**
 * 全屏播放页 —— 官方 UIVideo 组件宿主。
 *
 * 窗口所有权在本页：
 * - 进入前记录窗口基线（全屏布局、亮度、常亮、方向）；
 * - 横屏/退出全屏只通过 onWindowModeChange 请求修改窗口；
 * - 退页恢复应用基线（沉浸全屏 + 透明系统栏 + 原方向策略），不再固定关闭沉浸或锁竖屏；
 * - 组件通过 XComponentController.onSurfaceCreated 绑定 surface，组件不再直接操作窗口。
 * 续播与进度回写只读 AVPlayer 毫秒回调（VideoController.positionMs/durationMs），节流落盘。
 */
@ComponentV2
export struct PlayerPage {
  @Param incoming: Object = new Object();

  @Local title: string = '';
  @Local url: string = '';
  @Local itemId: string = '';
  @Local startMs: number = 0;
  @Local videoData: IVideoData[] = [];
  @Local controller: VideoController = new VideoController();
  @Local componentController: ComponentController = new ComponentController();
  @Local componentHeight: number = 300;

  private win: window.Window | null = null;
  private uiContext: UIContext | null = null;
  private windowReady: Promise<void> = Promise.resolve();
  private windowOp: Promise<void> = Promise.resolve();
  private restoreStarted: boolean = false;
  private baselineLayoutFullScreen: boolean = true;
  private baselineBrightness: number = -1;
  private baselineKeepScreenOn: boolean = false;
  private baselineOrientation: window.Orientation = window.Orientation.UNSPECIFIED;
  private tickTimer: number = -1;
  private resumeApplied: boolean = false;
  private disposed: boolean = false;
  private lastPosMs: number = 0;
  private lastSaveAt: number = 0;
  private lastWasPlaying: boolean = false;
  private seekTargetMs: number = 0;
  private seekIssuedAt: number = 0;
  private completedCleared: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.restoreStarted = false;
    this.resumeApplied = false;
    this.lastPosMs = 0;
    this.lastSaveAt = 0;
    this.lastWasPlaying = false;
    this.seekTargetMs = 0;
    this.seekIssuedAt = 0;
    this.completedCleared = false;
    this.uiContext = this.getUIContext();
    const params: PlayerParams = this.incoming as PlayerParams;
    if (params !== undefined && params !== null) {
      this.url = params.url ?? '';
      this.title = params.title ?? '';
      this.itemId = params.id ?? '';
      this.startMs = params.startMs ?? 0;
    }
    if (this.url.length > 0) {
      this.videoData = [{
        name: this.title.length > 0 ? this.title : 'video',
        type: 'm3u8',
        isLocal: false,
        src: this.url
      }];
    }
    this.windowReady = this.prepareWindow();
    this.startTick();
  }

  private async prepareWindow(): Promise<void> {
    try {
      const ctx = this.uiContext?.getHostContext() as common.UIAbilityContext;
      if (ctx === undefined || ctx === null) {
        return;
      }
      const win: window.Window = await window.getLastWindow(ctx);
      this.win = win;
      const props: window.WindowProperties = win.getWindowProperties();
      this.baselineLayoutFullScreen = props.isLayoutFullScreen;
      this.baselineBrightness = props.brightness;
      this.baselineKeepScreenOn = props.isKeepScreenOn;
      try {
        this.baselineOrientation = win.getPreferredOrientation();
      } catch (e) {
        this.baselineOrientation = window.Orientation.UNSPECIFIED;
      }
      if (this.uiContext !== null) {
        this.componentHeight = this.uiContext.px2vp(props.windowRect.height);
      }
      if (!this.disposed) {
        win.on('windowSizeChange', this.onWindowSizeChanged);
      }
    } catch (e) {
      console.warn('player window baseline unavailable');
    }
  }

  private onWindowSizeChanged = (size: Size): void => {
    if (this.disposed || this.uiContext === null) {
      return;
    }
    this.componentHeight = this.uiContext.px2vp(size.height);
  };

  private queueWindowMode(landscape: boolean): void {
    const runOp = (): Promise<void> => this.applyWindowModeInternal(landscape);
    this.windowOp = this.windowOp.then(runOp, runOp);
  }

  /** 横屏进入/退出；退出全屏回竖屏并恢复应用沉浸基线，不把全屏改成普通布局。 */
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
      console.warn('player window mode change failed: ' + JSON.stringify(e));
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

  /** 退页（含快速重入）恢复进入前捕获的窗口基线；幂等、无延时回调。 */
  private async restoreWindowBaseline(): Promise<void> {
    if (this.restoreStarted) {
      return;
    }
    this.restoreStarted = true;
    await this.windowReady;
    await this.windowOp.catch((): void => {
    });
    const win: window.Window | null = this.win;
    if (win === null) {
      return;
    }
    try {
      win.off('windowSizeChange', this.onWindowSizeChanged);
    } catch (e) {
    }
    try {
      await win.setPreferredOrientation(this.baselineOrientation);
      await win.setWindowSystemBarEnable(['status', 'navigation']);
      await win.setWindowSystemBarProperties(PlayerPage.transparentBars());
      await win.setWindowLayoutFullScreen(this.baselineLayoutFullScreen);
      await win.setWindowBrightness(this.baselineBrightness);
      await win.setWindowKeepScreenOn(this.baselineKeepScreenOn);
    } catch (e) {
      console.warn('player window restore failed: ' + JSON.stringify(e));
    }
  }

  private onWindowModeChange(landscape: boolean): void {
    this.queueWindowMode(landscape);
  }

  /** 每 500ms 观察控制器毫秒状态；仅暂停/播放中 5s 节流/离开页面时持久化。 */
  private startTick(): void {
    if (this.tickTimer >= 0) {
      return;
    }
    this.tickTimer = setInterval((): void => {
      this.onTick();
    }, 500);
  }

  private onTick(): void {
    if (this.disposed) {
      return;
    }
    const duration: number = this.controller.getDurationMs();
    const pos: number = this.controller.getPositionMs();
    if (!Number.isFinite(duration) || duration <= 0) {
      return;
    }
    if (!this.resumeApplied) {
      this.resumeApplied = true;
      if (this.startMs >= 3000 && this.startMs < duration - 3000) {
        const target: number = Math.min(this.startMs, duration - 1000);
        this.controller.seekToMs(target);
        this.lastPosMs = target;
        this.seekTargetMs = target;
        this.seekIssuedAt = Date.now();
      }
    }
    if (this.seekTargetMs > 0) {
      const landed: boolean = pos >= this.seekTargetMs - 2500 || Date.now() - this.seekIssuedAt > 3000;
      if (!landed) {
        return;
      }
      this.seekTargetMs = 0;
    }
    if (this.controller.isCompleted()) {
      if (!this.completedCleared) {
        this.completedCleared = true;
        this.lastPosMs = 0;
        AppStorage.setOrCreate<number>('playerLastPos', 0);
        if (this.itemId.length > 0) {
          Store.saveResume(this.itemId, 0).catch((): void => {
          });
        }
      }
      this.lastWasPlaying = false;
      return;
    }
    if (Number.isFinite(pos) && pos > 0) {
      this.lastPosMs = pos;
    }
    const now: number = Date.now();
    const playing: boolean = this.controller.isPlaying();
    const justPaused: boolean = this.lastWasPlaying && !playing;
    const throttled: boolean = now - this.lastSaveAt >= 5000;
    if (this.itemId.length > 0 && this.lastPosMs >= 1000 && this.lastPosMs < duration - 1500 &&
      (justPaused || (playing && throttled))) {
      this.lastSaveAt = now;
      Store.saveResume(this.itemId, this.lastPosMs).catch((): void => {
      });
    }
    this.lastWasPlaying = playing;
  }

  private stopTick(): void {
    if (this.tickTimer >= 0) {
      clearInterval(this.tickTimer);
      this.tickTimer = -1;
    }
  }

  aboutToDisappear(): void {
    if (this.disposed) {
      return;
    }
    this.disposed = true;
    this.stopTick();
    const finalPos: number = this.lastPosMs >= 1000 ? this.lastPosMs : 0;
    if (this.itemId.length > 0) {
      // saveResume 先同步更新 Store 内存续播表，再进入串行持久化队列；保证后续事件读到最新值。
      Store.saveResume(this.itemId, finalPos).catch((): void => {
      });
    }
    AppStorage.setOrCreate<string>('playerLastId', this.itemId);
    AppStorage.setOrCreate<number>('playerLastPos', finalPos);
    AppStorage.setOrCreate<number>('playerClosed', Date.now());
    this.restoreWindowBaseline();
  }

  build() {
    HdsNavDestination() {
      UIVideo({
        videoData: this.videoData,
        controller: this.controller,
        componentController: this.componentController,
        componentHeight: this.componentHeight,
        onWindowModeChange: (landscape: boolean): void => {
          this.onWindowModeChange(landscape);
        }
      })
        .width('100%')
        .height('100%')
    }
    .hideTitleBar(true)
    .width('100%')
    .height('100%')
    .onBackPressed(() => {
      if (this.componentController.onBack()) {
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
