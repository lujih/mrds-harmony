import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { SiteConfig } from '../common/SiteConfig';
import { Fetched, HttpClient } from '../net/HttpClient';

/** 列表页可远程覆盖的解析规则（正则，单/多候选） */
export interface ListRules {
  title: string[];
  cover: string[];
  infoBlock: string;
  author: string;
  dateMeta: string;
  dateText: string;
  badge: string;
}

/** 详情页规则 */
export interface DetailRules {
  title: string[];
  bodyStart: string;
  bodyEnd: string[];
  imageAttrs: string[];
  videoConfig: string;
  videoUrl: string;
}

export interface SearchRules {
  next: string;
}

export interface RoutesRules {
  homeway: string[];
  canonical: string[];
  suffixes: string[];
}

export interface ParserRules {
  version: number;
  updatedAt: string;
  list: ListRules;
  detail: DetailRules;
  search: SearchRules;
  routes: RoutesRules;
}

export const DEFAULT_PARSER_RULES: ParserRules = {
  version: 7,
  updatedAt: '2026-12-28',
  list: {
    title: [
      '<h2[^>]*class="[^"]*post-card-title[^"]*"[^>]*>([\\s\\S]*?)</h2>',
      '<h2[^>]*>([\\s\\S]*?)</h2>',
      '<img[^>]*alt="([^"]+)"[^>]*>'
    ],
    cover: [
      'z-bg-loader-url="([^"]+)"',
      "loadBannerDirect\\('([^']+)'",
      'loadBannerDirect\\("([^"]+)"',
      'data-bg="([^"]+)"',
      'data-original="([^"]+)"',
      'data-src="([^"]+)"',
      '<img[^>]*src="([^"]+)"',
      'itemprop="image" content="([^"]+)"'
    ],
    infoBlock: '<div[^>]*class="?post-card-info"?[^>]*>([\\s\\S]*?)</div>',
    author: 'itemprop="author"[^>]*>([\\s\\S]*?)</span>',
    dateMeta: 'itemprop="datePublished" content="([^"]+)"',
    dateText: 'itemprop="datePublished"[^>]*>([\\s\\S]*?)</span>',
    badge: '<span class="wraps">([^<]*)</span>'
  },
  detail: {
    title: ['<h1[^>]*>([\\s\\S]*?)</h1>', '<meta property="og:title" content="([^"]+)"'],
    bodyStart: 'itemprop="articleBody"',
    bodyEnd: ['id="content_end"', '<div class="post-near"', '<div class="tags"', '<footer'],
    imageAttrs: ['z-image-loader-url', 'data-xkrkllgl', 'data-src', 'data-original', 'src'],
    videoConfig: "data-config='([\\s\\S]*?)'",
    videoUrl: '"url"\\s*:\\s*"(https?:[^"]+\\.m3u8[^"]*)"'
  },
  search: {
    next: 'class="next"[\\s\\S]{0,120}?href="([^"]+)"'
  },
  routes: {
    homeway: ['https://army.rdsfxgry.cc/ybml.html'],
    canonical: ['https://mrds116.com', 'https://mrds.com'],
    suffixes: ['zolykxbts.cc', 'kkwgwamn.cc', 'sxmddjtxj.cc', 'rdsfxgry.cc', 'drdvdthsg.cc']
  }
};

/**
 * 远程解析规则：
 * - 内置 DEFAULT_PARSER_RULES 永远可用；
 * - 启动时读取本地缓存，再异步拉取仓库根 parser.json；
 * - 校验失败/网络失败时保留旧规则，保证不会因配置错误白屏。
 */
export class ParserConfig {
  private static pref: preferences.Preferences | null = null;
  private static rules: ParserRules = DEFAULT_PARSER_RULES;
  private static loaded: boolean = false;

  static async init(context: common.UIAbilityContext): Promise<void> {
    try {
      const opts: preferences.Options = { name: 'mrds_parser' };
      ParserConfig.pref = await preferences.getPreferences(context, opts);
      const raw: string = ParserConfig.pref.getSync('rules', '') as string;
      if (raw.length > 0) {
        const parsed: ParserRules | null = ParserConfig.parse(raw);
        // 内置规则版本更新时丢弃旧缓存：站点改版后新增的选择器不能被旧规则挡住。
        if (parsed !== null && parsed.version >= DEFAULT_PARSER_RULES.version) {
          ParserConfig.rules = parsed;
        }
      }
    } catch (e) {
      console.warn('ParserConfig init failed: ' + JSON.stringify(e));
    }
    ParserConfig.loaded = true;
    // 后台刷新，不阻塞首屏
    ParserConfig.refresh();
  }

