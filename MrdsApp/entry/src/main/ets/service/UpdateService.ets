import { bundleManager } from '@kit.AbilityKit';
import { connection, http } from '@kit.NetworkKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { SiteConfig } from '../common/SiteConfig';

/** 应用内更新源：公开仓库的 GitHub Releases 最新正式版本。 */
const RELEASE_API: string = 'https://api.github.com/repos/lujih/mrds-harmony/releases/latest';
const RELEASE_PAGE: string = 'https://github.com/lujih/mrds-harmony/releases/tag/';
const RELEASE_OWNER: string = 'Mrds-HarmonyOS';

/** 调用方传入的代理偏好（对应设置页「HTTP 代理」）。 */
export class UpdateProxy {
  enabled: boolean = false;
  host: string = '127.0.0.1';
  port: number = 7890;
}

/** 一次 GitHub Release 的更新信息（只使用公开字段）。 */
export class ReleaseInfo {
  versionName: string = '';
  notes: string = '';
  /** 规范化后的 GitHub Release 页面，不直接信任 API 返回的跳转地址。 */
  url: string = '';
  sha256: string = '';
  assetName: string = '';
  assetSizeMb: string = '';
}

export class UpdateResult {
  /** latest | new | error */
  status: string = 'error';
  versionName: string = '';
  notes: string = '';
  url: string = '';
  sha256: string = '';
  assetName: string = '';
  assetSizeMb: string = '';
  message: string = '';
  currentName: string = '';
}

interface UpdateResponse {
  status: number;
  body: string;
  headers: Record<string, Object>;
}

/**
 * 应用内更新检查（对齐 Bika-HarmonyOS 的 GitHub Release 口径）：
 * - 独立访问仓库最新正式 Release，不复用站点线路/代理/IP 路由；
 * - 版本号按数字比较 vMAJOR.MINOR.PATCH，拒绝草稿、预发布与非版本 tag；
 * - 默认 no-proxy；用户启用自定义代理时只走该代理；
 * - RCP 失败后由独立 HTTP 请求兜底，所有会话/请求对象在 finally 关闭；
 * - 仅提示并跳转规范化的 Release 页面，不静默下载安装。
 */
export class UpdateService {
  private static rateLimitUntil: number = 0;
  private static sessionGuard: () => boolean = (): boolean => true;

  static setSessionGuard(guard: () => boolean): void {
    UpdateService.sessionGuard = guard;
  }

  private static resolveGuard(isActive?: () => boolean): () => boolean {
    const session: () => boolean = UpdateService.sessionGuard;
    if (isActive === undefined) {
      return session;
    }
    return (): boolean => session() && isActive();
  }

  private static aborted(): Error {
    return new Error('更新检查已取消');
  }

  private static headers(): Record<string, string> {
    return {
      'Accept': 'application/vnd.github+json',
      'User-Agent': RELEASE_OWNER,
      'X-GitHub-Api-Version': '2022-11-28'
    };
  }

  private static versionParts(value: string): number[] {
    const text: string = value.trim().replace(/^[vV]/, '');
    if (!/^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/.test(text)) {
      return [];
    }
    const parts: number[] = text.split('.').map((part: string): number => Number(part));
    return parts.every((part: number): boolean => Number.isSafeInteger(part)) ? parts : [];
  }

  /** 纯数字语义版本比较；无效版本抛错，不把旧版本误报为可更新。 */
  static isNewer(candidate: string, current: string): boolean {
    const next: number[] = UpdateService.versionParts(candidate);
    const local: number[] = UpdateService.versionParts(current);
    if (local.length === 0) {
      throw new Error('无法读取当前版本，请重启应用后重试');
    }
    if (next.length === 0) {
      throw new Error('更新版本信息异常，请稍后重试');
    }
    for (let i = 0; i < 3; i++) {
      if (next[i] !== local[i]) {
        return next[i] > local[i];
      }
    }
    return false;
  }

  private static header(headers: Record<string, Object>, name: string): string {
    const keys: string[] = Object.keys(headers);
    for (let i = 0; i < keys.length; i++) {
      if (keys[i].toLowerCase() === name) {
        const value: Object = headers[keys[i]];
        return value === undefined || value === null ? '' : String(value);
      }
    }
    return '';
  }

