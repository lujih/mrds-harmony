import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { SiteConfig } from '../common/SiteConfig';
import { HtmlUtil } from '../common/HtmlUtil';
import { HttpClient } from '../net/HttpClient';
import { ParserConfig } from './ParserConfig';
import { Store } from './Store';

/**
 * 线路解析（重构版）：
 * - 先看用户自定义线路；
 * - 再看持久化缓存（10 分钟）；
 * - 过期后并行抓「回家的路」+ 官方网关，探测候选内容站；
 * - 成功结果持久化，冷启动不再重复走网关。
 */
export class RouteStatus {
  routes: string[] = [];
  savedAt: number = 0;
  resolving: boolean = false;
}

export class DomainResolver {
  private static readonly HOME_WAY: string = 'https://breast.txapgzcyw.cc/ybml.html';
  private static readonly TTL_MS: number = 10 * 60 * 1000;
  private static pref: preferences.Preferences | null = null;
  private static cache: string[] = [];
  private static savedAt: number = 0;
  private static resolving: Promise<string[]> | null = null;
  private static failures: number = 0;

  static async init(ctx: common.UIAbilityContext): Promise<void> {
    try {
      DomainResolver.pref = await preferences.getPreferences(ctx, 'mrds_routes');
      const raw: string = DomainResolver.pref.getSync('routes', '[]') as string;
      const saved: number = DomainResolver.pref.getSync('savedAt', 0) as number;
      const arr: string[] = JSON.parse(raw) as string[];
      if (arr !== undefined && arr !== null) {
        DomainResolver.cache = arr;
        DomainResolver.savedAt = saved;
      }
    } catch (e) {
      console.warn('route cache load failed');
    }
  }

  static isGateway(origin: string): boolean {
    const host: string = origin.replace('https://', '').replace('http://', '').split('/')[0];
    for (let i = 0; i < SiteConfig.GATEWAYS.length; i++) {
      if (SiteConfig.GATEWAYS[i].replace('https://', '') === host) {
        return true;
      }
    }
    return false;
  }

  static isContent(html: string): boolean {
    if (html.length < 2000) {
      return false;
    }
    const card: number = html.indexOf('post-card-container');
    const article: number = html.indexOf('articleBody');
    return card >= 0 || article >= 0;
  }

  static invalidate(): void {
    DomainResolver.cache = [];
    DomainResolver.savedAt = 0;
    DomainResolver.failures = 0;
  }

  static cachedRoutes(): string[] {
    return DomainResolver.cache;
  }

  static status(): RouteStatus {
    const st: RouteStatus = new RouteStatus();
    st.routes = DomainResolver.cache.slice(0);
    st.savedAt = DomainResolver.savedAt;
    st.resolving = DomainResolver.resolving !== null;
    return st;
  }

  static async force(): Promise<string[]> {
    DomainResolver.invalidate();
    return DomainResolver.routes(true);
  }

  static clearCache(): void {
    DomainResolver.invalidate();
    if (DomainResolver.pref !== null) {
      DomainResolver.pref.put('routes', '[]').catch(() => {
      });
      DomainResolver.pref.put('savedAt', 0).catch(() => {
      });
      DomainResolver.pref.flush().catch(() => {
      });
    }
  }

  static reportSuccess(origin: string): void {
    DomainResolver.failures = 0;
    if (DomainResolver.cache.indexOf(origin) < 0) {
      DomainResolver.cache.unshift(origin);
      while (DomainResolver.cache.length > 3) {
        DomainResolver.cache.pop();
      }
      DomainResolver.savedAt = Date.now();
      DomainResolver.persist();
    }
  }

  static reportFailure(origin: string): void {
    if (DomainResolver.isGateway(origin)) {
      return;
    }
    DomainResolver.failures++;
    if (DomainResolver.failures >= 5) {
      DomainResolver.invalidate();
    }
  }

  /** 不等待解析：返回当前可用（自定义/缓存）线路，供首屏立即发起请求 */
  static readyRoutes(): string[] {
    const custom: string = Store.customLine();
    if (custom.length > 0) {
      return DomainResolver.dedupe([custom].concat(DomainResolver.cache));
    }
    return DomainResolver.cache.slice(0);
  }

  /** 后台预热线路解析，不阻塞首屏 */
  static warm(): void {
    DomainResolver.routes().catch(() => {
    });
  }

  static async routes(force: boolean = false): Promise<string[]> {
    if (force) {
      DomainResolver.invalidate();
    }
    const custom: string = Store.customLine();
    if (custom.length > 0) {
      return DomainResolver.dedupe([custom].concat(DomainResolver.cache));
    }
    if (DomainResolver.cache.length > 0 &&
      Date.now() - DomainResolver.savedAt < DomainResolver.TTL_MS) {
      return DomainResolver.cache;
    }
    if (DomainResolver.resolving !== null) {
      return DomainResolver.resolving;
    }
    const task: Promise<string[]> = DomainResolver.resolve();
    DomainResolver.resolving = task;
    task.finally(() => {
      DomainResolver.resolving = null;
    });
    return task;
  }