  static get(): ParserRules {
    return ParserConfig.rules;
  }

  static version(): number {
    return ParserConfig.rules.version;
  }

  static updatedAt(): string {
    return ParserConfig.rules.updatedAt;
  }

  static routes(): RoutesRules {
    return ParserConfig.rules.routes;
  }

  /** 供 RouteConfig 复用的严格线路规则校验。 */
  static isValidRoutes(routes: RoutesRules): boolean {
    return ParserConfig.checkRoutes(routes);
  }

  /** 拉取远端 parser.json；返回是否成功应用新规则 */
  static async refresh(): Promise<boolean> {
    const urls: string[] = SiteConfig.parserUrls();
    for (let i = 0; i < urls.length; i++) {
      try {
        const res: Fetched = await HttpClient.fetchPageQuick(urls[i], '');
        const parsed: ParserRules | null = ParserConfig.parse(res.html);
        if (parsed === null) {
          continue;
        }
        ParserConfig.rules = parsed;
        if (ParserConfig.pref !== null) {
          await ParserConfig.pref.put('rules', res.html);
          await ParserConfig.pref.flush();
        }
        console.info('parser rules -> v' + parsed.version.toString() + ' ' + parsed.updatedAt);
        return true;
      } catch (e) {
        console.info('parser rules fetch fail ' + urls[i]);
      }
    }
    return false;
  }

  /** 严格校验：正则必须能编译、数量/长度受限 */
  static parse(raw: string): ParserRules | null {
    try {
      const obj: ParserRules = JSON.parse(raw) as ParserRules;
      if (obj === undefined || obj === null || obj.list === undefined || obj.detail === undefined ||
        obj.search === undefined) {
        return null;
      }
      if (!ParserConfig.checkList(obj.list) || !ParserConfig.checkDetail(obj.detail) ||
        !ParserConfig.checkSearch(obj.search)) {
        return null;
      }
      if (obj.routes === undefined || obj.routes === null || !ParserConfig.checkRoutes(obj.routes)) {
        obj.routes = DEFAULT_PARSER_RULES.routes;
      }
      if (obj.version === undefined || isNaN(obj.version)) {
        obj.version = 1;
      }
      if (obj.updatedAt === undefined) {
        obj.updatedAt = '';
      }
      return obj;
    } catch (e) {
      return null;
    }
  }

  private static checkList(r: ListRules): boolean {
    return ParserConfig.checkPatterns(r.title, 4) && ParserConfig.checkPatterns(r.cover, 6) &&
      ParserConfig.checkPattern(r.infoBlock) && ParserConfig.checkPattern(r.author) &&
      ParserConfig.checkPattern(r.dateMeta) && ParserConfig.checkPattern(r.dateText) &&
      ParserConfig.checkPattern(r.badge);
  }

  private static checkDetail(r: DetailRules): boolean {
    if (!ParserConfig.checkPatterns(r.title, 4) || !ParserConfig.checkPatterns(r.bodyEnd, 4) ||
      !ParserConfig.checkPatterns(r.imageAttrs, 6)) {
      return false;
    }
    for (let i = 0; i < r.imageAttrs.length; i++) {
      if (r.imageAttrs[i].length === 0 || r.imageAttrs[i].length > 40) {
        return false;
      }
    }
    return ParserConfig.checkPattern(r.bodyStart) && ParserConfig.checkPattern(r.videoConfig) &&
      ParserConfig.checkPattern(r.videoUrl);
  }

  private static checkSearch(r: SearchRules): boolean {
    return ParserConfig.checkPattern(r.next);
  }

  private static checkRoutes(r: RoutesRules): boolean {
    if (r === undefined || r === null) {
      return false;
    }
    if (!(r.homeway instanceof Array) || r.homeway.length === 0 || r.homeway.length > 3 ||
      !(r.canonical instanceof Array) || r.canonical.length === 0 || r.canonical.length > 5 ||
      !(r.suffixes instanceof Array) || r.suffixes.length === 0 || r.suffixes.length > 5) {
      return false;
    }
    for (let i = 0; i < r.homeway.length; i++) {
      if (!ParserConfig.checkHttpsUrl(r.homeway[i])) {
        return false;
      }
    }
    for (let i = 0; i < r.canonical.length; i++) {
      if (!ParserConfig.checkHttpsUrl(r.canonical[i])) {
        return false;
      }
    }
    for (let i = 0; i < r.suffixes.length; i++) {
      if (!ParserConfig.checkHostSuffix(r.suffixes[i])) {
        return false;
      }
    }
    return true;
  }

