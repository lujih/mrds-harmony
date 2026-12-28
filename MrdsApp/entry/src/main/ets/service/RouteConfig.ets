import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { SiteConfig } from '../common/SiteConfig';
import { Fetched, HttpClient } from '../net/HttpClient';
import { DEFAULT_PARSER_RULES, ParserConfig, RoutesRules } from './ParserConfig';

/** 远程线路配置正文；schema 用于后续无破坏升级。 */
export interface RouteConfigPayload {
  schema: number;
  version: number;
  updatedAt: string;
  minClientVersion: number;
  routes: RoutesRules;
}

interface SignedRouteEnvelope {
  schema: number;
  keyId: string;
  alg: string;
  payload: string;
  signature: string;
}

class VerifiedRouteConfig {
  payload: RouteConfigPayload;
  rawPayload: string;

  constructor(payload: RouteConfigPayload, rawPayload: string) {
    this.payload = payload;
    this.rawPayload = rawPayload;
  }
}

export class RouteConfigRefreshResult {
  ok: boolean = false;
  changed: boolean = false;
  skipped: boolean = false;
  updateRequired: boolean = false;
  version: number = 0;
  source: string = '';
  message: string = '';
}

export class RouteConfigSnapshot {
  version: number = 0;
  updatedAt: string = '';
  source: string = '';
  lastSuccessAt: number = 0;
  lastCheckedAt: number = 0;
  lastError: string = '';
}

/** 内置兜底配置。远程 routes.json 的版本必须更高才会覆盖它。 */
export const DEFAULT_ROUTE_CONFIG_PAYLOAD: RouteConfigPayload = {
  schema: 1,
  version: 1,
  updatedAt: '2026-12-29',
  minClientVersion: SiteConfig.APP_VERSION_CODE,
  routes: DEFAULT_PARSER_RULES.routes
};

/**
 * 发布页寻址配置：
 * - routes.json 由独立稳定域名托管，不依赖发布页自身域名；
 * - ECC256|SHA256 签名验证后才接受，校验 schema/长度/正则/HTTPS；
 * - 先读本地最后可用配置，再单飞刷新；所有失败都保留当前配置；
 * - 点击“同步”时强制刷新，随后由 DomainResolver 用新种子重解析。
 */
export class RouteConfig {
  private static readonly SCHEMA: number = 1;
  private static readonly TTL_MS: number = 30 * 60 * 1000;
  private static readonly MAX_ENVELOPE_CHARS: number = 32768;
  private static readonly MAX_PAYLOAD_BYTES: number = 16384;
  private static pref: preferences.Preferences | null = null;
  private static current: RouteConfigPayload = DEFAULT_ROUTE_CONFIG_PAYLOAD;
  private static source: string = '内置';
  private static lastSuccessAt: number = 0;
  private static lastCheckedAt: number = 0;
  private static lastError: string = '';
  private static inflight: Promise<RouteConfigRefreshResult> | null = null;

  static async init(context: common.UIAbilityContext): Promise<void> {
    try {
      const opts: preferences.Options = { name: 'mrds_route_config' };
      RouteConfig.pref = await preferences.getPreferences(context, opts);
      const raw: string = RouteConfig.pref.getSync('payload', '') as string;
      const cached: RouteConfigPayload | null = RouteConfig.parsePayload(raw);
      if (cached !== null && cached.version >= DEFAULT_ROUTE_CONFIG_PAYLOAD.version &&
        cached.minClientVersion <= SiteConfig.APP_VERSION_CODE) {
        RouteConfig.current = cached;
        RouteConfig.source = '缓存';
      }
    } catch (e) {
      console.warn('RouteConfig init failed: ' + JSON.stringify(e));
    }
    RouteConfig.refresh(false).catch(() => {
    });
  }

  static routes(): RoutesRules {
    return RouteConfig.current.routes;
  }

  static version(): number {
    return RouteConfig.current.version;
  }

  static updatedAt(): string {
    return RouteConfig.current.updatedAt;
  }

  static snapshot(): RouteConfigSnapshot {
    const out: RouteConfigSnapshot = new RouteConfigSnapshot();
    out.version = RouteConfig.current.version;
    out.updatedAt = RouteConfig.current.updatedAt;
    out.source = RouteConfig.source;
    out.lastSuccessAt = RouteConfig.lastSuccessAt;
    out.lastCheckedAt = RouteConfig.lastCheckedAt;
    out.lastError = RouteConfig.lastError;
    return out;
  }

