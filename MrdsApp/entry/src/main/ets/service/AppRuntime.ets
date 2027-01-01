import { common } from '@kit.AbilityKit';
import { hiAppEvent, hilog } from '@kit.PerformanceAnalysisKit';
import { HttpClient } from '../net/HttpClient';
import { SiteConfig } from '../common/SiteConfig';
import { ConsentStore } from './ConsentStore';
import { Diag } from './Diag';
import { DomainResolver } from './DomainResolver';
import { HttpCache } from './HttpCache';
import { ImageLoader } from './ImageLoader';
import { OfflineService } from './OfflineService';
import { ParserConfig } from './ParserConfig';
import { RouteConfig, RouteConfigRefreshResult } from './RouteConfig';
import { SiteService } from './SiteService';
import { Store } from './Store';
import { UpdateService } from './UpdateService';
import { VideoDownloadService } from './VideoDownloadService';

const DOMAIN = 0x1001;
const TAG = 'MrdsRuntime';

/**
 * 已获隐私同意后的业务初始化编排。
 *
 * EntryAbility 只做最小预启动并加载隐私门；真正会读取业务数据、联网或恢复任务的服务
 * 都在这里统一启动。窗口会话、当前窗口的授权读取结果、业务就绪和下载初始化状态分开维护，
 * 避免旧窗口的进程级状态在新窗口授权尚未确认时触发网络或延迟任务。
 */
export class AppRuntime {
  private static ready: boolean = false;
  private static booting: Promise<boolean> | null = null;
  private static bootingSessionId: number = 0;

  private static nextSessionId: number = 0;
  private static activeSessionId: number = 0;
  private static activeContext: common.UIAbilityContext | null = null;
  /** 当前窗口的 ConsentStore.init 已完成；此前不得沿用上一窗口的授权/就绪状态联网。 */
  private static sessionConsentReady: boolean = false;

  private static postStartupTimer: number = -1;
  private static postStartupSessionId: number = 0;
  private static deferredMaintenanceDone: boolean = false;
  private static offlineResumePending: boolean = true;
  private static downloadState: string = 'idle';
  private static downloadInitSessionId: number = 0;

  private static lastRouteProbeSequence: number = -1;
  private static pendingRouteSequence: number = 0;
  private static inFlightRouteSequence: number = 0;

  private static crashWatcher: hiAppEvent.Watcher | null = null;
  private static crashHolder: hiAppEvent.AppEventPackageHolder | null = null;

  static isReady(): boolean {
    return AppRuntime.ready;
  }

  /**
   * 为当前窗口分配进程内唯一会话编号并绑定 context。
   * 旧会话的在途初始化与延迟任务会因编号失效而自动作废。
   */
  static beginWindowSession(context: common.UIAbilityContext): number {
    AppRuntime.cancelPostStartup();
    if (AppRuntime.downloadState === 'starting') {
      AppRuntime.downloadState = 'idle';
      AppRuntime.downloadInitSessionId = 0;
    }
    AppRuntime.nextSessionId++;
    AppRuntime.activeSessionId = AppRuntime.nextSessionId;
    AppRuntime.activeContext = context;
    AppRuntime.sessionConsentReady = false;
    AppRuntime.offlineResumePending = true;
    // 每个窗口的 guard 固定绑定本窗口 sessionId；后续窗口创建不得让旧窗口闭包重新变为有效。
    const sessionId: number = AppRuntime.activeSessionId;
    const windowGuard: () => boolean = (): boolean => AppRuntime.isSessionAuthorized(sessionId);
    DomainResolver.setSessionGuard(windowGuard);
    OfflineService.setAuthorizationGuard(windowGuard);
    HttpClient.setSessionGuard(windowGuard);
    SiteService.setSessionGuard(windowGuard);
    VideoDownloadService.setAuthorizationGuard(windowGuard);
    ImageLoader.setSessionGuard(windowGuard);
    UpdateService.setSessionGuard(windowGuard);
    return AppRuntime.activeSessionId;
  }