  private static checkHostSuffix(value: string): boolean {
    if (typeof value !== 'string' || value.length < 4 || value.length > 40 ||
      new RegExp('\\s').test(value) || value.indexOf('@') >= 0 || value.indexOf('/') >= 0 ||
      value.indexOf(':') >= 0) {
      return false;
    }
    return new RegExp('^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?' +
      '(?:\\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$').test(value);
  }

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

  private static checkPatterns(list: string[], max: number): boolean {
    if (list === undefined || list.length === 0 || list.length > max) {
      return false;
    }
    for (let i = 0; i < list.length; i++) {
      if (!ParserConfig.checkPattern(list[i])) {
        return false;
      }
    }
    return true;
  }

  private static checkPattern(pattern: string): boolean {
    if (typeof pattern !== 'string' || pattern.length === 0 || pattern.length > 500) {
      return false;
    }
    if (ParserConfig.hasNestedQuantifier(pattern)) {
      return false;
    }
    try {
      new RegExp(pattern);
      return true;
    } catch (e) {
      return false;
    }
  }

  /**
   * 轻量 ReDoS 启发式：检测「含无界量词的捕获/非捕获组」是否又被无界量词包裹，
   * 如 (a+)+、([a-z]+)*、((a+))+。字符类 / 转义量词不参与判断。
   */
  private static hasNestedQuantifier(pattern: string): boolean {
    const stack: boolean[] = [];
    let inClass: boolean = false;
    let i: number = 0;
    while (i < pattern.length) {
      const ch: string = pattern.charAt(i);
      if (ch === '\\') {
        i += 2;
        continue;
      }
      if (inClass) {
        if (ch === ']') {
          inClass = false;
        }
        i++;
        continue;
      }
      if (ch === '[') {
        inClass = true;
        i++;
        continue;
      }
      if (ch === '(') {
        stack.push(false);
        i++;
        continue;
      }
      if (ch === ')') {
        let innerHas: boolean = false;
        if (stack.length > 0) {
          innerHas = stack.pop() as boolean;
        }
        let outerUnbounded: boolean = false;
        let consumed: number = 0;
        const next: string = i + 1 < pattern.length ? pattern.charAt(i + 1) : '';
        if (next === '+' || next === '*') {
          outerUnbounded = true;
          consumed = 1;
        } else if (next === '{') {
          consumed = ParserConfig.unboundedBraceLength(pattern, i + 1);
          outerUnbounded = consumed > 0;
        }
        if (outerUnbounded && innerHas) {
          return true;
        }
        if (stack.length > 0 && (innerHas || outerUnbounded)) {
          stack[stack.length - 1] = true;
        }
        i += consumed > 0 ? consumed + 1 : 1;
        continue;
      }
      if (ch === '+' || ch === '*') {
        if (stack.length > 0) {
          stack[stack.length - 1] = true;
        }
        i++;
        continue;
      }
      if (ch === '{' && stack.length > 0) {
        const unbounded: number = ParserConfig.unboundedBraceLength(pattern, i);
        if (unbounded > 0) {
          stack[stack.length - 1] = true;
          i += unbounded;
          continue;
        }
      }
      i++;
    }
    return false;
  }

  /** 返回 {m,} 的长度；有限量词或普通花括号返回 0 */
  private static unboundedBraceLength(pattern: string, start: number): number {
    let i: number = start + 1;
    let firstDigits: number = 0;
    while (i < pattern.length && pattern.charAt(i) >= '0' && pattern.charAt(i) <= '9') {
      i++;
      firstDigits++;
    }
    if (firstDigits === 0 || i >= pattern.length || pattern.charAt(i) !== ',') {
      return 0;
    }
    i++;
    let secondDigits: number = 0;
    while (i < pattern.length && pattern.charAt(i) >= '0' && pattern.charAt(i) <= '9') {
      i++;
      secondDigits++;
    }
    if (secondDigits > 0 || i >= pattern.length || pattern.charAt(i) !== '}') {
      return 0;
    }
    return i - start + 1;
  }
}