  /** 并行抓发布页/网关，探测候选内容站 */
  private static async resolve(): Promise<string[]> {
    const entries: string[] = [];
    const homeways: string[] = ParserConfig.routes().homeway;
    for (let i = 0; i < homeways.length; i++) {
      entries.push(homeways[i]);
    }
    entries.push(DomainResolver.HOME_WAY);
    for (let i = 0; i < SiteConfig.GATEWAYS.length; i++) {
      entries.push(SiteConfig.GATEWAYS[i]);
    }
    const pages: (string | null)[] = await Promise.all(entries.map(async (url: string) => {
      try {
        return (await HttpClient.fetchPageQuick(url, '')).html;
      } catch (e) {
        return null;
      }
    }));

    const candidates: string[] = [];
    for (let i = 0; i < pages.length; i++) {
      if (pages[i] === null || pages[i] === '') {
        continue;
      }
      const links: string[] = HtmlUtil.all(pages[i] as string, 'href="(https?://[^"]+)"', 120);
      for (let j = 0; j < links.length; j++) {
        const host: string = links[j].replace('https://', '').replace('http://', '').split('/')[0];
        const origin: string = 'https://' + host;
        if (DomainResolver.isGateway(origin) || candidates.indexOf(origin) >= 0) {
          continue;
        }
        if (DomainResolver.likelyContentHost(host)) {
          candidates.unshift(origin);
        } else if (candidates.length < 16) {
          candidates.push(origin);
        }
      }
    }
    // canonical 永远排最前
    const canonical: string[] = ParserConfig.routes().canonical;
    for (let i = canonical.length - 1; i >= 0; i--) {
      if (candidates.indexOf(canonical[i]) < 0) {
        candidates.unshift(canonical[i]);
      }
    }
    while (candidates.length > 16) {
      candidates.pop();
    }

    const working: string[] = [];
    const firstBatch: string[] = candidates.slice(0, 8);
    const firstResults: string[] = await Promise.all(
      firstBatch.map((o: string) => DomainResolver.probeContent(o)));
    for (let i = 0; i < firstResults.length && working.length < 3; i++) {
      if (firstResults[i].length > 0 && working.indexOf(firstResults[i]) < 0) {
        working.push(firstResults[i]);
      }
    }
    if (working.length === 0 && candidates.length > 8) {
      const rest: string[] = candidates.slice(8);
      const restResults: string[] = await Promise.all(
        rest.map((o: string) => DomainResolver.probeContent(o)));
      for (let i = 0; i < restResults.length && working.length < 3; i++) {
        if (restResults[i].length > 0 && working.indexOf(restResults[i]) < 0) {
          working.push(restResults[i]);
        }
      }
    }
    if (working.length === 0) {
      const fallback: string[] = SiteConfig.SEEDS.slice(0, 4);
      const res: string[] = await Promise.all(fallback.map((o: string) => DomainResolver.probeContent(o)));
      for (let i = 0; i < res.length && working.length < 3; i++) {
        if (res[i].length > 0 && working.indexOf(res[i]) < 0) {
          working.push(res[i]);
        }
      }
    }
    if (working.length > 0) {
      DomainResolver.cache = working;
      DomainResolver.savedAt = Date.now();
      DomainResolver.failures = 0;
      DomainResolver.persist();
      console.info('route resolved -> ' + working.join(','));
    }
    return DomainResolver.cache;
  }

  private static likelyContentHost(host: string): boolean {
    return host.indexOf('mrds66') >= 0 || host === 'mrds.com' ||
      host.indexOf('txapgzcyw') >= 0 || host.indexOf('kgkwmqvvs') >= 0 ||
      host.indexOf('baabfkmxe') >= 0 || host.indexOf('fybiksgop') >= 0 ||
      host.indexOf('fhnyrdkb') >= 0;
  }

  private static dedupe(list: string[]): string[] {
    const out: string[] = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i].length > 0 && out.indexOf(list[i]) < 0) {
        out.push(list[i]);
      }
    }
    return out;
  }

  static async probeContent(origin: string): Promise<string> {
    try {
      const r = await HttpClient.fetchPageQuick(origin + '/', origin + '/');
      if (r.html.length > 0 && DomainResolver.isContent(r.html)) {
        return origin;
      }
    } catch (e) {
    }
    return '';
  }

  static generatedSeeds(): string[] {
    const out: string[] = [];
    const remote: string[] = ParserConfig.routes().suffixes;
    const sufs: string[] = remote.length > 0 ? remote : SiteConfig.FALLBACK_SUFFIXES;
    const words: string[] = SiteConfig.DOMAIN_WORDS;
    for (let i = 0; i < words.length && out.length < 10; i++) {
      for (let j = 0; j < sufs.length && out.length < 10; j++) {
        out.push('https://' + words[i] + '.' + sufs[j]);
      }
    }
    return out;
  }

  private static persist(): void {
    if (DomainResolver.pref === null) {
      return;
    }
    DomainResolver.pref.put('routes', JSON.stringify(DomainResolver.cache)).catch(() => {
    });
    DomainResolver.pref.put('savedAt', DomainResolver.savedAt).catch(() => {
    });
    DomainResolver.pref.flush().catch(() => {
    });
  }
}
