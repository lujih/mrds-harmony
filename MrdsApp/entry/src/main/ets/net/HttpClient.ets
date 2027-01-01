import { connection, http } from '@kit.NetworkKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { Diag } from '../service/Diag';
import { CachedPage, HttpCache } from '../service/HttpCache';
import { Store } from '../service/Store';
import { BusinessError } from '@kit.BasicServicesKit';
import { HtmlUtil } from '../common/HtmlUtil';

/** 一次页面抓取的结果：最终 URL 可能是跳转/网关解析后的真实站点 */
export class Fetched {
  url: string = '';
  html: string = '';
  status: number = 200;
  etag: string = '';
  lastModified: string = '';
  notModified: boolean = false;

  constructor(url: string, html: string, status: number = 200,
    etag: string = '', lastModified: string = '', notModified: boolean = false) {
    this.url = url;
    this.html = html;
    this.status = status;
    this.etag = etag;
    this.lastModified = lastModified;
    this.notModified = notModified;
  }
}

/** 会话授权失效或页面销毁导致请求链中止；调用方不得把它当作普通网络失败继续回退。 */
export class HttpAbortedError extends Error {
  constructor() {
    super('request aborted');
    this.name = 'HttpAbortedError';
  }
}

/**
 * 站点网络层。
 * 站点使用「域名轮换 + 网关跳转」防风控：
 *  1) 官方入口（mrdsv4.com / mrdsy7.com）可能 301 到随机域名；
 *  2) 也可能返回一个只含 JS 跳转的极小 HTML（加载中… 后 location.replace）。
 * 因此这里关闭自动重定向，手动跟随 3xx 与网关页，拿到最终内容页与真实 origin，
 * 并把真实 origin 作为后续请求的 active base。
 */
export class HttpClient {
  static readonly UA: string =
    'Mozilla/5.0 (Linux; Android 14; HarmonyOS; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) ' +
      'Chrome/124.0.0.0 Mobile Safari/537.36 MrdsHarmony/1.2';
  /** 内容域 CloudFront 反爬挑战：通过 SHA-256 工作量证明换取的 mdv Cookie（按 origin 存活 24h） */
  private static readonly COOKIE_NAME: string = 'mdv';
  private static readonly COOKIE_TTL_MS: number = 24 * 60 * 60 * 1000;
  /** 连续 PoW 挑战页最多处理次数：审计实测部分 feed 路由需连续 3 次挑战后才 200。 */
  private static readonly CHALLENGE_MAX_RETRIES: number = 3;
  private static readonly CHALLENGE_MAX_NONCE: number = 2000000;
  private static cookies: Map<string, string> = new Map<string, string>();
  private static cookieExpires: Map<string, number> = new Map<string, number>();
  private static sessionGuard: () => boolean = (): boolean => true;

  static setSessionGuard(guard: () => boolean): void {
    HttpClient.sessionGuard = guard;
  }

  private static guardOf(isActive?: () => boolean): () => boolean {
    if (isActive === undefined) {
      return HttpClient.sessionGuard;
    }
    return (): boolean => isActive() && HttpClient.sessionGuard();
  }

  private static isAborted(e: Error): boolean {
    return e !== null && e !== undefined && e.name === 'HttpAbortedError';
  }

  static async fetchPage(url: string, referer: string = '',
    extraHeaders: Record<string, string> = {}, isActive?: () => boolean): Promise<Fetched> {
    return HttpClient.fetchInternal(url, referer, 10000, 18000, extraHeaders, 0, isActive);
  }

  /** 快速探测版本：短超时，用于线路/域名发现 */
  static async fetchPageQuick(url: string, referer: string = '',
    isActive?: () => boolean): Promise<Fetched> {
    // 必须带总预算：无预算时每次快速探测遇到超时会内部重试两轮，变成 14s+ 的假“快速”。
    return HttpClient.fetchInternal(url, referer, 5000, 7000, {}, 8000, isActive);
  }