  static async refresh(force: boolean = false): Promise<RouteConfigRefreshResult> {
    const now: number = Date.now();
    if (!force && RouteConfig.lastSuccessAt > 0 && now - RouteConfig.lastSuccessAt < RouteConfig.TTL_MS) {
      const skipped: RouteConfigRefreshResult = RouteConfig.result(true, false, false, false,
        '线路配置仍在有效期内');
      skipped.skipped = true;
      return skipped;
    }
    if (RouteConfig.inflight !== null) {
      return RouteConfig.inflight;
    }
    const task: Promise<RouteConfigRefreshResult> = RouteConfig.doRefresh();
    RouteConfig.inflight = task;
    try {
      return await task;
    } finally {
      RouteConfig.inflight = null;
    }
  }

  private static async doRefresh(): Promise<RouteConfigRefreshResult> {
    RouteConfig.lastCheckedAt = Date.now();
    const urls: string[] = SiteConfig.routeConfigUrls();
    const tasks: Promise<string>[] = [];
    for (let i = 0; i < urls.length; i++) {
      tasks.push(RouteConfig.fetchEnvelope(urls[i]));
    }
    const responses: string[] = await Promise.all(tasks);
    let failure: string = '';
    let updateRequired: RouteConfigRefreshResult | null = null;
    for (let i = 0; i < responses.length; i++) {
      const raw: string = responses[i];
      if (raw.length === 0) {
        failure = '线路配置网络不可用';
        continue;
      }
      const verified: VerifiedRouteConfig | null = await RouteConfig.verifyEnvelope(raw);
      if (verified === null) {
        failure = '线路配置签名或格式无效';
        console.warn('route config rejected: ' + HttpClient.originOf(urls[i]));
        continue;
      }
      const next: RouteConfigPayload = verified.payload;
      if (next.minClientVersion > SiteConfig.APP_VERSION_CODE) {
        failure = '线路配置需要更新应用后使用';
        updateRequired = RouteConfig.result(false, false, true, false, failure);
        continue;
      }
      const source: string = HttpClient.originOf(urls[i]);
      if (next.version < RouteConfig.current.version) {
        failure = '线路配置镜像版本较旧';
        continue;
      }
      const changed: boolean = next.version > RouteConfig.current.version;
      if (changed) {
        RouteConfig.current = next;
        await RouteConfig.persist(verified.rawPayload, source);
      }
      RouteConfig.source = source;
      RouteConfig.lastSuccessAt = Date.now();
      RouteConfig.lastError = '';
      const result: RouteConfigRefreshResult = RouteConfig.result(true, changed, false, false,
        changed ? '线路配置已更新到 v' + next.version.toString() : '线路配置已是最新');
      console.info('route config -> v' + next.version.toString() + ' source=' + source +
        (changed ? ' updated' : ' unchanged'));
      return result;
    }
    RouteConfig.lastError = failure.length > 0 ? failure : '线路配置暂不可用';
    console.warn('route config unavailable: ' + RouteConfig.lastError +
      '; keep v' + RouteConfig.current.version.toString());
    if (updateRequired !== null) {
      return updateRequired;
    }
    return RouteConfig.result(false, false, false, false,
      RouteConfig.lastError + '，已保留最后可用配置 v' + RouteConfig.current.version.toString());
  }

  private static result(ok: boolean, changed: boolean, updateRequired: boolean,
    skipped: boolean, message: string): RouteConfigRefreshResult {
    const out: RouteConfigRefreshResult = new RouteConfigRefreshResult();
    out.ok = ok;
    out.changed = changed;
    out.updateRequired = updateRequired;
    out.skipped = skipped;
    out.version = RouteConfig.current.version;
    out.source = RouteConfig.source;
    out.message = message;
    return out;
  }

  private static async fetchEnvelope(url: string): Promise<string> {
    try {
      const res: Fetched = await HttpClient.fetchPageQuick(url, '');
      return res.html.length <= RouteConfig.MAX_ENVELOPE_CHARS ? res.html : '';
    } catch (e) {
      console.info('route config fetch fail ' + HttpClient.originOf(url));
      return '';
    }
  }

  private static async persist(rawPayload: string, source: string): Promise<void> {
    if (RouteConfig.pref === null) {
      return;
    }
    try {
      await RouteConfig.pref.put('payload', rawPayload);
      await RouteConfig.pref.put('source', source);
      await RouteConfig.pref.flush();
    } catch (e) {
      console.warn('route config persist failed');
    }
  }