  private static parse(response: UpdateResponse): ReleaseInfo {
    const limited: boolean = response.status === 429 || (response.status === 403 &&
      (UpdateService.header(response.headers, 'x-ratelimit-remaining') === '0' ||
        /rate limit/i.test(response.body)));
    if (limited) {
      const now: number = Date.now();
      const retry: number = Number(UpdateService.header(response.headers, 'retry-after'));
      const reset: number = Number(UpdateService.header(response.headers, 'x-ratelimit-reset')) * 1000;
      let wait: number = 60000;
      if (Number.isFinite(retry) && retry > 0) {
        wait = retry * 1000;
      } else if (Number.isFinite(reset) && reset > now) {
        wait = reset - now;
      }
      UpdateService.rateLimitUntil = now + Math.min(24 * 60 * 60 * 1000, Math.max(60000, wait));
      throw new Error('GitHub 请求过于频繁，请稍后再检查更新');
    }
    if (response.status === 404) {
      throw new Error('暂无可用的正式发布版本，请稍后重试');
    }
    if (response.status !== 200) {
      throw new Error('GitHub 更新服务暂不可用（HTTP ' + response.status.toString() + '），请稍后重试');
    }
    let data: Record<string, Object>;
    try {
      const parsed: Object = JSON.parse(response.body) as Object;
      if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
        throw new Error('not an object');
      }
      data = parsed as Record<string, Object>;
    } catch (e) {
      throw new Error('更新服务返回内容异常，请检查网络或代理后重试');
    }
    const rawTag: Object = data['tag_name'];
    if (typeof rawTag !== 'string' || data['draft'] !== false || data['prerelease'] !== false) {
      throw new Error('更新信息不完整，请稍后重试');
    }
    const tag: string = (rawTag as string).trim();
    if (UpdateService.versionParts(tag).length === 0) {
      throw new Error('更新版本信息异常，请稍后重试');
    }
    const notesValue: Object = data['body'];
    const notes: string = typeof notesValue === 'string' ? notesValue as string : '';
    let assetName: string = '';
    let assetSizeMb: string = '';
    let sha256: string = '';
    const rawAssets: Object = data['assets'];
    if (Array.isArray(rawAssets)) {
      const assets: Object[] = rawAssets as Object[];
      for (let i = 0; i < assets.length; i++) {
        const entry: Object = assets[i];
        if (entry === null || typeof entry !== 'object' || Array.isArray(entry)) {
          continue;
        }
        const asset: Record<string, Object> = entry as Record<string, Object>;
        const rawName: Object = asset['name'];
        const rawUrl: Object = asset['browser_download_url'];
        if (typeof rawName !== 'string' || typeof rawUrl !== 'string') {
          continue;
        }
        const name: string = rawName as string;
        if (!name.toLowerCase().endsWith('.hap') || !(rawUrl as string).startsWith('https://')) {
          continue;
        }
        assetName = name;
        const rawSize: Object = asset['size'];
        if (typeof rawSize === 'number' && Number.isFinite(rawSize as number) && (rawSize as number) > 0) {
          assetSizeMb = ((rawSize as number) / 1048576).toFixed(2) + ' MB';
        }
        const rawDigest: Object = asset['digest'];
        if (typeof rawDigest === 'string') {
          const matched: RegExpExecArray | null = /^sha256:([0-9a-fA-F]{64})$/.exec(rawDigest as string);
          if (matched !== null) {
            sha256 = matched[1].toLowerCase();
          }
        }
        break;
      }
    }
    if (assetName.length === 0) {
      throw new Error('最新发布暂无可用安装包，请前往 GitHub 发布页查看');
    }
    UpdateService.rateLimitUntil = 0;
    const info: ReleaseInfo = new ReleaseInfo();
    info.versionName = tag.replace(/^[vV]/, '');
    info.notes = notes;
    info.url = RELEASE_PAGE + encodeURIComponent(tag);
    info.sha256 = sha256;
    info.assetName = assetName;
    info.assetSizeMb = assetSizeMb;
    return info;
  }

  /** 远端通信能力：会话内不跟随重定向（只接受 API 的 200），无系统代理时直连。 */
  private static async viaRcp(isActive: () => boolean): Promise<UpdateResponse> {
    if (!isActive()) {
      throw UpdateService.aborted();
    }
    try {
    const session = rcp.createSession({ requestConfiguration: {
      proxy: 'no-proxy',
      transfer: { timeout: { connectMs: 8000, transferMs: 10000 }, autoRedirect: false }
    } });
    try {
      if (!isActive()) {
        throw UpdateService.aborted();
      }
      const response = await session.fetch(new rcp.Request(RELEASE_API, 'GET', UpdateService.headers()));
      if (!isActive()) {
        throw UpdateService.aborted();
      }
      return {
        status: response.statusCode,
        body: response.toString() ?? '',
        headers: response.headers as Record<string, Object>
      };
} finally {
session.close();
}
    } catch (e) {
      const err: Error = e as Error;
      throw err;
    }
  }

  /** 独立 HTTP 兜底：默认显式关闭系统代理；启用自定义代理时只使用该代理。 */
  private static async viaHttp(proxy: UpdateProxy, isActive: () => boolean): Promise<UpdateResponse> {
    if (!isActive()) {
      throw UpdateService.aborted();
    }
    const request: http.HttpRequest = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: UpdateService.headers(),
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 8000,
        readTimeout: 10000,
        usingCache: false,
        usingProxy: false
      };
      if (proxy.enabled) {
        const custom: connection.HttpProxy = {
          host: proxy.host,
          port: proxy.port,
          exclusionList: []
        };
        options.usingProxy = custom;
      }
      if (!isActive()) {
        throw UpdateService.aborted();
      }
      const response: http.HttpResponse = await request.request(RELEASE_API, options);
      if (!isActive()) {
        throw UpdateService.aborted();
      }
    return {
      status: response.responseCode,
      body: typeof response.result === 'string' ? response.result as string : '',
      headers: response.header as Record<string, Object>
    };
    } catch (e) {
      const err: Error = e as Error;
      throw err;
    } finally {
      request.destroy();
    }
  }

  /** 访问 GitHub Releases API；网络错误附带归一化错误码，限流期间不发新请求。 */
  static async latest(proxy?: UpdateProxy, isActive?: () => boolean): Promise<ReleaseInfo> {
    const guard: () => boolean = UpdateService.resolveGuard(isActive);
    if (!guard()) {
      throw UpdateService.aborted();
    }
    const useProxy: UpdateProxy = proxy ?? new UpdateProxy();
    if (Date.now() < UpdateService.rateLimitUntil) {
      throw new Error('GitHub 请求过于频繁，请稍后再检查更新');
    }
    let response: UpdateResponse | undefined = undefined;
    let lastCode: number = 0;
    if (!useProxy.enabled) {
      try {
        response = await UpdateService.viaRcp(guard);
      } catch (err) {
        if (!guard()) {
          throw UpdateService.aborted();
        }
        lastCode = Number((err as BusinessError).code) || 0;
        console.warn('[UpdateService] rcp connection failed, code=' + lastCode.toString());
      }
      if (response !== undefined) {
        if (!guard()) {
          throw UpdateService.aborted();
        }
        return UpdateService.parse(response);
      }
    }
    if (!guard()) {
      throw UpdateService.aborted();
    }
    try {
      response = await UpdateService.viaHttp(useProxy, guard);
    } catch (err) {
      if (!guard()) {
        throw UpdateService.aborted();
      }
      lastCode = Number((err as BusinessError).code) || 0;
      console.warn('[UpdateService] http connection failed, code=' + lastCode.toString());
    }
    if (response !== undefined) {
      if (!guard()) {
        throw UpdateService.aborted();
      }
      return UpdateService.parse(response);
    }
    if (lastCode === 2300028 || lastCode === 1007900028) {
      throw new Error('连接 GitHub 超时，请检查网络或代理后重试');
    }
    const hint: string = useProxy.enabled ? '无法通过自定义代理连接 GitHub，请检查代理设置后重试' :
      '无法连接 GitHub，请检查网络或代理后重试';
    throw new Error(hint + (lastCode > 0 ? '（代码 ' + lastCode.toString() + '）' : ''));
  }

  static currentName(): string {
    try {
      const info: bundleManager.BundleInfo =
        bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      return info.versionName;
    } catch (e) {
      return SiteConfig.APP_VERSION;
    }
  }

  /** 返回供页面直接使用的检查结果；网络/解析/限流错误不向 UI 抛出未处理异常。 */
  static async check(proxy?: UpdateProxy, isActive?: () => boolean): Promise<UpdateResult> {
    const result: UpdateResult = new UpdateResult();
    result.currentName = UpdateService.currentName();
    try {
      const info: ReleaseInfo = await UpdateService.latest(proxy, isActive);
      result.versionName = info.versionName;
      result.notes = info.notes;
      result.url = info.url;
      result.sha256 = info.sha256;
      result.assetName = info.assetName;
      result.assetSizeMb = info.assetSizeMb;
      const newer: boolean = UpdateService.isNewer(info.versionName, result.currentName);
      result.status = newer ? 'new' : 'latest';
      result.message = newer ? '发现新版本 v' + info.versionName : '当前已是最新版本 v' + result.currentName;
    } catch (e) {
      const err: Error = e as Error;
      result.status = 'error';
      result.message = err.message !== undefined && err.message.length > 0 ? err.message : '检查更新失败';
    }
    return result;
  }
}