  private static async fetchInternal(url: string, referer: string,
    connectTimeout: number, readTimeout: number,
    extraHeaders: Record<string, string>, budgetMs: number = 0,
    isActive?: () => boolean): Promise<Fetched> {
    const guard: () => boolean = HttpClient.guardOf(isActive);
    if (!guard()) {
      throw new HttpAbortedError();
    }
    let current: string = url;
    let ref: string = referer;
    let lastError: string = '网络请求失败';
    let challengeRetries: number = 0;
    const budget: RequestBudget | null = budgetMs > 0 ? new RequestBudget(budgetMs) : null;
    try {
      for (let hop = 0; hop < 8; hop++) {
        if (!guard()) {
          throw new HttpAbortedError();
        }
        const hopStartedAt: number = Date.now();
        if (budget !== null && budget.isExpired()) {
          throw new Error('budget timeout');
        }
        try {
          const resp: http.HttpResponse =
            await HttpClient.once(current, ref, connectTimeout, readTimeout, extraHeaders, budget, guard);
          if (!guard()) {
            throw new HttpAbortedError();
          }
          if (budget !== null && budget.isExpired()) {
            throw new Error('budget timeout');
          }
          const code: number = resp.responseCode;
          const body: string = typeof resp.result === 'string' ? resp.result as string : '';
          if (code === 304) {
            Diag.netStage('request', true, Date.now() - hopStartedAt, 304, current, challengeRetries + 1, 'not modified');
            return new Fetched(current, '', 304, HttpClient.headerOf(resp, 'etag'),
              HttpClient.headerOf(resp, 'last-modified'), true);
          }
          if (code >= 300 && code < 400) {
            const next: string = HttpClient.headerOf(resp, 'location');
            if (next.length === 0) {
              throw new Error('跳转缺少 Location');
            }
            current = HttpClient.abs(next, current);
            ref = HttpClient.originOf(current) + '/';
            continue;
          }
          // 站点 CloudFront 边缘会返回 403 + JS 证明页；原生客户端不执行 JS，需自行求 nonce 并带 mdv Cookie 重试。
          if (HttpClient.isChallenge(body)) {
            if (challengeRetries >= HttpClient.CHALLENGE_MAX_RETRIES) {
              throw new Error('HTTP ' + code.toString());
            }
            challengeRetries++;
            if (budget !== null && budget.remaining() <= 0) {
              throw new Error('budget timeout');
            }
            if (!HttpClient.solveChallenge(body, current)) {
              throw new Error('HTTP ' + code.toString());
            }
            Diag.netStage('challenge', true, Date.now() - hopStartedAt, code, current, challengeRetries, 'pow retry');
            continue;
          }
          if (code < 200 || code >= 300) {
            throw new Error('HTTP ' + code.toString());
          }
          const gateway: string = HttpClient.gatewayTarget(body);
          if (gateway.length > 0) {
            current = HttpClient.abs(gateway, current);
            ref = HttpClient.originOf(current) + '/';
            continue;
          }
          if (body.length === 0) {
            throw new Error('空响应');
          }
          Diag.netStage('request', true, Date.now() - hopStartedAt, code, current, challengeRetries + 1, '');
          return new Fetched(current, body, 200, HttpClient.headerOf(resp, 'etag'),
            HttpClient.headerOf(resp, 'last-modified'), false);
        } catch (e) {
          if (HttpClient.isAborted(e as Error) || !guard()) {
            throw new HttpAbortedError();
          }
          if (budget !== null && budget.isExpired()) {
            throw new Error('budget timeout');
          }
          const err = e as BusinessError;
          lastError = err.message !== undefined ? err.message : '网络请求失败';
          console.warn('http hop ' + hop.toString() + ' fail host=' + HttpClient.originOf(current) + ' code=' +
            (err.code ?? -1).toString() + ' msg=' + lastError);
          Diag.netFail(err.code ?? -1, current, lastError, Date.now() - hopStartedAt);
          if (lastError.indexOf('HTTP 4') === 0 || lastError.indexOf('HTTP 5') === 0) {
            throw new Error(lastError);
          }
          const codeNum: number = err.code ?? -1;
          const fast: boolean = codeNum === 2300006 || codeNum === 2300007 ||
            codeNum === 2300028 || codeNum === 2300060 || codeNum === 2300999 ||
            lastError.indexOf('Internal error') >= 0 || lastError.indexOf('imeout') >= 0;
          if (hop >= 1 && fast) {
            throw new Error(lastError);
          }
          if (budget !== null) {
            if (budget.remaining() <= 0) {
              throw new Error('budget timeout');
            }
            continue;
          }
          await HttpClient.sleep(150 + hop * 220);
          if (!guard()) {
            throw new HttpAbortedError();
          }
        }
      }
      throw new Error(lastError);
    } finally {
      if (budget !== null) {
        budget.dispose();
      }
    }
  }

