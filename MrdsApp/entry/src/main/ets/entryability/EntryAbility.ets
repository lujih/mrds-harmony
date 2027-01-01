import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { ApiCapabilities } from '../common/ApiCapabilities';
import { MemoryCacheAction, MemoryPolicy } from '../common/MemoryPolicy';
import { AppRuntime } from '../service/AppRuntime';
import { ConsentStore } from '../service/ConsentStore';
import { Diag } from '../service/Diag';
import { ImageLoader } from '../service/ImageLoader';
import { Store } from '../service/Store';

const DOMAIN = 0x1001;
const TAG = 'MrdsAbility';

/**
 * 入口只负责最小预启动、窗口生命周期和安全边界。
 * 业务服务初始化在隐私同意后由 AppRuntime 统一启动，避免同意前联网或读取业务数据。
 */
export default class EntryAbility extends UIAbility {
  private static startAt: number = 0;
  /** 避让区原始值（px）：系统栏上下 / 指示条底 / 挖孔四向，合并后经 AppStorage 下发 */
  private sysTopPx: number = 0;
  private sysBottomPx: number = 0;
  private navBottomPx: number = 0;
  private cutTopPx: number = 0;
  private cutBottomPx: number = 0;
  private cutLeftPx: number = 0;
  private cutRightPx: number = 0;

  /** 当前 Stage 会话。异步步骤必须同时校验 active 与代次，销毁后不得继续操作窗口。 */
  private stageActive: boolean = false;
  private privacyStage: window.WindowStage | null = null;
  private stageSeq: number = 0;
  private runtimeSessionId: number = 0;
  private stageChangedHandler: ((event: window.WindowStageLifecycleEventType) => void) | null = null;