  /** 当前窗口完成 ConsentStore.init 后调用；旧窗口迟到的完成回调不得生效。 */
  static completeWindowConsent(sessionId: number): void {
    if (AppRuntime.activeSessionId !== sessionId) {
      return;
    }
    AppRuntime.sessionConsentReady = true;
    if (AppRuntime.ready && AppRuntime.isSessionAuthorized(sessionId) && AppRuntime.activeContext !== null) {
      AppRuntime.schedulePostStartup(AppRuntime.activeContext, sessionId);
      AppRuntime.resumeOfflineIfNeeded();
      VideoDownloadService.resumeQueue();
      AppRuntime.flushPendingRouteProbe(sessionId);
    }
  }

  static endWindowSession(sessionId: number): void {
    if (AppRuntime.activeSessionId === sessionId) {
      AppRuntime.activeSessionId = 0;
      AppRuntime.activeContext = null;
      AppRuntime.sessionConsentReady = false;
    }
    if (AppRuntime.postStartupSessionId === sessionId) {
      AppRuntime.cancelPostStartup();
    }
    if (AppRuntime.downloadInitSessionId === sessionId) {
      AppRuntime.downloadState = 'idle';
      AppRuntime.downloadInitSessionId = 0;
    }
  }

  private static isSessionActive(sessionId: number): boolean {
    return sessionId > 0 && AppRuntime.activeSessionId === sessionId;
  }

  private static isSessionAuthorized(sessionId: number): boolean {
    return AppRuntime.isSessionActive(sessionId) && AppRuntime.sessionConsentReady &&
      ConsentStore.isAccepted();
  }

  /** 前后台切换时由入口调用；授权读取未完成、读取失败或业务未就绪时绝不发起线路刷新。 */
  static onForeground(): void {
    const sessionId: number = AppRuntime.activeSessionId;
    if (!AppRuntime.isSessionAuthorized(sessionId) || !AppRuntime.ready) {
      return;
    }
    if (AppRuntime.activeContext !== null) {
      AppRuntime.schedulePostStartup(AppRuntime.activeContext, sessionId);
    }
    AppRuntime.resumeOfflineIfNeeded();
    VideoDownloadService.resumeQueue();
    AppRuntime.flushPendingRouteProbe(sessionId);
    AppRuntime.refreshRoutesForSession(sessionId);
  }

  /**
   * 启动业务服务。未取得当前窗口的有效授权或会话已失效时直接拒绝。
   * 即使业务已经 ready，也统一经过这里处理延迟任务补偿与待探测线路快照。
   */
  static async startAfterConsent(context: common.UIAbilityContext): Promise<boolean> {
    const sessionId: number = AppRuntime.activeSessionId;
    if (!AppRuntime.isSessionAuthorized(sessionId)) {
      return false;
    }
    if (AppRuntime.ready) {
      AppRuntime.flushPendingRouteProbe(sessionId);
      AppRuntime.schedulePostStartup(context, sessionId);
      AppRuntime.resumeOfflineIfNeeded();
      VideoDownloadService.resumeQueue();
      return true;
    }
    if (AppRuntime.booting !== null && AppRuntime.bootingSessionId === sessionId) {
      return AppRuntime.booting;
    }
    const task: Promise<boolean> = AppRuntime.boot(context, sessionId);
    AppRuntime.booting = task;
    AppRuntime.bootingSessionId = sessionId;
    return task;
  }

