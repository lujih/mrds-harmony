import { common } from '@kit.AbilityKit';
import { SiteConfig } from '../common/SiteConfig';
import { ParserConfig } from './ParserConfig';
import { RouteConfig } from './RouteConfig';
import { DomainResolver } from './DomainResolver';
import { OfflineService } from './OfflineService';
import { VideoDownloadService } from './VideoDownloadService';

/**
 * 业务运行时初始化：只在隐私同意（并由页面完成年龄确认）后启动。
 * 同意前的启动阶段只能初始化本地存储与隐私门，不得触发规则/线路/站点网络请求。
 */
export class AppRuntime {
  private static started: boolean = false;
  private static starting: Promise<void> | null = null;

  static isStarted(): boolean {
    return AppRuntime.started;
  }

  static async startBusiness(context: common.UIAbilityContext): Promise<void> {
    if (AppRuntime.started) {
      return;
    }
    if (AppRuntime.starting !== null) {
      return AppRuntime.starting;
    }
    const task: Promise<void> = AppRuntime.initBusiness(context);
    AppRuntime.starting = task;
    try {
      await task;
    } finally {
      AppRuntime.starting = null;
    }
  }

  private static async initBusiness(context: common.UIAbilityContext): Promise<void> {
    await Promise.all([
      ParserConfig.init(context),
      RouteConfig.init(context),
      OfflineService.init(context)
    ]);
    await DomainResolver.init(context);
    if (SiteConfig.DOWNLOAD_ENABLED) {
      await VideoDownloadService.init(context);
    }
    AppRuntime.started = true;
    AppStorage.setOrCreate<boolean>('businessReady', true);
  }
}
