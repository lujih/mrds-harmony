import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { SiteConfig } from '../common/SiteConfig';
import { HtmlUtil } from '../common/HtmlUtil';
import { HttpClient } from '../net/HttpClient';
import { RouteConfig } from './RouteConfig';
import { Store } from './Store';

/**
 * 官方线路（发布页「回家的路」）：
 * - 国内访问：地址会不定时轮换，是日常使用的入口；
 * - 海外访问：几乎不变，国内访问不可达时兜底。
 * target 是入口最终解析出的真实内容域（入口本身可能只是跳转/导航页）。
 */
export class RouteLine {
  kind: string = 'domestic';
  label: string = '国内访问';
  url: string = '';
  target: string = '';

  constructor(kind: string, label: string, url: string, target: string) {
    this.kind = kind;
    this.label = label;
    this.url = url;
    this.target = target;
  }

  static domestic(url: string, target: string = ''): RouteLine {
    return new RouteLine('domestic', '国内访问', url, target);
  }

  static overseas(url: string, target: string = ''): RouteLine {
    return new RouteLine('overseas', '海外访问', url, target);
  }
}

export class RouteStatus {
  lines: RouteLine[] = [];
  routes: string[] = [];
  savedAt: number = 0;
  resolving: boolean = false;
  reachedReleasePage: boolean = false;
  verifiedTarget: boolean = false;
  bestTarget: string = '';
  lastError: string = '';
  configVersion: number = 0;
  configUpdatedAt: string = '';
  configSource: string = '';
}

/**
 * 线路解析：
 * - 只认发布页上的「国内访问 / 海外访问」两条官方线路，不再维护内置镜像表；
 * - 入口若是跳转/导航页，只跟它自己列出的链接解析出真实内容域；
 * - 解析结果持久化，10 分钟内直接复用；
 * - 用户自定义线路始终优先。
 */
export class DomainResolver {
  private static readonly HOME_WAY: string = 'https://army.rdsfxgry.cc/ybml.html';
  private static readonly TTL_MS: number = 10 * 60 * 1000;
  /** 标签到链接之间允许的原始 HTML 距离 */
  private static readonly LABEL_RANGE: number = 300;
  /** 去标签后标签距链接的最大字符数，避免把上一行的标签算到下一行 */
  private static readonly LABEL_GAP: number = 80;
  /** 导航页最多跟多少个候选域，避免一次解析打太多请求 */
  private static readonly MAX_FOLLOW: number = 6;
  private static readonly DOMESTIC_LABELS: string[] = ['国内访问', '最新地址', '国内线路'];
  private static readonly OVERSEAS_LABELS: string[] = ['海外访问', '永久地址', '海外线路'];
  private static pref: preferences.Preferences | null = null;
  private static lines: RouteLine[] = [];
  private static cache: string[] = [];
  private static savedAt: number = 0;
  private static resolving: Promise<string[]> | null = null;
  private static failures: number = 0;
  private static reachedReleasePage: boolean = false;
  private static verifiedTarget: boolean = false;
  private static bestTarget: string = '';
  private static lastError: string = '';

  static async init(ctx: common.UIAbilityContext): Promise<void> {
    try {
      DomainResolver.pref = await preferences.getPreferences(ctx, 'mrds_routes');
      DomainResolver.savedAt = DomainResolver.pref.getSync('savedAt', 0) as number;
      const raw: string = DomainResolver.pref.getSync('lines', '') as string;
      DomainResolver.lines = DomainResolver.decodeLines(raw);
      if (DomainResolver.lines.length === 0) {
        // 旧缓存只有 URL、没有国内/海外标签，无法判断身份，直接丢弃等发布页重解析。
        DomainResolver.savedAt = 0;
      }
      DomainResolver.cache = DomainResolver.cacheOf(DomainResolver.lines);
    } catch (e) {
      console.warn('route cache load failed');
    }
  }

  /** 当前缓存的两条官方线路（可能为空，等解析完成） */
  static linesOf(): RouteLine[] {
    return DomainResolver.lines.slice(0);
  }

  /** 线路标签，用于设置页展示；origin 可以是入口或解析后的目标 */
  static labelOf(origin: string): string {
    const target: string = DomainResolver.normalize(origin);
    for (let i = 0; i < DomainResolver.lines.length; i++) {
      const line: RouteLine = DomainResolver.lines[i];
      if (DomainResolver.normalize(line.url) === target ||
        (line.target.length > 0 && DomainResolver.normalize(line.target) === target)) {
        return line.label;
      }
    }
    return '';
  }

