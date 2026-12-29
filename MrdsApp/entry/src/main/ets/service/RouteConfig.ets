import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { SiteConfig } from '../common/SiteConfig';
import { Fetched, HttpClient } from '../net/HttpClient';

/** 一个官方角色的线路候选池：后端负责发现与真实性验证，客户端负责本地优选。 */
export interface RoutePool {
  role: string;
  label: string;
  entry: string;
  targets: string[];
}

/** 签名线路快照正文；schema 2 对应控制面后端与客户端候选池架构。 */
export interface RouteConfigPayload {
  schema: number;
  sequence: number;
  generatedAt: string;
  refreshAfterSec: number;
  minClientVersion: number;
  routes: RoutePool[];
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
  sequence: number = 0;
  source: string = '';
  message: string = '';
}

export class RouteConfigSnapshot {
  sequence: number = 0;
  generatedAt: string = '';
  refreshAfterSec: number = 600;
  source: string = '';
  lastSuccessAt: number = 0;
  lastCheckedAt: number = 0;
  lastError: string = '';
}

/** 首次安装或远程不可达时的最小内置快照；序号 0 保证首个正式远程快照 #1 可以替换它。 */
export const DEFAULT_ROUTE_CONFIG_PAYLOAD: RouteConfigPayload = {
  schema: 2,
  sequence: 0,
  generatedAt: '2026-12-29T00:00:00Z',
  refreshAfterSec: 600,
  minClientVersion: SiteConfig.APP_VERSION_CODE,
  routes: [
    {
      role: 'domestic',
      label: '国内访问',
      entry: 'https://mrds116.com',
      targets: []
    },
    {
      role: 'overseas',
      label: '海外访问',
      entry: 'https://mrds.com',
      targets: []
    }
  ]
};

/**
 * 远程签名线路快照：
 * - 数据由 GitHub Actions 根据人工维护的 route-seeds.json 生成并发布到 route-data 分支；
 * - 客户端只认 ECDSA P-256 签名、schema、序号、长度与 HTTPS 公网地址校验后的快照；
 * - 启动读最后可用快照并后台刷新，失败绝不清空最后可用快照；
 * - 点击“同步”强制刷新，随后由 DomainResolver 对候选池做本地真实网络探测。
 */
export class RouteConfig {
  private static readonly SCHEMA: number = 2;
  private static readonly MAX_ENVELOPE_CHARS: number = 65536;
  private static readonly MAX_PAYLOAD_BYTES: number = 49152;
  private static readonly MAX_ROUTE_POOLS: number = 4;
  private static readonly MAX_TARGETS_PER_POOL: number = 10;
  private static pref: preferences.Preferences | null = null;
  private static current: RouteConfigPayload = DEFAULT_ROUTE_CONFIG_PAYLOAD;
  private static source: string = '内置';
  private static lastSuccessAt: number = 0;
  private static lastCheckedAt: number = 0;
  private static lastError: string = '';
  private static inflight: Promise<RouteConfigRefreshResult> | null = null;