  private static async boot(context: common.UIAbilityContext, sessionId: number): Promise<boolean> {
    try {
      if (!AppRuntime.isSessionAuthorized(sessionId)) {
        return false;
      }
      ImageLoader.init(context);
      HttpCache.init(context);
      // Store.init 是唯一直接发布 storeReady 的服务；先单独串行并在其内部校验会话。
      const storeOk: boolean = await Store.init(context, (): boolean => AppRuntime.isSessionActive(sessionId));
      if (!storeOk || !AppRuntime.isSessionActive(sessionId)) {
        return false;
      }
      await Promise.all([
        Diag.init(context),
        ParserConfig.init(context),
        RouteConfig.init(context),
        OfflineService.init(context)
      ]);
      if (!AppRuntime.isSessionActive(sessionId)) {
        return false;
      }
      // 首次刷新结果若带来新快照，必须在 DomainResolver.init 完成后再触发候选探测。
      const routeRefresh: Promise<RouteConfigRefreshResult> = RouteConfig.refresh(false);
      await DomainResolver.init(context);
      AppRuntime.consumeRouteRefresh(routeRefresh, sessionId);
      if (!AppRuntime.isSessionActive(sessionId)) {
        return false;
      }
      AppRuntime.registerCrashWatcher();
      const launchElapsed: number = AppStorage.get<number>('launchElapsedMs') ?? 0;
      if (launchElapsed > 0) {
        Diag.setColdStart(launchElapsed);
      }
      if (!AppRuntime.isSessionActive(sessionId)) {
        return false;
      }
      AppRuntime.ready = true;
      AppRuntime.schedulePostStartup(context, sessionId);
      AppRuntime.flushPendingRouteProbe(sessionId);
      VideoDownloadService.resumeQueue();
      hilog.info(DOMAIN, TAG, 'business services ready');
      return true;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'business init failed');
      return false;
    } finally {
      if (AppRuntime.bootingSessionId === sessionId) {
        AppRuntime.booting = null;
        AppRuntime.bootingSessionId = 0;
      }
    }
  }

  private static refreshRoutesForSession(sessionId: number): void {
    AppRuntime.consumeRouteRefresh(RouteConfig.refresh(false), sessionId);
  }

  /**
   * 首次刷新、前台刷新与关闭后的待处理快照共用同一消费者：
   * - 结果按快照序号去重，多个消费者（如 inflight 合并）只触发一次候选探测；
   * - 会话失效时只记录待处理序号，不调用 DomainResolver.force()；
   * - 当前会话有效时在 DomainResolver.init 完成后或前台直接应用新候选池。
   */
  private static consumeRouteRefresh(task: Promise<RouteConfigRefreshResult>, sessionId: number): void {
    task.then((result: RouteConfigRefreshResult): void => {
      if (result.ok && result.changed) {
        AppRuntime.noteRouteSequence(result.sequence, sessionId);
      }
      // 旧会话迟到的新快照可由当前已经授权的窗口立即消费。
      AppRuntime.flushPendingRouteProbe(AppRuntime.activeSessionId);
    }).catch((): void => {
      AppRuntime.flushPendingRouteProbe(AppRuntime.activeSessionId);
    });
  }

  private static noteRouteSequence(sequence: number, sessionId: number): void {
    if (sequence <= 0 || sequence <= AppRuntime.lastRouteProbeSequence) {
      return;
    }
    if (sequence === AppRuntime.inFlightRouteSequence) {
      return;
    }
    if (!AppRuntime.ready || !AppRuntime.isSessionAuthorized(sessionId) ||
      AppRuntime.inFlightRouteSequence !== 0) {
      AppRuntime.queuePendingRoute(sequence);
      return;
    }
    AppRuntime.startRouteProbe(sequence, sessionId);
  }

  private static flushPendingRouteProbe(sessionId: number): void {
    if (!AppRuntime.ready || AppRuntime.inFlightRouteSequence !== 0) {
      return;
    }
    const sequence: number = AppRuntime.pendingRouteSequence;
    if (sequence <= 0) {
      return;
    }
    if (sequence <= AppRuntime.lastRouteProbeSequence) {
      AppRuntime.pendingRouteSequence = 0;
      return;
    }
    if (!AppRuntime.isSessionAuthorized(sessionId)) {
      return;
    }
    AppRuntime.startRouteProbe(sequence, sessionId);
  }

  private static queuePendingRoute(sequence: number): void {
    if (sequence > AppRuntime.lastRouteProbeSequence && sequence > AppRuntime.pendingRouteSequence) {
      AppRuntime.pendingRouteSequence = sequence;
    }
  }

  private static startRouteProbe(sequence: number, sessionId: number): void {
    if (sequence <= 0 || sequence <= AppRuntime.lastRouteProbeSequence) {
      if (AppRuntime.pendingRouteSequence <= sequence) {
        AppRuntime.pendingRouteSequence = 0;
      }
      return;
    }
    if (!AppRuntime.ready || !AppRuntime.isSessionAuthorized(sessionId) ||
      AppRuntime.inFlightRouteSequence !== 0) {
      AppRuntime.queuePendingRoute(sequence);
      return;
    }
    if (AppRuntime.pendingRouteSequence <= sequence) {
      AppRuntime.pendingRouteSequence = 0;
    }
    AppRuntime.inFlightRouteSequence = sequence;
    DomainResolver.force((): boolean => AppRuntime.isSessionAuthorized(sessionId)).then((status: string): void => {
      if (AppRuntime.inFlightRouteSequence === sequence) {
        AppRuntime.inFlightRouteSequence = 0;
      }
      if (status === 'aborted') {
        AppRuntime.queuePendingRoute(sequence);
        const currentSessionId: number = AppRuntime.activeSessionId;
        if (currentSessionId !== sessionId && AppRuntime.isSessionAuthorized(currentSessionId)) {
          AppRuntime.flushPendingRouteProbe(currentSessionId);
        }
        return;
      }
      if (sequence > AppRuntime.lastRouteProbeSequence) {
        AppRuntime.lastRouteProbeSequence = sequence;
      }
      if (status === 'applied') {
        // 自动解析成功后旧 activeBase 可能仍指向旧线路；保留自定义线路优先级，仅清除会话固定地址。
        SiteService.resetActive();
      }
      AppRuntime.flushPendingRouteProbe(AppRuntime.activeSessionId);
    }).catch((): void => {
      if (AppRuntime.inFlightRouteSequence === sequence) {
        AppRuntime.inFlightRouteSequence = 0;
      }
      if (AppRuntime.isSessionAuthorized(sessionId)) {
        if (sequence > AppRuntime.lastRouteProbeSequence) {
          AppRuntime.lastRouteProbeSequence = sequence;
        }
        AppRuntime.flushPendingRouteProbe(AppRuntime.activeSessionId);
      } else {
        AppRuntime.queuePendingRoute(sequence);
      }
    });
  }

  private static cancelPostStartup(): void {
    if (AppRuntime.postStartupTimer >= 0) {
      clearTimeout(AppRuntime.postStartupTimer);
      AppRuntime.postStartupTimer = -1;
    }
    AppRuntime.postStartupSessionId = 0;
  }

  /**
   * 缓存维护、离线恢复与下载初始化绑定到当前窗口授权会话。
   * 延迟任务被取消后不清除 deferredMaintenanceDone，只有尚未完成的阶段会重新调度。
   */
  private static schedulePostStartup(context: common.UIAbilityContext, sessionId: number): void {
    if (!AppRuntime.ready || !AppRuntime.isSessionAuthorized(sessionId)) {
      return;
    }
    const needMaintenance: boolean = !AppRuntime.deferredMaintenanceDone;
    const needDownload: boolean = SiteConfig.DOWNLOAD_ENABLED &&
      AppRuntime.downloadState !== 'ready' && AppRuntime.downloadState !== 'starting';
    if (!needMaintenance && !needDownload) {
      return;
    }
    if (AppRuntime.postStartupTimer >= 0 && AppRuntime.postStartupSessionId === sessionId) {
      return;
    }
    AppRuntime.cancelPostStartup();
    AppRuntime.postStartupSessionId = sessionId;
    AppRuntime.postStartupTimer = setTimeout((): void => {
      AppRuntime.postStartupTimer = -1;
      if (AppRuntime.postStartupSessionId !== sessionId) {
        return;
      }
      AppRuntime.postStartupSessionId = 0;
      if (!AppRuntime.isSessionAuthorized(sessionId)) {
        return;
      }
      if (!AppRuntime.deferredMaintenanceDone) {
        ImageLoader.scheduleStartupMaintenance();
        AppRuntime.deferredMaintenanceDone = true;
      }
      AppRuntime.resumeOfflineIfNeeded();
      AppRuntime.startDownloadInit(context, sessionId);
      VideoDownloadService.resumeQueue();
    }, 0);
  }

  private static resumeOfflineIfNeeded(): void {
    if (!AppRuntime.offlineResumePending || !AppRuntime.isSessionAuthorized(AppRuntime.activeSessionId)) {
      return;
    }
    AppRuntime.offlineResumePending = false;
    OfflineService.resumePending();
  }

  /**
   * 下载管理器创建是异步的：创建期间仍校验会话，失效时不注册监听、不发布状态；
   * ready/failed 分开记录，失败后下一次启动/前台可再次调度。
   */
  private static startDownloadInit(context: common.UIAbilityContext, sessionId: number): void {
    if (!SiteConfig.DOWNLOAD_ENABLED) {
      AppRuntime.downloadState = 'ready';
      return;
    }
    if (AppRuntime.downloadState === 'starting' || AppRuntime.downloadState === 'ready') {
      return;
    }
    if (!AppRuntime.isSessionAuthorized(sessionId)) {
      return;
    }
    AppRuntime.downloadState = 'starting';
    AppRuntime.downloadInitSessionId = sessionId;
    VideoDownloadService.init(context, (): boolean => AppRuntime.isSessionAuthorized(sessionId))
      .then((ok: boolean): void => {
        if (AppRuntime.downloadInitSessionId !== sessionId) {
          return;
        }
        AppRuntime.downloadInitSessionId = 0;
        if (!AppRuntime.isSessionAuthorized(sessionId)) {
          AppRuntime.downloadState = 'idle';
          return;
        }
        AppRuntime.downloadState = ok ? 'ready' : 'failed';
      })
      .catch((): void => {
        if (AppRuntime.downloadInitSessionId !== sessionId) {
          return;
        }
        AppRuntime.downloadInitSessionId = 0;
        AppRuntime.downloadState = AppRuntime.isSessionAuthorized(sessionId) ? 'failed' : 'idle';
      });
  }

  /**
   * 崩溃/卡顿订阅只在同意后的业务启动阶段注册一次。
   * addWatcher 在订阅失败时可能返回 null；成功对象必须保存以便生命周期管理。
   */
  private static registerCrashWatcher(): void {
    if (AppRuntime.crashWatcher !== null) {
      return;
    }
    try {
      const watcher: hiAppEvent.Watcher = {
        name: 'mrds_crash',
        appEventFilters: [
          {
            domain: hiAppEvent.domain.OS,
            names: [hiAppEvent.event.APP_CRASH, hiAppEvent.event.APP_FREEZE]
          }
        ],
        triggerCondition: { row: 1 },
        onTrigger: (curRow: number, curSize: number, holder: hiAppEvent.AppEventPackageHolder): void => {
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
      const result: hiAppEvent.AppEventPackageHolder = hiAppEvent.addWatcher(watcher);
      if (result === null) {
        hilog.warn(DOMAIN, TAG, 'crash watcher subscribe failed: null holder');
        return;
      }
      AppRuntime.crashWatcher = watcher;
      AppRuntime.crashHolder = result;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'crash watcher subscribe failed');
    }
  }
}