  /** 命中官方入口或解析目标时，返回该线路当前最该使用的 URL（优先 target） */
  static lineOf(origin: string): string {
    const target: string = DomainResolver.normalize(origin);
    for (let i = 0; i < DomainResolver.lines.length; i++) {
      const line: RouteLine = DomainResolver.lines[i];
      if (DomainResolver.normalize(line.url) === target ||
        (line.target.length > 0 && DomainResolver.normalize(line.target) === target)) {
        return line.target.length > 0 ? line.target : line.url;
      }
    }
    return '';
  }

  static invalidate(): void {
    // 保留已解析的 URL 供本轮先用，只让 TTL 失效，下次请求重新解析。
    DomainResolver.savedAt = 0;
    DomainResolver.failures = 0;
  }

  static cachedRoutes(): string[] {
    return DomainResolver.cache;
  }

  static status(): RouteStatus {
    const st: RouteStatus = new RouteStatus();
    st.lines = DomainResolver.linesOf();
    st.routes = DomainResolver.cache.slice(0);
    st.savedAt = DomainResolver.savedAt;
    st.resolving = DomainResolver.resolving !== null;
    st.reachedReleasePage = DomainResolver.reachedReleasePage;
    st.verifiedTarget = DomainResolver.verifiedTarget;
    st.bestTarget = DomainResolver.bestTarget;
    st.lastError = DomainResolver.lastError;
    const config = RouteConfig.snapshot();
    st.configVersion = config.version;
    st.configUpdatedAt = config.updatedAt;
    st.configSource = config.source;
    return st;
  }

  static async force(): Promise<string[]> {
    DomainResolver.invalidate();
    return DomainResolver.routes(true);
  }

  static clearCache(): void {
    DomainResolver.lines = [];
    DomainResolver.cache = [];
    DomainResolver.savedAt = 0;
    DomainResolver.failures = 0;
    DomainResolver.reachedReleasePage = false;
    DomainResolver.verifiedTarget = false;
    DomainResolver.bestTarget = '';
    DomainResolver.lastError = '';
    if (DomainResolver.pref !== null) {
      DomainResolver.pref.put('lines', '').catch(() => {
      });
      DomainResolver.pref.put('routes', '[]').catch(() => {
      });
      DomainResolver.pref.put('savedAt', 0).catch(() => {
      });
      DomainResolver.pref.flush().catch(() => {
      });
    }
  }

  static reportSuccess(): void {
    DomainResolver.failures = 0;
  }