  static async init(context: common.UIAbilityContext): Promise<void> {
    try {
      const opts: preferences.Options = { name: 'mrds_route_snapshot' };
      RouteConfig.pref = await preferences.getPreferences(context, opts);
      const raw: string = RouteConfig.pref.getSync('payload', '') as string;
      const cached: RouteConfigPayload | null = RouteConfig.parsePayload(raw);
      if (cached !== null && cached.sequence >= DEFAULT_ROUTE_CONFIG_PAYLOAD.sequence &&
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

  static routes(): RoutePool[] {
    return RouteConfig.current.routes;
  }

  static sequence(): number {
    return RouteConfig.current.sequence;
  }

  static generatedAt(): string {
    return RouteConfig.current.generatedAt;
  }

  static snapshot(): RouteConfigSnapshot {
    const out: RouteConfigSnapshot = new RouteConfigSnapshot();
    out.sequence = RouteConfig.current.sequence;
    out.generatedAt = RouteConfig.current.generatedAt;
    out.refreshAfterSec = RouteConfig.current.refreshAfterSec;
    out.source = RouteConfig.source;
    out.lastSuccessAt = RouteConfig.lastSuccessAt;
    out.lastCheckedAt = RouteConfig.lastCheckedAt;
    out.lastError = RouteConfig.lastError;
    return out;
  }

  /** 设置页用的来源短名称；完整 origin 只写日志与诊断。 */
  static sourceName(source: string): string {
    if (source === '内置' || source === '缓存') {
      return source;
    }
    if (source.indexOf('raw.githubusercontent.com') >= 0) {
      return 'GitHub';
    }
    if (source.indexOf('fastly.jsdelivr.net') >= 0) {
      return 'Fastly';
    }
    if (source.indexOf('gcore.jsdelivr.net') >= 0) {
      return 'Gcore';
    }
    if (source.indexOf('cdn.jsdelivr.net') >= 0) {
      return 'jsDelivr';
    }
    return '远程';
  }

  static async refresh(force: boolean = false): Promise<RouteConfigRefreshResult> {
    const now: number = Date.now();
    const ttlMs: number = Math.max(60, RouteConfig.current.refreshAfterSec) * 1000;
    if (!force && RouteConfig.lastSuccessAt > 0 && now - RouteConfig.lastSuccessAt < ttlMs) {
      const skipped: RouteConfigRefreshResult = RouteConfig.result(true, false, false, false,
        '线路清单仍在有效期内');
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
        failure = '线路清单网络不可用';
        continue;
      }
      const verified: VerifiedRouteConfig | null = await RouteConfig.verifyEnvelope(raw);
      if (verified === null) {
        failure = '线路清单签名或格式无效';
        console.warn('route snapshot rejected: ' + HttpClient.originOf(urls[i]));
        continue;
      }
      const next: RouteConfigPayload = verified.payload;
      if (next.minClientVersion > SiteConfig.APP_VERSION_CODE) {
        failure = '线路清单需要更新应用后使用';
        updateRequired = RouteConfig.result(false, false, true, false, failure);
        continue;
      }
      const source: string = HttpClient.originOf(urls[i]);
      if (next.sequence < RouteConfig.current.sequence) {
        failure = '线路清单镜像序号较旧';
        continue;
      }
      const changed: boolean = next.sequence > RouteConfig.current.sequence;
      if (changed) {
        RouteConfig.current = next;
        await RouteConfig.persist(verified.rawPayload);
      }
      RouteConfig.source = source;
      RouteConfig.lastSuccessAt = Date.now();
      RouteConfig.lastError = '';
      const result: RouteConfigRefreshResult = RouteConfig.result(true, changed, false, false,
        changed ? '线路清单已更新到 #' + next.sequence.toString() : '线路清单已是最新');
      console.info('route snapshot -> #' + next.sequence.toString() + ' source=' + source +
        (changed ? ' updated' : ' unchanged'));
      return result;
    }
    RouteConfig.lastError = failure.length > 0 ? failure : '线路清单暂不可用';
    console.warn('route snapshot unavailable: ' + RouteConfig.lastError +
      '; keep #' + RouteConfig.current.sequence.toString());
    if (updateRequired !== null) {
      return updateRequired;
    }
    return RouteConfig.result(false, false, false, false,
      RouteConfig.lastError + '，已保留最后可用清单 #' + RouteConfig.current.sequence.toString());
  }

  private static result(ok: boolean, changed: boolean, updateRequired: boolean,
    skipped: boolean, message: string): RouteConfigRefreshResult {
    const out: RouteConfigRefreshResult = new RouteConfigRefreshResult();
    out.ok = ok;
    out.changed = changed;
    out.updateRequired = updateRequired;
    out.skipped = skipped;
    out.sequence = RouteConfig.current.sequence;
    out.source = RouteConfig.source;
    out.message = message;
    return out;
  }

  private static async fetchEnvelope(url: string): Promise<string> {
    try {
      const res: Fetched = await HttpClient.fetchPageQuick(url, '');
      return res.html.length <= RouteConfig.MAX_ENVELOPE_CHARS ? res.html : '';
    } catch (e) {
      console.info('route snapshot fetch fail ' + HttpClient.originOf(url));
      return '';
    }
  }

  private static async persist(rawPayload: string): Promise<void> {
    if (RouteConfig.pref === null) {
      return;
    }
    try {
      await RouteConfig.pref.put('payload', rawPayload);
      await RouteConfig.pref.flush();
    } catch (e) {
      console.warn('route snapshot persist failed');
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
        typeof payload.sequence !== 'number' || !Number.isInteger(payload.sequence) || payload.sequence < 1 ||
        typeof payload.generatedAt !== 'string' ||
        !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/.test(payload.generatedAt) ||
        typeof payload.refreshAfterSec !== 'number' || !Number.isInteger(payload.refreshAfterSec) ||
        payload.refreshAfterSec < 60 || payload.refreshAfterSec > 3600 ||
        typeof payload.minClientVersion !== 'number' || !Number.isInteger(payload.minClientVersion) ||
        payload.minClientVersion < 0 || !(payload.routes instanceof Array) ||
        !RouteConfig.isValidRoutePools(payload.routes)) {
        return null;
      }
      return payload;
    } catch (e) {
      return null;
    }
  }

  /** 候选池严格校验：角色唯一、HTTPS 公网入口、目标去重限量，并且至少有一个已验证目标。 */
  private static isValidRoutePools(routes: RoutePool[]): boolean {
    if (routes.length === 0 || routes.length > RouteConfig.MAX_ROUTE_POOLS) {
      return false;
    }
    const roles: string[] = [];
    let targetCount: number = 0;
    for (let i = 0; i < routes.length; i++) {
      const pool: RoutePool = routes[i];
      if (pool === null || typeof pool !== 'object' || typeof pool.role !== 'string' ||
        !/^[a-z][a-z0-9-]{1,15}$/.test(pool.role) || roles.indexOf(pool.role) >= 0 ||
        typeof pool.label !== 'string' || pool.label.length === 0 || pool.label.length > 20 ||
        !RouteConfig.checkHttpsUrl(pool.entry) || !(pool.targets instanceof Array) ||
        pool.targets.length > RouteConfig.MAX_TARGETS_PER_POOL) {
        return false;
      }
      roles.push(pool.role);
      const seen: string[] = [];
      for (let j = 0; j < pool.targets.length; j++) {
        const target: string = pool.targets[j];
        if (!RouteConfig.checkHttpsUrl(target) || seen.indexOf(target) >= 0) {
          return false;
        }
        seen.push(target);
        targetCount++;
      }
    }
    return roles.indexOf('domestic') >= 0 && targetCount > 0;
  }

  /** 仅允许公网可用的 HTTPS 地址；拒绝内网、回环、用户信息与异常端口。 */
  private static checkHttpsUrl(raw: string): boolean {
    if (typeof raw !== 'string' || raw.length < 12 || raw.length > 512 ||
      new RegExp('[\\s\\\\]').test(raw)) {
      return false;
    }
    const m = new RegExp('^https://([^/?#]+)(?:[/?#][\\s\\S]*)?$').exec(raw);
    if (m === null) {
      return false;
    }
    const authority: string = m[1];
    if (authority.length === 0 || authority.length > 255 || authority.indexOf('@') >= 0 ||
      authority.startsWith('[')) {
      return false;
    }
    let host: string = authority;
    const colon: number = authority.lastIndexOf(':');
    if (colon >= 0) {
      if (authority.indexOf(':') !== colon) {
        return false;
      }
      const portText: string = authority.substring(colon + 1);
      if (!new RegExp('^\\d{1,5}$').test(portText)) {
        return false;
      }
      const port: number = parseInt(portText, 10);
      if (port < 1 || port > 65535) {
        return false;
      }
      host = authority.substring(0, colon);
    }
    host = host.toLowerCase();
    if (host.length === 0 || host.length > 253 || host.endsWith('.')) {
      return false;
    }
    const hostPattern: RegExp = new RegExp(
      '^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?' +
      '(?:\\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$');
    if (!hostPattern.test(host)) {
      return false;
    }
    if (host === 'localhost' || host.endsWith('.localhost') || host.endsWith('.local') ||
      host.endsWith('.internal') || host.endsWith('.home.arpa')) {
      return false;
    }
    const labels: string[] = host.split('.');
    let allNumeric: boolean = true;
    for (let i = 0; i < labels.length; i++) {
      if (!new RegExp('^\\d+$').test(labels[i])) {
        allNumeric = false;
        break;
      }
    }
    if (!allNumeric) {
      return true;
    }
    if (labels.length !== 4) {
      return false;
    }
    const octets: number[] = [];
    for (let i = 0; i < labels.length; i++) {
      if (labels[i].length > 1 && labels[i].startsWith('0')) {
        return false;
      }
      const n: number = parseInt(labels[i], 10);
      if (n < 0 || n > 255) {
        return false;
      }
      octets.push(n);
    }
    const a: number = octets[0];
    const b: number = octets[1];
    if (a === 0 || a === 10 || a === 127 || a >= 224) {
      return false;
    }
    if (a === 100 && b >= 64 && b <= 127) {
      return false;
    }
    if (a === 169 && b === 254) {
      return false;
    }
    if (a === 172 && b >= 16 && b <= 31) {
      return false;
    }
    if (a === 192 && (b === 168 || (b === 0 && (octets[2] === 0 || octets[2] === 2)))) {
      return false;
    }
    if (a === 198 && (b === 18 || b === 19 || (b === 51 && octets[2] === 100))) {
      return false;
    }
    if (a === 203 && b === 0 && octets[2] === 113) {
      return false;
    }
    return true;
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