  /** 主窗口：切后台时临时开启系统隐私模式，保证最近任务卡片不显示业务内容。 */
  private mainWindow: window.Window | null = null;
  private avoidBoundWindow: window.Window | null = null;
  private avoidBoundSeq: number = 0;
  private avoidChangedHandler: ((data: window.AvoidAreaOptions) => void) | null = null;
  private privacyModeSeq: number = 0;
  private privacyModeQueue: Promise<void> = Promise.resolve();
  private privacyModeWanted: boolean = false;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    EntryAbility.startAt = Date.now();
    Diag.markLaunchStart();
    AppStorage.setOrCreate<boolean>('showPrivacyMask', false);
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'setColorMode failed');
    }
    hilog.info(DOMAIN, TAG, 'onCreate');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    if (this.privacyStage !== null) {
      this.releaseSession();
    }
    AppStorage.setOrCreate<boolean>('showPrivacyMask', false);
    AppStorage.setOrCreate<boolean>('appForeground', true);
    AppStorage.setOrCreate<boolean>('windowVisible', true);
    this.privacyModeWanted = false;
    this.stageSeq++;
    this.stageActive = true;
    this.privacyStage = windowStage;
    this.runtimeSessionId = AppRuntime.beginWindowSession(this.context);

    this.captureMainWindow(windowStage, this.stageSeq);
    this.attachStageLifecycle(windowStage, this.stageSeq);
    this.bootstrap(windowStage, this.stageSeq, this.runtimeSessionId).catch((): void => {
      hilog.error(DOMAIN, TAG, 'bootstrap rejected');
    });
  }

  private isStageActive(seq: number): boolean {
    return this.stageActive && this.stageSeq === seq && this.privacyStage !== null;
  }

  private async bootstrap(windowStage: window.WindowStage, seq: number, runtimeSessionId: number): Promise<void> {
    if (!this.isStageActive(seq)) {
      return;
    }
    await ConsentStore.init(this.context);
    if (!this.isStageActive(seq) || this.runtimeSessionId !== runtimeSessionId) {
      return;
    }
    AppRuntime.completeWindowConsent(runtimeSessionId);
    try {
      await windowStage.loadContent('pages/Index');
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'load Index failed');
      if (!this.isStageActive(seq)) {
        return;
      }
      try {
        await windowStage.loadContent('pages/StartupError');
        if (this.isStageActive(seq)) {
          this.applyImmersiveLayout(windowStage, seq);
        }
      } catch (e2) {
        hilog.error(DOMAIN, TAG, 'load StartupError failed');
      }
      return;
    }
    if (!this.isStageActive(seq)) {
      return;
    }
    AppStorage.setOrCreate<number>('launchElapsedMs', Date.now() - EntryAbility.startAt);
    this.captureMainWindow(windowStage, seq);
    this.applyImmersiveLayout(windowStage, seq);
  }

  private attachStageLifecycle(stage: window.WindowStage, seq: number): void {
    const handler: (event: window.WindowStageLifecycleEventType) => void =
      (event: window.WindowStageLifecycleEventType): void => {
        this.handleStageLifecycle(event, seq);
      };
    this.stageChangedHandler = handler;
    try {
      stage.on('windowStageLifecycleEvent', handler);
    } catch (e) {
      this.stageChangedHandler = null;
      hilog.warn(DOMAIN, TAG, 'stage lifecycle listener failed');
    }
  }

  private handleStageLifecycle(event: window.WindowStageLifecycleEventType, seq: number): void {
    if (!this.isStageActive(seq)) {
      return;
    }
    if (event === window.WindowStageLifecycleEventType.PAUSED) {
      // 直接上滑进入最近任务时窗口只进入 PAUSED；此时开启遮罩。
      // 分屏/自由窗口仍可见，按窗口状态排除。
      let shouldMask: boolean = true;
      let visible: boolean = false;
      const win: window.Window | null = this.mainWindow;
      if (win !== null) {
        try {
          const status: window.WindowStatusType = win.getWindowStatus();
          visible = status === window.WindowStatusType.FLOATING ||
            status === window.WindowStatusType.SPLIT_SCREEN;
          shouldMask = status !== window.WindowStatusType.FLOATING &&
            status !== window.WindowStatusType.SPLIT_SCREEN;
        } catch (e) {
          hilog.warn(DOMAIN, TAG, 'getWindowStatus on pause failed');
        }
      }
      AppStorage.setOrCreate<boolean>('windowVisible', visible);
      if (!Store.privacyProtectEnabled()) {
        AppStorage.setOrCreate<boolean>('showPrivacyMask', false);
        this.setPrivacyModeSafely(false, seq);
        hilog.info(DOMAIN, TAG, 'privacy protection disabled, skip paused mask');
        return;
      }
      if (!shouldMask) {
        return;
      }
      AppStorage.setOrCreate<boolean>('showPrivacyMask', true);
      this.setPrivacyModeSafely(true, seq);
      hilog.info(DOMAIN, TAG, 'privacy mask on (window paused)');
    } else if (event === window.WindowStageLifecycleEventType.HIDDEN) {
      AppStorage.setOrCreate<boolean>('windowVisible', false);
      if (!Store.privacyProtectEnabled()) {
        AppStorage.setOrCreate<boolean>('showPrivacyMask', false);
        this.setPrivacyModeSafely(false, seq);
        hilog.info(DOMAIN, TAG, 'privacy protection disabled, skip hidden mask');
        return;
      }
      AppStorage.setOrCreate<boolean>('showPrivacyMask', true);
      this.setPrivacyModeSafely(true, seq);
      hilog.info(DOMAIN, TAG, 'privacy mask on (window hidden)');
    } else if (event === window.WindowStageLifecycleEventType.SHOWN ||
      event === window.WindowStageLifecycleEventType.RESUMED) {
      AppStorage.setOrCreate<boolean>('windowVisible', true);
      AppStorage.setOrCreate<boolean>('showPrivacyMask', false);
      this.setPrivacyModeSafely(false, seq);
      hilog.info(DOMAIN, TAG, 'privacy mask off (window shown/resumed)');
    }
  }

  /**
   * 串行切换系统隐私模式；只保留最后一次目标状态，旧 Stage 的排队调用自动失效。
   */
  private setPrivacyModeSafely(enabled: boolean, seq: number): void {
    if (!this.isStageActive(seq)) {
      return;
    }
    this.privacyModeWanted = enabled;
    const modeSeq: number = ++this.privacyModeSeq;
    this.privacyModeQueue = this.privacyModeQueue.then(async (): Promise<void> => {
      if (modeSeq !== this.privacyModeSeq || !this.isStageActive(seq)) {
        return;
      }
      const win: window.Window | null = this.mainWindow;
      if (win === null) {
        return;
      }
      try {
        await win.setWindowPrivacyMode(enabled);
        hilog.info(DOMAIN, TAG, 'privacy window mode=%{public}s', String(enabled));
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'set window privacy mode failed');
      }
    }).catch((): void => {
    });
  }

  private captureMainWindow(stage: window.WindowStage, seq: number): void {
    if (!this.isStageActive(seq)) {
      return;
    }
    try {
      const win: window.Window = stage.getMainWindowSync();
      if (!this.isStageActive(seq)) {
        return;
      }
      this.mainWindow = win;
      this.bindAvoidArea(win, seq);
      if (this.privacyModeWanted || AppStorage.get<boolean>('showPrivacyMask') === true) {
        // 首次取窗失败时队列会跳过；之后一旦取到窗口，必须回放当前期望的遮罩状态。
        this.setPrivacyModeSafely(true, seq);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'get main window failed');
    }
  }

  private bindAvoidArea(win: window.Window, seq: number): void {
    if (!this.isStageActive(seq) ||
      (this.avoidBoundWindow === win && this.avoidBoundSeq === seq && this.avoidChangedHandler !== null)) {
      return;
    }
    this.unbindAvoidArea();
    const boundWindow: window.Window = win;
    const boundSeq: number = seq;
    const handler: (data: window.AvoidAreaOptions) => void =
      (data: window.AvoidAreaOptions): void => {
        this.handleAvoidAreaChange(boundWindow, boundSeq, data);
      };
    this.avoidChangedHandler = handler;
    this.avoidBoundSeq = seq;
    try {
      win.on('avoidAreaChange', handler);
      this.avoidBoundWindow = win;
    } catch (e) {
      this.avoidChangedHandler = null;
      this.avoidBoundSeq = 0;
      hilog.warn(DOMAIN, TAG, 'avoid area listener failed');
    }
  }

  private handleAvoidAreaChange(win: window.Window, seq: number, data: window.AvoidAreaOptions): void {
    if (!this.isStageActive(seq) || this.avoidBoundWindow !== win || this.avoidBoundSeq !== seq) {
      return;
    }
    if (data.type === window.AvoidAreaType.TYPE_SYSTEM) {
      this.sysTopPx = data.area.topRect.height;
      this.sysBottomPx = data.area.bottomRect.height;
    } else if (data.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
      this.navBottomPx = data.area.bottomRect.height;
    } else if (data.type === window.AvoidAreaType.TYPE_CUTOUT) {
      this.cutTopPx = data.area.topRect.height;
      this.cutBottomPx = data.area.bottomRect.height;
      this.cutLeftPx = data.area.leftRect.width;
      this.cutRightPx = data.area.rightRect.width;
    }
    this.publishAvoidArea();
  }

  private unbindAvoidArea(): void {
    const win: window.Window | null = this.avoidBoundWindow;
    const handler: ((data: window.AvoidAreaOptions) => void) | null = this.avoidChangedHandler;
    if (win !== null && handler !== null) {
      try {
        win.off('avoidAreaChange', handler);
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'avoid area listener removal failed');
      }
    }
    this.avoidBoundWindow = null;
    this.avoidBoundSeq = 0;
  }

  private publishAvoidArea(): void {
    if (!this.stageActive) {
      return;
    }
    AppStorage.setOrCreate<number>('topAvoid', Math.max(this.sysTopPx, this.cutTopPx));
    AppStorage.setOrCreate<number>('bottomAvoid',
      Math.max(Math.max(this.sysBottomPx, this.navBottomPx), this.cutBottomPx));
    AppStorage.setOrCreate<number>('leftAvoid', this.cutLeftPx);
    AppStorage.setOrCreate<number>('rightAvoid', this.cutRightPx);
  }

  /** 沉浸式布局：窗口全屏 + 透明系统栏 + 避让区下发到页面 */
  private applyImmersiveLayout(windowStage: window.WindowStage, seq: number): void {
    if (!this.isStageActive(seq)) {
      return;
    }
    this.captureMainWindow(windowStage, seq);
    const win: window.Window | null = this.mainWindow;
    if (win === null) {
      return;
    }
    try {
      win.setWindowLayoutFullScreen(true).catch((): void => {
        hilog.warn(DOMAIN, TAG, 'full screen failed');
      });
      const props: window.SystemBarProperties = {
        statusBarColor: '#00000000',
        statusBarContentColor: '#FFFFFF',
        navigationBarColor: '#00000000',
        navigationBarContentColor: '#FFFFFF'
      };
      win.setWindowSystemBarProperties(props).catch((): void => {
        hilog.warn(DOMAIN, TAG, 'system bar style failed');
      });
      win.setWindowBackgroundColor('#0A0A0C');

      const systemArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const indicatorArea: window.AvoidArea =
        win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      const cutoutArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
      this.sysTopPx = systemArea.topRect.height;
      this.sysBottomPx = systemArea.bottomRect.height;
      this.navBottomPx = indicatorArea.bottomRect.height;
      this.cutTopPx = cutoutArea.topRect.height;
      this.cutBottomPx = cutoutArea.bottomRect.height;
      this.cutLeftPx = cutoutArea.leftRect.width;
      this.cutRightPx = cutoutArea.rightRect.width;
      this.publishAvoidArea();
      this.bindAvoidArea(win, seq);
      hilog.info(DOMAIN, TAG, 'avoid area published');
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'immersive layout failed');
    }
  }

  /** 系统内存告警：按枚举语义执行缓存策略，未知或新枚举绝不误判为全部清理。 */
  onMemoryLevel(level: AbilityConstant.MemoryLevel): void {
    const action: MemoryCacheAction = MemoryPolicy.decide(Number(level), ApiCapabilities.isApi24Available());
    if (action === MemoryCacheAction.RELEASE_ALL) {
      ImageLoader.releaseAll();
      hilog.warn(DOMAIN, TAG, 'memory critical: image cache released');
    } else if (action === MemoryCacheAction.TRIM_8MB) {
      ImageLoader.trimToBytes(8 * 1024 * 1024);
      hilog.info(DOMAIN, TAG, 'memory background low: image cache trimmed to 8MB');
    } else {
      ImageLoader.trimToBytes(16 * 1024 * 1024);
      hilog.info(DOMAIN, TAG, 'memory pressure: image cache trimmed to 16MB');
    }
  }

  onBackground(): void {
    AppStorage.setOrCreate<boolean>('appForeground', false);
    AppStorage.setOrCreate<boolean>('windowVisible', false);
    Diag.flush();
    hilog.info(DOMAIN, TAG, 'onBackground, diag flush requested');
  }

  onForeground(): void {
    AppStorage.setOrCreate<boolean>('appForeground', true);
    // 自愈：部分设备返回前台只有 onForeground，未必补发 window SHOWN/RESUMED；前台必须恢复可见并解除遮罩。
    AppStorage.setOrCreate<boolean>('windowVisible', true);
    AppStorage.setOrCreate<boolean>('showPrivacyMask', false);
    if (this.isStageActive(this.stageSeq)) {
      this.setPrivacyModeSafely(false, this.stageSeq);
    }
    hilog.info(DOMAIN, TAG, 'onForeground');
    AppRuntime.onForeground();
  }

  onWindowStageWillDestroy(windowStage: window.WindowStage): void {
    if (this.privacyStage !== windowStage) {
      return;
    }
    this.releaseSession();
    hilog.info(DOMAIN, TAG, 'stage will destroy: session released');
  }

  onWindowStageDestroy(): void {
    if (this.privacyStage !== null) {
      this.releaseSession();
    }
    hilog.info(DOMAIN, TAG, 'onWindowStageDestroy');
  }

  onDestroy(): void {
    if (this.privacyStage !== null) {
      this.releaseSession();
    }
  }

  /** 幂等释放：先失效会话，再注销与当前 Stage/Window 绑定的回调。 */
  private releaseSession(): void {
    const stage: window.WindowStage | null = this.privacyStage;
    const stageHandler: ((event: window.WindowStageLifecycleEventType) => void) | null = this.stageChangedHandler;
    const runtimeSessionId: number = this.runtimeSessionId;
    this.stageActive = false;
    this.runtimeSessionId = 0;
    AppRuntime.endWindowSession(runtimeSessionId);
    this.stageSeq++;
    this.privacyModeSeq++;
    this.privacyModeWanted = false;
    this.privacyStage = null;
    this.mainWindow = null;
    AppStorage.setOrCreate<boolean>('showPrivacyMask', false);
    AppStorage.setOrCreate<boolean>('appForeground', false);
    AppStorage.setOrCreate<boolean>('windowVisible', false);

    if (stage !== null && stageHandler !== null) {
      try {
        stage.off('windowStageLifecycleEvent', stageHandler);
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'stage lifecycle listener removal failed');
      }
    }
    this.stageChangedHandler = null;
    this.unbindAvoidArea();
    this.avoidChangedHandler = null;
  }
}