  static reportFailure(origin: string): void {
    console.info('route fail ' + origin);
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
      if (DomainResolver.resolving !== null) {
        // 强制同步必须等旧的后台解析结束，再用新远程配置重新解析，不能复用旧结果。
        try {
          await DomainResolver.resolving;
        } catch (e) {
        }
        DomainResolver.invalidate();
      }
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

  /** 抓发布页，只取「国内访问 / 海外访问」两条线路，并解析出入口的真实内容域 */
  private static async resolve(): Promise<string[]> {
    const entries: string[] = [];
    const homeways: string[] = RouteConfig.routes().homeway;
    for (let i = 0; i < homeways.length; i++) {
      entries.push(homeways[i]);
    }
    entries.push(DomainResolver.HOME_WAY);
    const unique: string[] = DomainResolver.dedupe(entries);
    const pages: (string | null)[] = await Promise.all(unique.map(async (url: string) => {
      try {
        return (await HttpClient.fetchPageQuick(url, '')).html;
      } catch (e) {
        return null;
      }
    }));

    let domestic: string = '';
    let overseas: string = '';
    let reached: boolean = false;
    for (let i = 0; i < pages.length; i++) {
      const page: string | null = pages[i];
      if (page === null || page.length === 0) {
        continue;
      }
      reached = true;
      const parsed: RouteLine[] = DomainResolver.parseReleaseLines(page);
      for (let j = 0; j < parsed.length; j++) {
        if (parsed[j].kind === 'domestic' && domestic.length === 0) {
          domestic = parsed[j].url;
        } else if (parsed[j].kind === 'overseas' && overseas.length === 0) {
          overseas = parsed[j].url;
        }
      }
    }
    if (domestic.length === 0) {
      domestic = SiteConfig.DOMESTIC_LINE;
    }
    if (overseas.length === 0) {
      overseas = SiteConfig.OVERSEAS_LINE;
    }

    // 国内线路优先解析；它可用时不必再花超时预算去探海外入口。
    const domesticTarget: string = await DomainResolver.resolveTarget(domestic);
    let overseasTarget: string = '';
    if (domesticTarget.length === 0) {
      overseasTarget = await DomainResolver.resolveTarget(overseas);
    }
    const verified: boolean = domesticTarget.length > 0 || overseasTarget.length > 0;
    DomainResolver.reachedReleasePage = reached;
    DomainResolver.verifiedTarget = verified;
    DomainResolver.bestTarget = domesticTarget.length > 0 ? domesticTarget : overseasTarget;
    DomainResolver.lastError = !reached ? '官方发布页暂不可访问' :
      (!verified ? '未探测到可用的真实内容域' : '');

    const lines: RouteLine[] = [];
    lines.push(RouteLine.domestic(domestic, domesticTarget));
    if (DomainResolver.normalize(overseas) !== DomainResolver.normalize(domestic)) {
      lines.push(RouteLine.overseas(overseas, overseasTarget));
    }
    DomainResolver.lines = lines;
    DomainResolver.cache = DomainResolver.cacheOf(lines);
    // 只有拿到并验证真实内容域才写 TTL；仅抓到入口或全部失败时下次继续重试。
    DomainResolver.savedAt = verified ? Date.now() : 0;
    DomainResolver.failures = 0;
    DomainResolver.persist();
    // 旧版本可能把已下线的镜像存成了 baseUrl；只切到本次已探测成功的真实内容域。
    if (verified && Store.customLine().length === 0 && DomainResolver.labelOf(Store.baseUrl()).length === 0) {
      Store.setBase(DomainResolver.bestTarget).catch(() => {
      });
    }
    console.info('route resolved -> ' + DomainResolver.cache.join(',') +
      ' verified=' + (verified ? 'true' : 'false') + ' target=' + DomainResolver.bestTarget);
    return DomainResolver.cache;
  }

  /**
   * 解析单个入口：能直接出内容页就用它；否则读取入口页，只跟页面里列出的链接，
   * 优先 mrds 域和当前后缀，最多并发探测 MAX_FOLLOW 个。
   */
  private static async resolveTarget(origin: string): Promise<string> {
    try {
      const r = await HttpClient.fetchPageQuick(origin + '/', origin + '/');
      if (r.html.length > 0 && DomainResolver.isContent(r.html)) {
        const finalOrigin: string = HttpClient.originOf(r.url);
        return finalOrigin.length > 0 ? finalOrigin : origin;
      }
      const links: string[] = HtmlUtil.all(r.html, 'href="(https?://[^"]+)"', 120);
      const preferred: string[] = [];
      const others: string[] = [];
      for (let i = 0; i < links.length; i++) {
        const candidate: string = HttpClient.originOf(links[i]);
        if (candidate.length === 0 || DomainResolver.normalize(candidate) === DomainResolver.normalize(origin) ||
          preferred.indexOf(candidate) >= 0 || others.indexOf(candidate) >= 0) {
          continue;
        }
        if (DomainResolver.likelyContent(candidate)) {
          preferred.push(candidate);
        } else {
          others.push(candidate);
        }
      }
      const candidates: string[] = preferred.concat(others).slice(0, DomainResolver.MAX_FOLLOW);
      const results: string[] = await Promise.all(
        candidates.map((o: string) => DomainResolver.probeContent(o)));
      for (let i = 0; i < results.length; i++) {
        if (results[i].length > 0) {
          return results[i];
        }
      }
    } catch (e) {
    }
    return '';
  }

  /**
   * 导航页上的链接是否更像本站内容域：
   * - 远程 suffix 命中优先；
   * - 轮换内容域通常为「随机词 + 随机后缀」，按多级子域形态优先，不再把后缀表当白名单；
   * - 所有候选仍必须通过真实内容页标记验证。
   */
  private static likelyContent(origin: string): boolean {
    const host: string = origin.replace('https://', '').replace('http://', '');
    const suffixes: string[] = RouteConfig.routes().suffixes;
    for (let i = 0; i < suffixes.length; i++) {
      if (host.endsWith('.' + suffixes[i]) || host === suffixes[i]) {
        return true;
      }
    }
    const labels: string[] = host.split('.');
    return labels.length >= 3 && !host.startsWith('www.') && host.indexOf('mrds') < 0;
  }

  /**
   * 从发布页 HTML 里取带标签的两条线路。
   * 发布页形如：<li><strong>每日大赛 最新地址</strong><span>…</span><a href="https://…">…</a></li>
   * 同一行里可能同时出现多个标签，取离链接最近的那个。
   */
  static parseReleaseLines(html: string): RouteLine[] {
    const found: RouteLine[] = [];
    if (html.length === 0) {
      return found;
    }
    const reg = new RegExp('href="(https?://[^"]+)"', 'gi');
    let m = reg.exec(html);
    while (m !== null && found.length < 2) {
      const url: string = HttpClient.originOf(m[1]);
      if (url.length > 0) {
        const from: number = Math.max(0, m.index - DomainResolver.LABEL_RANGE);
        const before: string = HtmlUtil.strip(html.substring(from, m.index));
        const dom: number = DomainResolver.lastLabel(before, DomainResolver.DOMESTIC_LABELS);
        const ovs: number = DomainResolver.lastLabel(before, DomainResolver.OVERSEAS_LABELS);
        const nearest: number = Math.max(dom, ovs);
        const close: boolean = nearest >= 0 && before.length - nearest <= DomainResolver.LABEL_GAP;
        if (close && dom >= ovs && !DomainResolver.hasKind(found, 'domestic')) {
          found.push(RouteLine.domestic(url));
        } else if (close && ovs > dom && !DomainResolver.hasKind(found, 'overseas')) {
          found.push(RouteLine.overseas(url));
        }
      }
      m = reg.exec(html);
    }
    if (found.length < 2) {
      // 有些发布页把地址渲染成纯文本而不是链接
      const text: string = HtmlUtil.strip(html);
      DomainResolver.collectTextLine(text, DomainResolver.DOMESTIC_LABELS, 'domestic', found);
      DomainResolver.collectTextLine(text, DomainResolver.OVERSEAS_LABELS, 'overseas', found);
    }
    return found;
  }

  private static collectTextLine(text: string, labels: string[], kind: string, found: RouteLine[]): void {
    if (DomainResolver.hasKind(found, kind)) {
      return;
    }
    for (let i = 0; i < labels.length; i++) {
      const reg = new RegExp(labels[i] + '[\\s\\S]{0,40}?((?:https?://)?[a-z0-9-]+(?:\\.[a-z0-9-]+)+)', 'i');
      const m = reg.exec(text);
      if (m === null) {
        continue;
      }
      const raw: string = m[1].startsWith('http') ? m[1] : 'https://' + m[1];
      const url: string = HttpClient.originOf(raw);
      if (url.length === 0) {
        continue;
      }
      found.push(kind === 'domestic' ? RouteLine.domestic(url) : RouteLine.overseas(url));
      return;
    }
  }

  private static lastLabel(text: string, labels: string[]): number {
    let at: number = -1;
    for (let i = 0; i < labels.length; i++) {
      const idx: number = text.lastIndexOf(labels[i]);
      if (idx > at) {
        at = idx;
      }
    }
    return at;
  }

  private static hasKind(lines: RouteLine[], kind: string): boolean {
    for (let i = 0; i < lines.length; i++) {
      if (lines[i].kind === kind) {
        return true;
      }
    }
    return false;
  }

  private static normalize(url: string): string {
    let out: string = url.trim();
    while (out.length > 0 && out.charAt(out.length - 1) === '/') {
      out = out.substring(0, out.length - 1);
    }
    return out.toLowerCase();
  }

  private static cacheOf(lines: RouteLine[]): string[] {
    const out: string[] = [];
    for (let i = 0; i < lines.length; i++) {
      const url: string = lines[i].target.length > 0 ? lines[i].target : lines[i].url;
      if (url.length > 0 && out.indexOf(url) < 0) {
        out.push(url);
      }
    }
    return out;
  }

  private static encodeLines(lines: RouteLine[]): string {
    const rows: string[] = [];
    for (let i = 0; i < lines.length; i++) {
      rows.push(lines[i].kind + '|' + lines[i].label + '|' + lines[i].url + '|' + lines[i].target);
    }
    return rows.join('\n');
  }

  private static decodeLines(raw: string): RouteLine[] {
    const out: RouteLine[] = [];
    if (raw.length === 0) {
      return out;
    }
    const rows: string[] = raw.split('\n');
    for (let i = 0; i < rows.length; i++) {
      const cells: string[] = rows[i].split('|');
      if (cells.length >= 3 && cells[2].length > 0) {
        const target: string = cells.length >= 4 ? cells[3] : '';
        out.push(new RouteLine(cells[0], cells[1], cells[2], target));
      }
    }
    return out;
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

  static async probeContent(origin: string, thorough: boolean = false): Promise<string> {
    try {
      // 健康检查用常规超时，避免慢网把可用站点误判为失败。
      const r = thorough ?
        await HttpClient.fetchPageBudget(origin + '/', origin + '/', 12000) :
        await HttpClient.fetchPageQuick(origin + '/', origin + '/');
      if (r.html.length > 0 && DomainResolver.isContent(r.html)) {
        return origin;
      }
    } catch (e) {
    }
    return '';
  }

  static isContent(html: string): boolean {
    if (html.length < 2000) {
      return false;
    }
    const card: number = html.indexOf('post-card-container');
    const article: number = html.indexOf('articleBody');
    return card >= 0 || article >= 0;
  }

  private static persist(): void {
    if (DomainResolver.pref === null) {
      return;
    }
    DomainResolver.pref.put('lines', DomainResolver.encodeLines(DomainResolver.lines)).catch(() => {
    });
    DomainResolver.pref.put('routes', JSON.stringify(DomainResolver.cache)).catch(() => {
    });
    DomainResolver.pref.put('savedAt', DomainResolver.savedAt).catch(() => {
    });
    DomainResolver.pref.flush().catch(() => {
    });
  }
}
