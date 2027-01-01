import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { SiteConfig } from '../common/SiteConfig';
import { HtmlUtil } from '../common/HtmlUtil';
import { HttpClient } from '../net/HttpClient';
import { RouteConfig, RoutePool } from './RouteConfig';
import { Store } from './Store';

/** 官方角色候选线路：target 是本次本地探测选出的最快目标，candidates 是完整可用候选。 */
export class RouteLine {
  kind: string = 'domestic';
  label: string = '国内访问';
  url: string = '';
  target: string = '';
  candidates: string[] = [];

  constructor(kind: string, label: string, url: string, target: string = '', candidates: string[] = []) {
    this.kind = kind;
    this.label = label;
    this.url = url;
    this.target = target;
    this.candidates = candidates;
  }

  static domestic(url: string, target: string = '', candidates: string[] = []): RouteLine {
    return new RouteLine('domestic', '国内访问', url, target, candidates);
  }

  static overseas(url: string, target: string = '', candidates: string[] = []): RouteLine {
    return new RouteLine('overseas', '海外访问', url, target, candidates);
  }
}

class TimedCandidate {
  origin: string;
  latencyMs: number;

  constructor(origin: string, latencyMs: number) {
    this.origin = origin;
    this.latencyMs = latencyMs;
  }
}

class EmergencyResult {
  lines: RouteLine[];
  reached: boolean;

  constructor(lines: RouteLine[], reached: boolean) {
    this.lines = lines;
    this.reached = reached;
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
  lastAttemptOk: boolean = false;
  attemptTarget: string = '';
  routeSource: string = '';
  configSequence: number = 0;
  configGeneratedAt: string = '';
  configSource: string = '';
}

/**
 * 客户端线路层：
 * - 正常模式只消费 RouteConfig 的签名候选池，并发探测真实内容页并在本机选最快；
 * - 候选池全部不可用时，才用内置 HOME_WAY 应急解析发布页并现场发现内容域；
 * - 任何失败都不清空上次成功候选，当前请求链仍可继续使用旧 cache；
 * - 用户自定义线路始终优先。
 */
class DomainResolveOutcome {
  routes: string[];
  applied: boolean;
  aborted: boolean;

  constructor(routes: string[], applied: boolean, aborted: boolean) {
    this.routes = routes;
    this.applied = applied;
    this.aborted = aborted;
  }
}

export class DomainResolver {
  private static readonly HOME_WAY: string = 'https://army.rdsfxgry.cc/ybml.html';
  private static readonly CACHE_SCHEMA: number = 2;
  private static readonly TTL_MS: number = 10 * 60 * 1000;
  private static readonly LABEL_RANGE: number = 300;
  private static readonly LABEL_GAP: number = 80;
  private static readonly MAX_FOLLOW: number = 8;
  private static readonly DOMESTIC_LABELS: string[] = ['国内访问', '最新地址', '国内线路'];
  private static readonly OVERSEAS_LABELS: string[] = ['海外访问', '永久地址', '海外线路'];
  private static pref: preferences.Preferences | null = null;
  private static lines: RouteLine[] = [];
  private static cache: string[] = [];
  private static savedAt: number = 0;
  private static resolving: Promise<DomainResolveOutcome> | null = null;
  /** 并发解析代次：仅最后启动的一次可提交成功/失败状态，旧探测不得覆盖新结果。 */
  private static resolveEpoch: number = 0;
  /** 由业务运行时注入：解析等待、候选探测、应急解析、结果发布前统一检查。 */
  private static sessionGuard: () => boolean = (): boolean => true;
  private static failures: number = 0;
  private static reachedReleasePage: boolean = false;
  private static verifiedTarget: boolean = false;
  private static bestTarget: string = '';
  private static lastError: string = '';
  private static lastAttemptOk: boolean = false;
  private static attemptTarget: string = '';
  private static routeSource: string = '';

