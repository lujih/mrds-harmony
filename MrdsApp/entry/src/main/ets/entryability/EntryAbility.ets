import { SiteConfig } from '../common/SiteConfig';
import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hiAppEvent, hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { Diag } from '../service/Diag';
import { HttpCache } from '../service/HttpCache';
import { OfflineService } from '../service/OfflineService';
import { VideoDownloadService } from '../service/VideoDownloadService';
import { ParserConfig } from '../service/ParserConfig';
import { RouteConfig, RouteConfigRefreshResult } from '../service/RouteConfig';
import { DomainResolver } from '../service/DomainResolver';
import { Store } from '../service/Store';
import { ImageLoader } from '../service/ImageLoader';

const DOMAIN = 0x1001;
const TAG = 'MrdsAbility';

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
  /** 隐私遮罩监听的 WindowStage；销毁时解绑 windowStageLifecycleEvent。 */
  private privacyStage: window.WindowStage | null = null;
  /** 主窗口：切后台时临时开启系统隐私模式，保证最近任务卡片不显示业务内容。 */
  private mainWindow: window.Window | null = null;
  private privacyModeSeq: number = 0;
  private privacyModeQueue: Promise<void> = Promise.resolve();

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    EntryAbility.startAt = Date.now();
    Diag.markLaunchStart();
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'setColorMode failed: %{public}s', JSON.stringify(err));
    }
    AppStorage.setOrCreate<string>('baseUrl', Store.DEFAULT_BASE);
    hilog.info(DOMAIN, TAG, 'onCreate');
  }

  /** 订阅系统崩溃/卡顿事件，写入本机诊断记录 */
  private registerCrashWatcher(): void {
    try {
      const watcher: hiAppEvent.Watcher = {
        name: 'mrds_crash',
        appEventFilters: [
          {
            domain: hiAppEvent.domain.OS,
            names: [hiAppEvent.event.APP_CRASH, hiAppEvent.event.APP_FREEZE]
          }
        ],
        // 官方要求：onTrigger 必须与 triggerCondition 同时传入才会触发（默认不触发）
        triggerCondition: { row: 1 },
        onTrigger: (curRow: number, curSize: number, holder: hiAppEvent.AppEventPackageHolder) => {
          let size: number = 0;
          try {
            const pkg: hiAppEvent.AppEventPackage = holder.takeNext();
            size = pkg !== undefined && pkg !== null ? pkg.size : 0;
          } catch (e) {
            size = 0;
          }
          Diag.setCrashNote('崩溃/卡顿 ' + curRow.toString() + ' 条，最近包 ' + size.toString() + 'B @ ' +
            new Date().toLocaleString());
          hilog.warn(DOMAIN, TAG, 'crash event captured: count=%{public}d bytes=%{public}d', curRow, curSize);
        }
      };
      hiAppEvent.addWatcher(watcher);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'addWatcher failed: %{public}s', JSON.stringify(e));
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    AppStorage.setOrCreate<boolean>('showPrivacyMask', false);
    try {
      this.mainWindow = windowStage.getMainWindowSync();
    } catch (e) {
      this.mainWindow = null;
      hilog.warn(DOMAIN, TAG, 'get main window for privacy mode failed: %{public}s', JSON.stringify(e));
    }
    this.registerPrivacyMaskLifecycle(windowStage);
    this.bootstrap(windowStage);
  }

  /**
   * 串行切换系统隐私模式；只保留最后一次目标状态，避免快速前后台切换时异步调用乱序。
   * 系统隐私模式会让处于后台的窗口在最近任务中显示隐私遮罩；回到前台前关闭，前台截屏不受影响。
   */
  private setPrivacyModeSafely(enabled: boolean): void {
    const seq: number = ++this.privacyModeSeq;
    this.privacyModeQueue = this.privacyModeQueue.then(async (): Promise<void> => {
      if (seq !== this.privacyModeSeq) {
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
        hilog.warn(DOMAIN, TAG, 'privacy window mode=%{public}s failed: %{public}s',
          String(enabled), JSON.stringify(e));
      }
    });
  }

  /**
   * 最近任务隐私保护：直接上滑进多任务时窗口先进入 PAUSED（尚未 HIDDEN），
   * 全屏/最大化状态下立刻临时开启系统隐私窗口模式；分屏/自由窗口失焦不开启。
   * 切后台 HIDDEN 再兜底开启一次；回到前台 SHOWN/RESUMED/onForeground 立即关闭，
   * 保证前台截屏、录屏正常。系统隐私模式负责让多任务卡片显示隐私遮罩。
   */
  private registerPrivacyMaskLifecycle(windowStage: window.WindowStage): void {
    this.privacyStage = windowStage;
    try {
      windowStage.on('windowStageLifecycleEvent', (event: window.WindowStageLifecycleEventType): void => {
        if (event === window.WindowStageLifecycleEventType.PAUSED) {
          if (!Store.privacyProtectEnabled()) {
            AppStorage.setOrCreate<boolean>('showPrivacyMask', false);
            this.setPrivacyModeSafely(false);
            hilog.info(DOMAIN, TAG, 'privacy protection disabled, skip paused mask');
            return;
          }
          // 直接上滑进入最近任务时窗口只进入 PAUSED，不会立即 HIDDEN；此时就要开启遮罩。
          // 分屏/自由窗口失焦时窗口仍可见，不能启用隐私模式，因此按窗口状态排除。
          let shouldMask: boolean = true;
          const win: window.Window | null = this.mainWindow;
          if (win !== null) {
            try {
              const status: window.WindowStatusType = win.getWindowStatus();
              shouldMask = status !== window.WindowStatusType.FLOATING &&
                status !== window.WindowStatusType.SPLIT_SCREEN;
              hilog.info(DOMAIN, TAG, 'window paused status=%{public}d mask=%{public}s',
                status, String(shouldMask));
            } catch (e) {
              hilog.warn(DOMAIN, TAG, 'getWindowStatus on pause failed: %{public}s', JSON.stringify(e));
            }
          }
          if (!shouldMask) {
            return;
          }
          AppStorage.setOrCreate<boolean>('showPrivacyMask', true);
          this.setPrivacyModeSafely(true);
          hilog.info(DOMAIN, TAG, 'privacy mask on (window paused)');
        } else if (event === window.WindowStageLifecycleEventType.HIDDEN) {
          if (!Store.privacyProtectEnabled()) {
            AppStorage.setOrCreate<boolean>('showPrivacyMask', false);
            this.setPrivacyModeSafely(false);
            hilog.info(DOMAIN, TAG, 'privacy protection disabled, skip hidden mask');
            return;
          }
          AppStorage.setOrCreate<boolean>('showPrivacyMask', true);
          this.setPrivacyModeSafely(true);
          hilog.info(DOMAIN, TAG, 'privacy mask on (window hidden)');
        } else if (event === window.WindowStageLifecycleEventType.SHOWN ||
          event === window.WindowStageLifecycleEventType.RESUMED) {
          AppStorage.setOrCreate<boolean>('showPrivacyMask', false);
          this.setPrivacyModeSafely(false);
          hilog.info(DOMAIN, TAG, 'privacy mask off (window shown/resumed)');
        }
      });
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'privacy mask lifecycle listener failed: %{public}s', JSON.stringify(e));
    }
  }

  /**
   * 先完成本地存储/规则/线路的异步水合，再加载第一个 ArkUI 页面。
   * 各服务内部已处理自身异常；这里仍用 try/finally 保证即使有意外失败也能进入页面。
   */
  private async bootstrap(windowStage: window.WindowStage): Promise<void> {
    ImageLoader.init(this.context);
    HttpCache.init(this.context);
    try {
      await Promise.all([
        Store.init(this.context),
        Diag.init(this.context),
        ParserConfig.init(this.context),
        RouteConfig.init(this.context),
        OfflineService.init(this.context)
      ]);
      await DomainResolver.init(this.context);
      if (SiteConfig.DOWNLOAD_ENABLED) {
        await VideoDownloadService.init(this.context);
      }
      this.registerCrashWatcher();
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'bootstrap failed: %{public}s', JSON.stringify(e));
    }
    AppStorage.setOrCreate<boolean>('storeReady', true);
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'loadContent failed: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, 'store ready, base=%{public}s', Store.baseUrl());
      this.applyImmersiveLayout(windowStage);
      if (EntryAbility.startAt > 0) {
        Diag.setColdStart(Date.now() - EntryAbility.startAt);
      }
    });
  }

  /** 沉浸式布局：窗口全屏 + 透明系统栏 + 避让区高度下发到页面 */
  private applyImmersiveLayout(windowStage: window.WindowStage): void {
    try {
      const win: window.Window = windowStage.getMainWindowSync();
      win.setWindowLayoutFullScreen(true).catch((e: Object) => {
        hilog.warn(DOMAIN, TAG, 'full screen failed: %{public}s', JSON.stringify(e));
      });
      const props: window.SystemBarProperties = {
        statusBarColor: '#00000000',
        statusBarContentColor: '#FFFFFF',
        navigationBarColor: '#00000000',
        navigationBarContentColor: '#FFFFFF'
      };
      win.setWindowSystemBarProperties(props).catch((e: Object) => {
        hilog.warn(DOMAIN, TAG, 'system bar style failed: %{public}s', JSON.stringify(e));
      });

      // 窗口背景色与页面地面同色：回弹过冲/边缘过渡区露出的都是这一色，不会出现异色边
      win.setWindowBackgroundColor('#0A0A0C');

      // 避让区合并（官方沉浸式最佳实践）：状态栏 / 系统导航栏 / 导航指示条 / 挖孔区，
      // 挖孔按方向并入对应侧边取最大值，横屏时左右挖孔由 leftAvoid/rightAvoid 下发。
      const publishAvoid = (): void => {
        AppStorage.setOrCreate<number>('topAvoid', Math.max(this.sysTopPx, this.cutTopPx));
        AppStorage.setOrCreate<number>('bottomAvoid',
          Math.max(Math.max(this.sysBottomPx, this.navBottomPx), this.cutBottomPx));
        AppStorage.setOrCreate<number>('leftAvoid', this.cutLeftPx);
        AppStorage.setOrCreate<number>('rightAvoid', this.cutRightPx);
      };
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
      publishAvoid();
      hilog.info(DOMAIN, TAG, 'avoid top=%{public}d bottom=%{public}d left=%{public}d right=%{public}d',
        Math.max(this.sysTopPx, this.cutTopPx),
        Math.max(Math.max(this.sysBottomPx, this.navBottomPx), this.cutBottomPx),
        this.cutLeftPx, this.cutRightPx);

      win.on('avoidAreaChange', (data: window.AvoidAreaOptions) => {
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
        publishAvoid();
      });
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'immersive layout failed: %{public}s', JSON.stringify(e));
    }
  }

  /** 系统内存告警：先压图片缓存，严重时整体释放 */
  onMemoryLevel(level: AbilityConstant.MemoryLevel): void {
    if (level >= AbilityConstant.MemoryLevel.MEMORY_LEVEL_CRITICAL) {
      ImageLoader.releaseAll();
      hilog.warn(DOMAIN, TAG, 'memory critical: image cache released');
    } else if (level >= AbilityConstant.MemoryLevel.MEMORY_LEVEL_MODERATE) {
      ImageLoader.trimToBytes(16 * 1024 * 1024);
      hilog.info(DOMAIN, TAG, 'memory moderate: image cache trimmed to 16MB');
    }
  }

  onBackground(): void {
    Diag.flush();
    hilog.info(DOMAIN, TAG, 'onBackground, diag flushed');
  }

  onForeground(): void {
    this.setPrivacyModeSafely(false);
    hilog.info(DOMAIN, TAG, 'onForeground');
    RouteConfig.refresh(false).then((result: RouteConfigRefreshResult): void => {
      if (result.ok && result.changed) {
        DomainResolver.force().catch(() => {
        });
      }
    }).catch(() => {
    });
  }

  onWindowStageDestroy(): void {
    if (this.privacyStage !== null) {
      try {
        this.privacyStage.off('windowStageLifecycleEvent');
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'privacy mask lifecycle off failed: %{public}s', JSON.stringify(e));
      }
      this.privacyStage = null;
    }
    AppStorage.setOrCreate<boolean>('showPrivacyMask', false);
    this.privacyModeSeq++;
    this.mainWindow = null;
    hilog.info(DOMAIN, TAG, 'onWindowStageDestroy');
  }
}