  /** 校验信封与签名；只有验签通过后才解析正文。 */
  private static async verifyEnvelope(raw: string): Promise<VerifiedRouteConfig | null> {
    try {
      if (raw.length === 0 || raw.length > RouteConfig.MAX_ENVELOPE_CHARS) {
        return null;
      }
      const env: SignedRouteEnvelope = JSON.parse(raw) as SignedRouteEnvelope;
      if (env === null || env.schema !== RouteConfig.SCHEMA ||
        env.keyId !== SiteConfig.ROUTE_CONFIG_KEY_ID || env.alg !== 'ECC256|SHA256' ||
        typeof env.payload !== 'string' || typeof env.signature !== 'string') {
        return null;
      }
      const payloadBytes: Uint8Array | null = RouteConfig.decodeBase64(env.payload);
      const signatureBytes: Uint8Array | null = RouteConfig.decodeBase64(env.signature);
      const publicKeyBytes: Uint8Array | null = RouteConfig.decodeBase64(SiteConfig.ROUTE_CONFIG_PUBLIC_KEY);
      if (payloadBytes === null || signatureBytes === null || publicKeyBytes === null ||
        payloadBytes.length === 0 || payloadBytes.length > RouteConfig.MAX_PAYLOAD_BYTES ||
        signatureBytes.length < 64 || signatureBytes.length > 80) {
        return null;
      }
      const generator: cryptoFramework.AsyKeyGenerator = cryptoFramework.createAsyKeyGenerator('ECC256');
      const pubBlob: cryptoFramework.DataBlob = { data: publicKeyBytes };
      const keyPair: cryptoFramework.KeyPair = await generator.convertKey(pubBlob, null);
      const verifier: cryptoFramework.Verify = cryptoFramework.createVerify('ECC256|SHA256');
      await verifier.init(keyPair.pubKey);
      const dataBlob: cryptoFramework.DataBlob = { data: payloadBytes };
      const signBlob: cryptoFramework.DataBlob = { data: signatureBytes };
      const verified: boolean = await verifier.verify(dataBlob, signBlob);
      if (!verified) {
        return null;
      }
      const rawPayload: string = util.TextDecoder.create('utf-8').decodeToString(payloadBytes);
      const payload: RouteConfigPayload | null = RouteConfig.parsePayload(rawPayload);
      return payload === null ? null : new VerifiedRouteConfig(payload, rawPayload);
    } catch (e) {
      return null;
    }
  }

  private static parsePayload(raw: string): RouteConfigPayload | null {
    if (raw.length === 0 || raw.length > RouteConfig.MAX_PAYLOAD_BYTES) {
      return null;
    }
    try {
      const payload: RouteConfigPayload = JSON.parse(raw) as RouteConfigPayload;
      if (payload === null || typeof payload !== 'object' || payload.schema !== RouteConfig.SCHEMA ||
        typeof payload.version !== 'number' || !Number.isInteger(payload.version) || payload.version < 1 ||
        typeof payload.updatedAt !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(payload.updatedAt) ||
        typeof payload.minClientVersion !== 'number' || !Number.isInteger(payload.minClientVersion) ||
        payload.minClientVersion < 0 || payload.routes === undefined || payload.routes === null ||
        !ParserConfig.isValidRoutes(payload.routes)) {
        return null;
      }
      return payload;
    } catch (e) {
      return null;
    }
  }

  /** 标准/URL 安全 Base64 解码；格式不合法时返回 null。 */
  private static decodeBase64(input: string): Uint8Array | null {
    if (input.length === 0 || input.length > RouteConfig.MAX_ENVELOPE_CHARS) {
      return null;
    }
    let text: string = input.replace(/-/g, '+').replace(/_/g, '/');
    while (text.length % 4 !== 0) {
      text += '=';
    }
    if (!/^[A-Za-z0-9+/]*={0,2}$/.test(text)) {
      return null;
    }
    const alphabet: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    const bytes: number[] = [];
    for (let i = 0; i < text.length; i += 4) {
      const c0: string = text.charAt(i);
      const c1: string = text.charAt(i + 1);
      const c2: string = text.charAt(i + 2);
      const c3: string = text.charAt(i + 3);
      const v0: number = alphabet.indexOf(c0);
      const v1: number = alphabet.indexOf(c1);
      if (v0 < 0 || v1 < 0) {
        return null;
      }
      bytes.push((v0 << 2) | (v1 >> 4));
      if (c2 === '=') {
        if (c3 !== '=' || i + 4 !== text.length) {
          return null;
        }
        break;
      }
      const v2: number = alphabet.indexOf(c2);
      if (v2 < 0) {
        return null;
      }
      bytes.push(((v1 & 15) << 4) | (v2 >> 2));
      if (c3 === '=') {
        if (i + 4 !== text.length) {
          return null;
        }
        break;
      }
      const v3: number = alphabet.indexOf(c3);
      if (v3 < 0) {
        return null;
      }
      bytes.push(((v2 & 3) << 6) | v3);
    }
    const out: Uint8Array = new Uint8Array(bytes.length);
    for (let i = 0; i < bytes.length; i++) {
      out[i] = bytes[i];
    }
    return out;
  }
}