  /**
   * 带条件请求的页面获取：
   * - 缓存命中且有 ETag/Last-Modified 时发条件 GET，304 复用本地内容；
   * - 无验证器时按 maxAge 直接复用；
   * - 网络失败时在 24h 内回退到缓存（离线可读）。
   */
  /** 带预算的请求：用于首屏第一轮，避免被墙域名拖满默认超时 */
  static async fetchPageBudget(url: string, referer: string, budgetMs: number,
    extraHeaders: Record<string, string> = {}, isActive?: () => boolean): Promise<Fetched> {
    if (budgetMs <= 0) {
      return await HttpClient.fetchPage(url, referer, extraHeaders, isActive);
    }
    // 总预算由 RequestBudget 计时：到期 destroy 当前请求、标记过期并中止后续跳转/重试。
    return await HttpClient.fetchInternal(url, referer, budgetMs, budgetMs + 1000,
      extraHeaders, budgetMs, isActive);
  }

  static async getPageCached(url: string, referer: string, cacheKey: string,
    maxAgeMs: number, accept: (html: string) => boolean,
    allowFallback: boolean = true, budgetMs: number = 0,
    isActive?: () => boolean): Promise<Fetched> {
    const guard: () => boolean = HttpClient.guardOf(isActive);
    if (!guard()) {
      throw new HttpAbortedError();
    }
    const cached: CachedPage | null = await HttpCache.read(cacheKey);
    if (!guard()) {
      throw new HttpAbortedError();
    }
    const age: number = cached !== null ? Date.now() - cached.savedAt : -1;
    const hasValidator: boolean = cached !== null &&
      (cached.etag.length > 0 || cached.lastModified.length > 0);
    if (cached !== null && !hasValidator && age < maxAgeMs) {
      if (!guard()) {
        throw new HttpAbortedError();
      }
      return new Fetched(cached.url.length > 0 ? cached.url : url, cached.body, 200,
        cached.etag, cached.lastModified, false);
    }
    const headers: Record<string, string> = {};
    if (cached !== null) {
      if (cached.etag.length > 0) {
        headers['If-None-Match'] = cached.etag;
      }
      if (cached.lastModified.length > 0) {
        headers['If-Modified-Since'] = cached.lastModified;
      }
    }
    try {
      if (!guard()) {
        throw new HttpAbortedError();
      }
      const r: Fetched = budgetMs > 0 ?
        await HttpClient.fetchPageBudget(url, referer, budgetMs, headers, guard) :
        await HttpClient.fetchPage(url, referer, headers, guard);
      if (!guard()) {
        throw new HttpAbortedError();
      }
      if (r.notModified && cached !== null) {
        return new Fetched(cached.url.length > 0 ? cached.url : url, cached.body, 200,
          cached.etag, cached.lastModified, false);
      }
      if (r.html.length > 0 && accept(r.html)) {
        await HttpCache.write(cacheKey, r.html, r.etag, r.lastModified, r.url);
        if (!guard()) {
          throw new HttpAbortedError();
        }
      }
      return r;
    } catch (e) {
      if (HttpClient.isAborted(e as Error) || !guard()) {
        throw new HttpAbortedError();
      }
      if (cached !== null && allowFallback) {
        console.info('http cache fallback: stale cache reused');
        return new Fetched(cached.url.length > 0 ? cached.url : url, cached.body, 200,
          cached.etag, cached.lastModified, false);
      }
      throw (e as Error);
    }
  }