  static async init(ctx: common.UIAbilityContext): Promise<void> {
    try {
      const pref: preferences.Preferences = await preferences.getPreferences(ctx, 'mrds_routes');
      DomainResolver.pref = pref;
      const schema: number = pref.getSync('cacheSchema', 0) as number;
      if (schema !== DomainResolver.CACHE_SCHEMA) {
        DomainResolver.lines = [];
        DomainResolver.cache = [];
        DomainResolver.savedAt = 0;
        return;
      }
      DomainResolver.savedAt = pref.getSync('savedAt', 0) as number;
      const raw: string = pref.getSync('linesV2', '') as string;
      DomainResolver.lines = DomainResolver.decodeLines(raw);
      DomainResolver.cache = DomainResolver.flatten(DomainResolver.lines);
      DomainResolver.verifiedTarget = DomainResolver.cache.length > 0;
      DomainResolver.bestTarget = DomainResolver.cache.length > 0 ? DomainResolver.cache[0] : '';
      DomainResolver.lastAttemptOk = DomainResolver.verifiedTarget;
      DomainResolver.attemptTarget = DomainResolver.bestTarget;
    } catch (e) {
      console.warn('route cache load failed');
    }
  }

  static linesOf(): RouteLine[] {
    return DomainResolver.lines.slice(0);
  }

  static labelOf(origin: string): string {
    const target: string = DomainResolver.normalize(origin);
    for (let i = 0; i < DomainResolver.lines.length; i++) {
      const line: RouteLine = DomainResolver.lines[i];
      if (DomainResolver.normalize(line.url) === target ||
        (line.target.length > 0 && DomainResolver.normalize(line.target) === target)) {
        return line.label;
      }
      for (let j = 0; j < line.candidates.length; j++) {
        if (DomainResolver.normalize(line.candidates[j]) === target) {
          return line.label;
        }
      }
    }
    return '';
  }

  static lineOf(origin: string): string {
    const target: string = DomainResolver.normalize(origin);
    for (let i = 0; i < DomainResolver.lines.length; i++) {
      const line: RouteLine = DomainResolver.lines[i];
      if (DomainResolver.normalize(line.url) === target ||
        (line.target.length > 0 && DomainResolver.normalize(line.target) === target)) {
        return line.target.length > 0 ? line.target : line.url;
      }
      for (let j = 0; j < line.candidates.length; j++) {
        if (DomainResolver.normalize(line.candidates[j]) === target) {
          return line.candidates[j];
        }
      }
    }
    return '';
  }

  static invalidate(): void {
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
    st.lastAttemptOk = DomainResolver.lastAttemptOk;
    st.attemptTarget = DomainResolver.attemptTarget;
    st.routeSource = DomainResolver.routeSource;
    const config = RouteConfig.snapshot();
    st.configSequence = config.sequence;
    st.configGeneratedAt = config.generatedAt;
    st.configSource = config.source;
    return st;
  }

  static setSessionGuard(guard: () => boolean): void {
    DomainResolver.sessionGuard = guard;
  }

  private static guardOf(isActive?: () => boolean): () => boolean {
    if (isActive === undefined) {
      return DomainResolver.sessionGuard;
    }
    return (): boolean => isActive() && DomainResolver.sessionGuard();
  }

