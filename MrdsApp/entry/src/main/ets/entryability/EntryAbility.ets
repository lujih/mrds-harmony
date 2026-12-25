import { SiteConfig } from '../common/SiteConfig';
import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hiAppEvent, hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { Diag } from '../service/Diag';
import { HttpCache } from '../service/HttpCache';
import { OfflineService } from '../service/OfflineService';
import { VideoDownloadService } from '../service/VideoDownloadService';
import { ParserConfig } from '../service/ParserConfig';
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

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    EntryAbility.startAt = Date.now();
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
    this.registerPrivacyMaskLifecycle(windowStage);
    this.bootstrap(windowStage);
  }

  /**
   * 仅后台显示隐私遮罩：HIDDEN（窗口隐藏前）打开，SHOWN（窗口重新显示）关闭。
   * 不用 PAUSED/RESUMED，避免分屏/自由窗口仍可见时误遮罩；也不启用隐私窗口，
   * 保证用户在前台截屏、录屏完全不受影响。
   */
  private registerPrivacyMaskLifecycle(windowStage: window.WindowStage): void {
    this.privacyStage = windowStage;
    try {
      windowStage.on('windowStageLifecycleEvent', (event: window.WindowStageLifecycleEventType): void => {
        if (event === window.WindowStageLifecycleEventType.HIDDEN) {
          AppStorage.setOrCreate<boolean>('showPrivacyMask', true);
          hilog.info(DOMAIN, TAG, 'privacy mask on (window hidden)');
        } else if (event === window.WindowStageLifecycleEventType.SHOWN) {
          AppStorage.setOrCreate<boolean>('showPrivacyMask', false);
          hilog.info(DOMAIN, TAG, 'privacy mask off (window shown)');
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
    hilog.info(DOMAIN, TAG, 'onForeground');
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
    hilog.info(DOMAIN, TAG, 'onWindowStageDestroy');
  }
}