  /** Typecho 评论提交（字段固定，避免 ArkTS 对象字面量限制） */
  static async postCommentForm(url: string, author: string, text: string, referer: string): Promise<string> {
    const body: string = 'author=' + encodeURIComponent(author) + '&text=' + encodeURIComponent(text);
    return await HttpClient.postFormBody(url, body, referer);
  }

  /** Typecho 评论提交：application/x-www-form-urlencoded */
  static async postForm(url: string, form: Record<string, string>, referer: string): Promise<string> {
    let body: string = '';
    const keys: string[] = Object.keys(form);
    for (let i = 0; i < keys.length; i++) {
      if (body.length > 0) {
        body += '&';
      }
      body += encodeURIComponent(keys[i]) + '=' + encodeURIComponent(form[keys[i]]);
    }
    return await HttpClient.postFormBody(url, body, referer);
  }

  /** 兼容旧调用：只要 HTML */
  static async getText(url: string, referer: string = ''): Promise<string> {
    const r: Fetched = await HttpClient.fetchPage(url, referer);
    return r.html;
  }

  /** 二进制资源（如 HLS 密钥）：返回原始字节，供离线播放使用。 */
  static async fetchBytes(url: string, referer: string = '',
    isActive?: () => boolean): Promise<ArrayBuffer> {
    const guard: () => boolean = HttpClient.guardOf(isActive);
    if (!guard()) {
      throw new HttpAbortedError();
    }
    const request = http.createHttp();
    try {
      const header: Record<string, string> = { 'User-Agent': HttpClient.UA };
      if (referer.length > 0) {
        header['Referer'] = referer;
      }
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: header,
        connectTimeout: 10000,
        readTimeout: 10000,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        usingCache: false,
        maxRedirects: 5,
        addressFamily: http.AddressFamily.ONLY_V4
      };
      HttpClient.applyProxy(options);
      if (!guard()) {
        throw new HttpAbortedError();
      }
      const resp: http.HttpResponse = await request.request(url, options);
      if (!guard()) {
        throw new HttpAbortedError();
      }
      const code: number = resp.responseCode;
      if (code < 200 || code >= 300) {
        throw new Error('HTTP ' + code.toString());
      }
      if (resp.result instanceof ArrayBuffer) {
        return resp.result;
      }
      throw new Error('unexpected key payload');
    } finally {
      HttpClient.destroyQuietly(request);
    }
  }

  private static async once(url: string, referer: string,
    connectTimeout: number = 15000, readTimeout: number = 25000,
    extraHeaders: Record<string, string> = {},
    budget: RequestBudget | null = null,
    isActive?: () => boolean): Promise<http.HttpResponse> {
    const guard: () => boolean = HttpClient.guardOf(isActive);
    if (!guard()) {
      throw new HttpAbortedError();
    }
    const request = http.createHttp();
    const header: Record<string, string> = {
      'User-Agent': HttpClient.UA,
      'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.6',
      'Cache-Control': 'no-cache'
    };
    const cookie: string = HttpClient.cookieFor(url);
    if (cookie.length > 0) {
      header['Cookie'] = cookie;
    }
    if (referer.length > 0) {
      header['Referer'] = referer;
    }
    const keys: string[] = Object.keys(extraHeaders);
    for (let i = 0; i < keys.length; i++) {
      header[keys[i]] = extraHeaders[keys[i]];
    }
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.GET,
      header: header,
      connectTimeout: connectTimeout,
      readTimeout: readTimeout,
      expectDataType: http.HttpDataType.STRING,
      usingCache: false,
      // 实测 HarmonyOS：maxRedirects=0 对 3xx 直接抛 2300047，无法手动跟随；
      // 保留 5 跳由系统跟随，activeBase 侧对网关做过滤
      maxRedirects: 5,
      // 设备侧 IPv6 到 CloudFront 偶发 TLS 重置，强制 IPv4 解析
      addressFamily: http.AddressFamily.ONLY_V4
    };
    HttpClient.applyProxy(options);
    if (budget !== null) {
      const remaining: number = budget.remaining();
      if (remaining <= 0 || budget.isExpired()) {
        HttpClient.destroyQuietly(request);
        throw new Error('budget timeout');
      }
      options.connectTimeout = Math.max(1, Math.min(connectTimeout, remaining));
      options.readTimeout = Math.max(1, Math.min(readTimeout, remaining));
      budget.attach(request);
      if (budget.isExpired()) {
        budget.detach(request);
        HttpClient.destroyQuietly(request);
        throw new Error('budget timeout');
      }
    }
    try {
      if (!guard()) {
        throw new HttpAbortedError();
      }
      const task: Promise<http.HttpResponse> = request.request(url, options);
      if (budget !== null) {
        return await budget.race(task);
    }
    return await task;
    } catch (e) {
      const err: Error = e as Error;
      throw err;
    } finally {
      if (budget === null || budget.release(request)) {
        HttpClient.destroyQuietly(request);
      }
    }
  }

  private static async postFormBody(url: string, body: string, referer: string,
    isActive?: () => boolean): Promise<string> {
    const guard: () => boolean = HttpClient.guardOf(isActive);
    if (!guard()) {
      throw new HttpAbortedError();
    }
    const req = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.POST,
        header: {
          'Content-Type': 'application/x-www-form-urlencoded',
          'Referer': referer
        },
        extraData: body,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 15000,
        readTimeout: 20000,
        usingCache: false
      };
      HttpClient.applyProxy(options);
      if (!guard()) {
        throw new HttpAbortedError();
      }
      const resp: http.HttpResponse = await req.request(url, options);
      if (!guard()) {
        throw new HttpAbortedError();
      }
      const code: number = resp.responseCode;
      if (code < 200 || code >= 300) {
        throw new Error('HTTP ' + code.toString());
    }
    return resp.result !== undefined && resp.result !== null ? resp.result.toString() : '';
    } catch (e) {
      const err: Error = e as Error;
      throw err;
    } finally {
      HttpClient.destroyQuietly(req);
    }
  }

  /** 识别 CloudFront 反爬证明页（403 小页面，含 mdv Cookie 与 sha256 工作量证明脚本）。 */
  private static isChallenge(html: string): boolean {
    return html.length > 200 && html.length < 20000 &&
      html.indexOf('mdv=') >= 0 && html.indexOf('document.cookie') >= 0 &&
      html.indexOf('sha256(') >= 0;
  }

  /** 取当前 origin 仍在有效期内的反爬 Cookie；过期条目直接删除。 */
  private static cookieFor(url: string): string {
    const origin: string = HttpClient.originOf(url).toLowerCase();
    if (origin.length === 0) {
      return '';
    }
    const cookie: string | undefined = HttpClient.cookies.get(origin);
    const expiresAt: number | undefined = HttpClient.cookieExpires.get(origin);
    if (cookie === undefined || expiresAt === undefined) {
      return '';
    }
    if (Date.now() >= expiresAt) {
      HttpClient.cookies.delete(origin);
      HttpClient.cookieExpires.delete(origin);
      return '';
    }
    return cookie;
  }

  private static putCookie(url: string, nonce: number): void {
    const origin: string = HttpClient.originOf(url).toLowerCase();
    if (origin.length === 0) {
      return;
    }
    HttpClient.cookies.set(origin, HttpClient.COOKIE_NAME + '=' + nonce.toString());
    HttpClient.cookieExpires.set(origin, Date.now() + HttpClient.COOKIE_TTL_MS);
  }

  /** 解析并完成页面内 PoW：sha256(c + ':' + n) 前缀匹配后写 mdv=n。 */
  private static solveChallenge(body: string, url: string): boolean {
    const tokenMatch: RegExpExecArray | null =
      new RegExp("var\\s+c\\s*=\\s*[\"']([0-9a-fA-F]+)[\"']").exec(body);
    if (tokenMatch === null) {
      return false;
    }
    const token: string = tokenMatch[1];
    let prefix: string = '000';
    const rule: RegExpExecArray | null =
      new RegExp("slice\\s*\\(\\s*0\\s*,\\s*(\\d+)\\s*\\)\\s*===\\s*[\"']([0-9a-fA-F]+)[\"']").exec(body);
    if (rule !== null && rule[2].length > 0) {
      prefix = rule[2].toLowerCase();
    }
    const target: number[] = [];
    for (let i = 0; i < prefix.length; i++) {
      const nibble: number = parseInt(prefix.charAt(i), 16);
      if (!Number.isFinite(nibble)) {
        return false;
      }
      target.push(nibble);
    }
    const startedAt: number = Date.now();
    try {
      for (let n = 0; n < HttpClient.CHALLENGE_MAX_NONCE; n++) {
        const message: string = token + ':' + n.toString();
        const bytes: Uint8Array = new Uint8Array(message.length);
        for (let b = 0; b < message.length; b++) {
          bytes[b] = message.charCodeAt(b);
        }
        const input: cryptoFramework.DataBlob = { data: bytes };
        // digestSync 后实例不复位，每次尝试必须新建 Md，否则后续摘要会叠加上一次消息。
        const md: cryptoFramework.Md = cryptoFramework.createMd('SHA256');
        md.updateSync(input);
        const digest: cryptoFramework.DataBlob = md.digestSync();
        if (HttpClient.digestMatches(digest.data, target)) {
          HttpClient.putCookie(url, n);
          console.info('[HttpChallenge] solved host=' + HttpClient.originOf(url) + ' nonce=' + n.toString() +
            ' attempts=' + (n + 1).toString() + ' ms=' + (Date.now() - startedAt).toString());
          return true;
        }
      }
    } catch (e) {
      console.warn('[HttpChallenge] solve failed: ' + JSON.stringify(e));
    }
    return false;
  }

  /** 比较 SHA-256 输出的十六进制前缀，不构造整串 hex。 */
  private static digestMatches(data: Uint8Array, target: number[]): boolean {
    if (data.length * 2 < target.length) {
      return false;
    }
    for (let i = 0; i < target.length; i++) {
      const byte: number = data[i >> 1];
      const nibble: number = (i % 2 === 0) ? (byte >> 4) : (byte & 0x0f);
      if (nibble !== target[i]) {
        return false;
      }
    }
    return true;
  }

  private static applyProxy(options: http.HttpRequestOptions): void {
    if (Store.proxyEnabled()) {
      const proxy: connection.HttpProxy = {
        host: Store.proxyHost(),
        port: Store.proxyPort(),
        exclusionList: []
      };
      options.usingProxy = proxy;
    } else {
      // 官方文档：usingProxy 缺省使用系统代理，false 才表示直连。
      options.usingProxy = false;
    }
  }

  private static destroyQuietly(request: http.HttpRequest): void {
    try {
      request.destroy();
    } catch (e) {
      // 请求可能已被超时回调销毁，忽略重复释放错误。
    }
  }

  private static normalizeHeaders(raw: Object | null | undefined): Record<string, string> {
    const out: Record<string, string> = {};
    if (raw === undefined || raw === null) {
      return out;
    }
    try {
      let record: Record<string, Object> | null = null;
      if (typeof raw === 'string') {
        const parsed: Object | null = JSON.parse(raw as string) as Object | null;
        if (parsed === null || typeof parsed !== 'object') {
          return out;
        }
        record = parsed as Record<string, Object>;
      } else if (typeof raw === 'object') {
        record = raw as Record<string, Object>;
      }
      if (record === null) {
        return out;
      }
      const keys: string[] = Object.keys(record);
      for (let i = 0; i < keys.length; i++) {
        const key: string = keys[i].toLowerCase();
        const value: Object | undefined = record[keys[i]];
        if (value === undefined || value === null) {
          continue;
        }
        if (typeof value === 'string') {
          out[key] = value as string;
        } else if (typeof value === 'number' || typeof value === 'boolean') {
          out[key] = value.toString();
        } else if (value instanceof Array) {
          const items: Object[] = value as Object[];
          const parts: string[] = [];
          for (let j = 0; j < items.length; j++) {
            if (typeof items[j] === 'string') {
              parts.push(items[j] as string);
            }
          }
          if (parts.length > 0) {
            out[key] = parts.join(', ');
          }
        }
      }
    } catch (e) {
      return {};
    }
    return out;
  }

  private static headerOf(resp: http.HttpResponse, name: string): string {
    const headers: Record<string, string> = HttpClient.normalizeHeaders(resp.header);
    return headers[name.toLowerCase()] ?? '';
  }

  /** 识别「加载中…」网关页，返回其中的跳转地址 */
  private static gatewayTarget(html: string): string {
    if (html.length > 4000) {
      return '';
    }
    const hasLocation: boolean =
      new RegExp('location\\s*(?:\\.\\s*(?:replace|assign|href)\\b|\\s*=)', 'i').test(html);
    if (html.indexOf('加载中') < 0 && !hasLocation) {
      return '';
    }
    const patterns: string[] = [
      '(?:window\\.)?location\\s*\\.\\s*(?:replace|assign)\\s*\\(\\s*["\']([^"\']+)["\']',
      '(?:window\\.)?location\\s*\\.\\s*href\\s*=\\s*["\']([^"\']+)["\']',
      '(?:window\\.)?location\\s*=\\s*["\']([^"\']+)["\']'
    ];
    for (let i = 0; i < patterns.length; i++) {
      const m = new RegExp(patterns[i], 'i').exec(html);
      if (m !== null) {
        const target: string = m[1].trim().replace(new RegExp('\\\\/', 'g'), '/');
        if (new RegExp('^https?://[^/?#\\s]+', 'i').test(target)) {
          return target;
        }
      }
    }
    const href = new RegExp('href\\s*=\\s*["\'](https?://[^"\']+)["\']', 'i').exec(html);
    return href !== null ? href[1] : '';
  }

  static originOf(url: string): string {
    const trimmed: string = (url ?? '').trim();
    const m = new RegExp('^(https?)://([^/?#]+)', 'i').exec(trimmed);
    if (m === null) {
      return '';
    }
    const authority: string = m[2];
    if (!HttpClient.validAuthority(authority)) {
      return '';
    }
    return m[1] + '://' + authority;
  }

  private static validAuthority(authority: string): boolean {
    if (authority.length === 0 || authority.length > 255 || authority.indexOf('@') >= 0) {
      return false;
    }
    let host: string = authority;
    const colon: number = authority.lastIndexOf(':');
    if (colon >= 0) {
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
    if (host.length === 0 || host.length > 253 || host.startsWith('.') || host.endsWith('.') ||
      host.indexOf('..') >= 0 || !new RegExp('^[A-Za-z0-9.-]+$').test(host)) {
      return false;
    }
    return true;
  }

  /** 从 canonical / og:url 读取内容页声明的真实 origin */
  static declaredOrigin(html: string): string {
    const tags: string[] = HtmlUtil.all(html, '(<(?:link|meta)\\b[^>]*>)', 200);
    for (let i = 0; i < tags.length; i++) {
      const tag: string = tags[i];
      const lower: string = tag.toLowerCase();
      if (lower.startsWith('<link')) {
        const rel: string = HtmlUtil.attr(tag, 'rel').trim().toLowerCase();
        if (rel.length > 0 && rel.split(new RegExp('\\s+')).indexOf('canonical') >= 0) {
          const origin: string = HttpClient.originOf(HtmlUtil.attr(tag, 'href'));
          if (origin.length > 0) {
            return origin;
          }
        }
      } else if (lower.startsWith('<meta')) {
        const prop: string = HtmlUtil.attr(tag, 'property').trim().toLowerCase();
        if (prop === 'og:url') {
          const origin: string = HttpClient.originOf(HtmlUtil.attr(tag, 'content'));
          if (origin.length > 0) {
            return origin;
          }
        }
      }
    }
    return '';
  }

  private static abs(next: string, base: string): string {
    if (next.startsWith('http://') || next.startsWith('https://')) {
      return next;
    }
    if (next.startsWith('//')) {
      return 'https:' + next;
    }
    const origin: string = HttpClient.originOf(base);
    return next.startsWith('/') ? origin + next : origin + '/' + next;
  }

  private static sleep(ms: number): Promise<void> {
    const p: Promise<void> = new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
    return p;
  }

  /** 探测域名是否可用（用于线路切换/自动发现） */
  static async probe(url: string): Promise<boolean> {
    const request = http.createHttp();
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.HEAD,
      connectTimeout: 6000,
      readTimeout: 8000,
      usingCache: false,
      maxRedirects: 2,
      addressFamily: http.AddressFamily.ONLY_V4
    };
    HttpClient.applyProxy(options);
    try {
      const resp: http.HttpResponse = await request.request(url, options);
      return resp.responseCode >= 200 && resp.responseCode < 400;
    } catch (e) {
      return false;
    } finally {
      request.destroy();
    }
  }
}