  /** 返回 applied / failed / aborted；业务层据 aborted 保留待处理快照。 */
  static async force(isActive?: () => boolean): Promise<string> {
    const guard: () => boolean = DomainResolver.guardOf(isActive);
    if (!guard()) {
      return 'aborted';
    }
    DomainResolver.invalidate();
    const pending: Promise<DomainResolveOutcome> | null = DomainResolver.resolving;
    if (pending !== null) {
      const waitTask: Promise<DomainResolveOutcome> = pending;
      try {
        await waitTask;
      } catch (e) {
      }
      if (!guard()) {
        return 'aborted';
      }
      DomainResolver.invalidate();
    }
    const task: Promise<DomainResolveOutcome> = DomainResolver.resolve(guard);
    DomainResolver.resolving = task;
    task.finally(() => {
      if (DomainResolver.resolving === task) {
        DomainResolver.resolving = null;
      }
    });
    try {
      const outcome: DomainResolveOutcome = await task;
      if (outcome.aborted || !guard()) {
        return 'aborted';
      }
      return outcome.applied ? 'applied' : 'failed';
    } catch (e) {
      return guard() ? 'failed' : 'aborted';
    }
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
    DomainResolver.lastAttemptOk = false;
    DomainResolver.attemptTarget = '';
    DomainResolver.routeSource = '';
    if (DomainResolver.pref !== null) {
      DomainResolver.pref.put('linesV2', '').catch(() => {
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

  /** 自定义线路统一按 origin 使用，兼容旧版本保存的带 path/尾斜杠值。 */
  private static customRoute(): string {
    const raw: string = Store.customLine();
    if (raw.length === 0) {
      return '';
    }
    const origin: string = HttpClient.originOf(raw);
    return origin.length > 0 ? origin : raw;
  }

  static readyRoutes(): string[] {
    const custom: string = DomainResolver.customRoute();
    if (custom.length > 0) {
      return DomainResolver.dedupe([custom].concat(DomainResolver.cache));
    }
    return DomainResolver.cache.slice(0);
  }

  static warm(): void {
    DomainResolver.routes().catch(() => {
    });
  }

  static async routes(force: boolean = false, ignoreCustom: boolean = false,
    isActive?: () => boolean): Promise<string[]> {
    const guard: () => boolean = DomainResolver.guardOf(isActive);
    if (!guard()) {
      return DomainResolver.cache.slice(0);
    }
    if (force) {
      DomainResolver.invalidate();
      const pending: Promise<DomainResolveOutcome> | null = DomainResolver.resolving;
      if (pending !== null) {
        const waitTask: Promise<DomainResolveOutcome> = pending;
        // 强制同步必须等旧的后台解析结束，再用新远程配置重新解析，不能复用旧结果。
        try {
          await waitTask;
        } catch (e) {
        }
        if (!guard()) {
          return DomainResolver.cache.slice(0);
        }
        DomainResolver.invalidate();
      }
    }
    const custom: string = ignoreCustom ? '' : DomainResolver.customRoute();
    if (!force && custom.length > 0) {
      return DomainResolver.dedupe([custom].concat(DomainResolver.cache));
    }
    if (!force && DomainResolver.cache.length > 0 &&
      Date.now() - DomainResolver.savedAt < DomainResolver.TTL_MS) {
      return DomainResolver.cache;
    }
    const inFlight: Promise<DomainResolveOutcome> | null = DomainResolver.resolving;
    let routes: string[] = DomainResolver.cache.slice(0);
    if (inFlight !== null) {
      const waitTask: Promise<DomainResolveOutcome> = inFlight;
      try {
        const joined: DomainResolveOutcome = await waitTask;
        routes = joined.routes;
      } catch (e) {
        routes = DomainResolver.cache.slice(0);
      }
    } else {
      const task: Promise<DomainResolveOutcome> = DomainResolver.resolve(guard);
      DomainResolver.resolving = task;
      task.finally(() => {
        if (DomainResolver.resolving === task) {
          DomainResolver.resolving = null;
        }
      });
      try {
        const outcome: DomainResolveOutcome = await task;
        routes = outcome.routes;
      } catch (e) {
        routes = DomainResolver.cache.slice(0);
      }
    }
    if (!guard()) {
      return DomainResolver.cache.slice(0);
    }
    // force 强制刷新官方候选池，但仍须保证用户中途设置的优先线路排在返回结果最前。
    const currentCustom: string = ignoreCustom ? '' : DomainResolver.customRoute();
    if (currentCustom.length > 0) {
      return DomainResolver.dedupe([currentCustom].concat(routes));
    }
    return routes;
  }

  /** 正常：快照候选池本地探测；失败：内置发布页应急解析。失败保留旧 cache。 */
  private static async resolve(guard: () => boolean): Promise<DomainResolveOutcome> {
    if (!guard()) {
      return new DomainResolveOutcome(DomainResolver.cache.slice(0), false, true);
    }
    const epoch: number = ++DomainResolver.resolveEpoch;
    const current = (): boolean => epoch === DomainResolver.resolveEpoch;
    DomainResolver.lastAttemptOk = false;
    DomainResolver.attemptTarget = '';
    DomainResolver.lastError = '';
    DomainResolver.reachedReleasePage = false;
    const snapshot = RouteConfig.snapshot();
    let source: string = snapshot.source === '内置' ? 'builtin' : 'snapshot';
    let lines: RouteLine[] = await DomainResolver.probePools(RouteConfig.routes(), guard);
    if (!guard() || !current()) {
      return new DomainResolveOutcome(DomainResolver.cache.slice(0), false, true);
    }
    let verified: boolean = DomainResolver.hasVerified(lines);
    if (!verified) {
      const emergency: EmergencyResult = await DomainResolver.emergencyResolve(guard);
      if (!guard() || !current()) {
        return new DomainResolveOutcome(DomainResolver.cache.slice(0), false, true);
      }
      DomainResolver.reachedReleasePage = emergency.reached;
      if (DomainResolver.hasVerified(emergency.lines)) {
        lines = emergency.lines;
        verified = true;
        source = 'emergency';
      }
    }
    if (!guard() || !current()) {
      return new DomainResolveOutcome(DomainResolver.cache.slice(0), false, true);
    }
    if (verified) {
      const cache: string[] = DomainResolver.flatten(lines);
      DomainResolver.lines = lines;
      DomainResolver.cache = cache;
      DomainResolver.savedAt = Date.now();
      DomainResolver.failures = 0;
      DomainResolver.verifiedTarget = true;
      DomainResolver.bestTarget = cache[0];
      DomainResolver.lastAttemptOk = true;
      DomainResolver.attemptTarget = cache[0];
      DomainResolver.routeSource = source;
      DomainResolver.lastError = '';
      DomainResolver.persist();
      if (Store.customLine().length === 0 && DomainResolver.labelOf(Store.baseUrl()).length === 0) {
        Store.setBase(DomainResolver.bestTarget).catch(() => {
        });
      }
      console.info('route candidates -> ' + cache.join(',') + ' source=' + source +
        ' target=' + DomainResolver.bestTarget);
      return new DomainResolveOutcome(DomainResolver.cache, true, false);
    }
    if (!guard() || !current()) {
      return new DomainResolveOutcome(DomainResolver.cache.slice(0), false, true);
    }
    DomainResolver.savedAt = 0;
    DomainResolver.lastAttemptOk = false;
    DomainResolver.attemptTarget = '';
    DomainResolver.lastError = DomainResolver.reachedReleasePage ?
      '线路清单候选均不可用，发布页也未验证出内容域' : '线路清单候选均不可用，内置发布页也暂不可访问';
    console.warn('route resolve failed: ' + DomainResolver.lastError + '; keep candidates=' +
      DomainResolver.cache.join(','));
    return new DomainResolveOutcome(DomainResolver.cache, false, false);
  }

  private static hasVerified(lines: RouteLine[]): boolean {
    for (let i = 0; i < lines.length; i++) {
      if (lines[i].candidates.length > 0) {
        return true;
      }
    }
    return false;
  }

  private static flatten(lines: RouteLine[]): string[] {
    const out: string[] = [];
    for (let i = 0; i < lines.length; i++) {
      const candidates: string[] = lines[i].candidates;
      for (let j = 0; j < candidates.length; j++) {
        if (out.indexOf(candidates[j]) < 0) {
          out.push(candidates[j]);
        }
      }
    }
    return out;
  }

  private static async probePools(pools: RoutePool[], guard: () => boolean): Promise<RouteLine[]> {
    if (!guard()) {
      return [];
    }
    const tasks: Promise<RouteLine>[] = [];
    for (let i = 0; i < pools.length; i++) {
      if (!guard()) {
        break;
      }
      tasks.push(DomainResolver.probePool(pools[i], guard));
    }
    return await Promise.all(tasks);
  }

  /** 并发探测目标与入口，按真实网络 RTT 排序；entry 仅作候选兜底。 */
  private static async probePool(pool: RoutePool, guard: () => boolean): Promise<RouteLine> {
    const inputs: string[] = DomainResolver.dedupe(pool.targets.concat([pool.entry]));
    const pending: Promise<TimedCandidate | null>[] = [];
    for (let i = 0; i < inputs.length; i++) {
      if (!guard()) {
        break;
      }
      pending.push(DomainResolver.probeTimed(inputs[i], guard));
    }
    const measured: (TimedCandidate | null)[] = await Promise.all(pending);
    if (!guard()) {
      return new RouteLine(pool.role, pool.label, pool.entry, '', []);
    }
    const seen: string[] = [];
    const verified: TimedCandidate[] = [];
    for (let i = 0; i < measured.length; i++) {
      const item: TimedCandidate | null = measured[i];
      if (item === null || seen.indexOf(item.origin) >= 0) {
        continue;
      }
      seen.push(item.origin);
      verified.push(item);
    }
    verified.sort((a: TimedCandidate, b: TimedCandidate): number => a.latencyMs - b.latencyMs);
    const origins: string[] = [];
    for (let i = 0; i < verified.length; i++) {
      origins.push(verified[i].origin);
    }
    return new RouteLine(pool.role, pool.label, pool.entry, origins.length > 0 ? origins[0] : '', origins);
  }

  private static async probeTimed(origin: string, guard: () => boolean): Promise<TimedCandidate | null> {
    if (!guard()) {
      return null;
    }
    const startedAt: number = Date.now();
    try {
      const r = await HttpClient.fetchPageQuick(origin + '/', origin + '/', guard);
      if (!guard()) {
        return null;
      }
      if (r.html.length > 0 && DomainResolver.isContent(r.html)) {
        const finalOrigin: string = HttpClient.originOf(r.url);
        const selected: string = finalOrigin.length > 0 ? finalOrigin : origin;
        return new TimedCandidate(selected, Date.now() - startedAt);
      }
    } catch (e) {
    }
    return null;
  }

  private static async emergencyResolve(guard: () => boolean): Promise<EmergencyResult> {
    if (!guard()) {
      return new EmergencyResult([], false);
    }
    try {
      const page = await HttpClient.fetchPageQuick(DomainResolver.HOME_WAY, '', guard);
      if (!guard()) {
        return new EmergencyResult([], false);
      }
      const parsed: RouteLine[] = DomainResolver.parseReleaseLines(page.html);
      let domestic: string = '';
      let overseas: string = '';
      for (let i = 0; i < parsed.length; i++) {
        if (parsed[i].kind === 'domestic' && domestic.length === 0) {
          domestic = parsed[i].url;
        } else if (parsed[i].kind === 'overseas' && overseas.length === 0) {
          overseas = parsed[i].url;
        }
      }
      const reached: boolean = parsed.length > 0;
      if (domestic.length === 0) {
        domestic = SiteConfig.DOMESTIC_LINE;
      }
      if (overseas.length === 0) {
        overseas = SiteConfig.OVERSEAS_LINE;
      }
      const tasks: Promise<RouteLine>[] = [
        DomainResolver.discoverEntry('domestic', '国内访问', domestic, guard)
      ];
      if (DomainResolver.normalize(overseas) !== DomainResolver.normalize(domestic)) {
        tasks.push(DomainResolver.discoverEntry('overseas', '海外访问', overseas, guard));
      }
      const lines: RouteLine[] = await Promise.all(tasks);
      if (!guard()) {
        return new EmergencyResult([], false);
      }
      return new EmergencyResult(lines, reached);
    } catch (e) {
      return new EmergencyResult([], false);
    }
  }

  /** 应急模式：跟进入口页列出的候选域，并发验证并返回本地最快优先的完整候选。 */
  private static async discoverEntry(role: string, label: string, entry: string, guard: () => boolean): Promise<RouteLine> {
    if (!guard()) {
      return new RouteLine(role, label, entry, '', []);
    }
    try {
      const r = await HttpClient.fetchPageQuick(entry + '/', entry + '/', guard);
      if (!guard()) {
        return new RouteLine(role, label, entry, '', []);
      }
      if (r.html.length > 0 && DomainResolver.isContent(r.html)) {
        const finalOrigin: string = HttpClient.originOf(r.url);
        const target: string = finalOrigin.length > 0 ? finalOrigin : entry;
        return new RouteLine(role, label, entry, target, [target]);
      }
      const links: string[] = HtmlUtil.all(r.html, 'href="(https?://[^"]+)"', 160);
      const preferred: string[] = [];
      const others: string[] = [];
      for (let i = 0; i < links.length; i++) {
        const candidate: string = HttpClient.originOf(links[i]);
        if (candidate.length === 0 || DomainResolver.normalize(candidate) === DomainResolver.normalize(entry) ||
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
      const pending: Promise<TimedCandidate | null>[] = [];
      for (let i = 0; i < candidates.length; i++) {
        if (!guard()) {
          break;
        }
        pending.push(DomainResolver.probeTimed(candidates[i], guard));
      }
      const measured: (TimedCandidate | null)[] = await Promise.all(pending);
      if (!guard()) {
        return new RouteLine(role, label, entry, '', []);
      }
      const seen: string[] = [];
      const verified: TimedCandidate[] = [];
      for (let i = 0; i < measured.length; i++) {
        const item: TimedCandidate | null = measured[i];
        if (item === null || seen.indexOf(item.origin) >= 0) {
          continue;
        }
        seen.push(item.origin);
        verified.push(item);
      }
      verified.sort((a: TimedCandidate, b: TimedCandidate): number => a.latencyMs - b.latencyMs);
      const origins: string[] = [];
      for (let i = 0; i < verified.length; i++) {
        origins.push(verified[i].origin);
      }
      return new RouteLine(role, label, entry, origins.length > 0 ? origins[0] : '', origins);
    } catch (e) {
      return new RouteLine(role, label, entry, '', []);
    }
  }

  private static likelyContent(origin: string): boolean {
    const host: string = origin.replace('https://', '').replace('http://', '');
    const labels: string[] = host.split('.');
    return labels.length >= 3 && !host.startsWith('www.') && host.indexOf('mrds') < 0;
  }

  /** 从发布页 HTML 里取带标签的两条线路；应急解析与纯函数回归共用。 */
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

  private static encodeLines(lines: RouteLine[]): string {
    return JSON.stringify(lines);
  }

  private static decodeLines(raw: string): RouteLine[] {
    const out: RouteLine[] = [];
    if (raw.length === 0) {
      return out;
    }
    try {
      const rows: RouteLine[] = JSON.parse(raw) as RouteLine[];
      if (!(rows instanceof Array)) {
        return out;
      }
      for (let i = 0; i < rows.length; i++) {
        const row: RouteLine = rows[i];
        if (row === null || typeof row !== 'object' || typeof row.kind !== 'string' ||
          typeof row.label !== 'string' || typeof row.url !== 'string' || row.url.length === 0) {
          continue;
        }
        const target: string = typeof row.target === 'string' ? row.target : '';
        const candidates: string[] = row.candidates instanceof Array ? row.candidates : [];
        out.push(new RouteLine(row.kind, row.label, row.url, target, candidates));
      }
    } catch (e) {
      return [];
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

  static async probeContent(origin: string, thorough: boolean = false,
    isActive?: () => boolean): Promise<string> {
    const guard: () => boolean = DomainResolver.guardOf(isActive);
    if (!guard()) {
      return '';
    }
    try {
      const r = thorough ?
        await HttpClient.fetchPageBudget(origin + '/', origin + '/', 12000, {}, guard) :
        await HttpClient.fetchPageQuick(origin + '/', origin + '/', guard);
      if (guard() && r.html.length > 0 && DomainResolver.isContent(r.html)) {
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
    DomainResolver.pref.put('cacheSchema', DomainResolver.CACHE_SCHEMA).catch(() => {
    });
    DomainResolver.pref.put('linesV2', DomainResolver.encodeLines(DomainResolver.lines)).catch(() => {
    });
    DomainResolver.pref.put('routes', JSON.stringify(DomainResolver.cache)).catch(() => {
    });
    DomainResolver.pref.put('savedAt', DomainResolver.savedAt).catch(() => {
    });
    DomainResolver.pref.flush().catch(() => {
    });
  }
}