/** 单次 fetchInternal 的总预算控制器；超时定时器在 dispose 时清理 */
class RequestBudget {
  expired: boolean = false;
  private deadline: number = 0;
  private timer: number = -1;
  private active: http.HttpRequest | null = null;
  private timeout: Promise<http.HttpResponse>;

  constructor(timeoutMs: number) {
    this.deadline = Date.now() + Math.max(1, timeoutMs);
    this.timeout = new Promise<http.HttpResponse>((_resolve: (value: http.HttpResponse) => void,
      reject: (reason: Error) => void) => {
      this.timer = setTimeout(() => {
        this.expired = true;
        this.timer = -1;
        const request: http.HttpRequest | null = this.active;
        this.active = null;
        if (request !== null) {
          try {
            request.destroy();
          } catch (e) {
          }
        }
        reject(new Error('budget timeout'));
      }, Math.max(1, timeoutMs));
    });
    // 超时可能发生在重试间隙（此时无人 race）；提前标记已处理，避免未处理拒绝。
    this.timeout.catch((_e: Error) => {
    });
  }

  remaining(): number {
    return Math.max(0, this.deadline - Date.now());
  }

  isExpired(): boolean {
    return this.expired || Date.now() >= this.deadline;
  }

  attach(request: http.HttpRequest): void {
    this.active = request;
  }

  detach(request: http.HttpRequest): void {
    if (this.active === request) {
      this.active = null;
    }
  }

  /** 返回调用方是否仍需 destroy（超时回调已销毁时返回 false） */
  release(request: http.HttpRequest): boolean {
    if (this.active === request) {
      this.active = null;
      return true;
    }
    return false;
  }

  race(task: Promise<http.HttpResponse>): Promise<http.HttpResponse> {
    const tasks: Promise<http.HttpResponse>[] = [task, this.timeout];
    return Promise.race(tasks);
  }

  dispose(): void {
    if (this.timer !== -1) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    const request: http.HttpRequest | null = this.active;
    this.active = null;
    if (request !== null) {
      try {
        request.destroy();
      } catch (e) {
      }
    }
  }
}
