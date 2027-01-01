import { Fetched, HttpClient, HttpAbortedError } from '../net/HttpClient';
import { DomainResolver } from './DomainResolver';
import { DetailRules, ParserConfig } from './ParserConfig';
import { HtmlUtil } from '../common/HtmlUtil';
import { CategoryInfo, ContentBlock, ContentSegment, PostDetail } from '../model/Models';
import { Store } from './Store';
import { Fmt } from '../common/Theme';


class BlockRef {
  index: number = 0;
  kind: string = 'text';
  text: string = '';
  src: string = '';
  html: string = '';

  constructor(index: number, kind: string, text: string, src: string) {
    this.index = index;
    this.kind = kind;
    this.text = text;
    this.src = src;
  }
}

/**
 * 站点服务：把服务端渲染的 HTML 页面解析为原生列表 / 详情模型。
 * 列表页：article.post-card-container（广告 article.ad-item 直接跳过）
 * 详情页：div[itemprop=articleBody] + div.dplayer[data-config] 里的 HLS 地址
 */
export class SiteService {
  static readonly CATEGORIES: CategoryInfo[] = [
    { slug: 'mrds', name: '每日大赛', accent: '#E4442E' },
    { slug: 'ztds', name: '主题大赛', accent: '#7C4DFF' },
    { slug: 'rstt', name: '热搜吃瓜', accent: '#FF6B3D' },
    { slug: 'xazd', name: '校园学生', accent: '#2D9CFF' },
    { slug: 'blyp', name: '必撸大赛', accent: '#E4442E' },
    { slug: 'fctg', name: '反差泄密', accent: '#B44DFF' },
    { slug: 'mhds', name: '网红黑料', accent: '#FF4D8D' },
    { slug: 'lqdp', name: '猎奇重口', accent: '#8C1F3F' },
    { slug: 'jdsj', name: 'AV看片', accent: '#FF2E63' },
    { slug: 'mxwh', name: '明星大赛', accent: '#F2B01E' },
    { slug: 'smdh', name: '动漫之家', accent: '#00C2A8' },
    { slug: 'dypd', name: '影视国漫', accent: '#3D7DFF' },
    { slug: 'mtds', name: 'COS写真', accent: '#FF7AB6' },
    { slug: 'ysds', name: '声控ASMR', accent: '#6C5CE7' },
    { slug: 'czds', name: '寸止挑战', accent: '#E056FD' },
    { slug: 'hjds', name: '混剪PMV', accent: '#FF9F43' },
    { slug: 'tgds', name: '原创投稿', accent: '#3DDC84' },
    { slug: 'omjp', name: '欧美精品', accent: '#00B8D9' },
    { slug: 'qwcs', name: '全网参赛', accent: '#FFC048' },
    { slug: 'aijc', name: 'AI剧场', accent: '#A55EEA' }
  ];

  static readonly HOT_WORDS: string[] = [
    '吃瓜', '网红', '校园', '反差', '黑料', 'ASMR', 'cos', '原创', 'AI剧场', 'PMV'
  ];

  /** 兼容旧调用：强制刷新 3 条线路 */
  static async fetchRouteLines(ignoreCustom: boolean = false): Promise<string[]> {
    return DomainResolver.routes(true, ignoreCustom);
  }

  static base(): string {
    return Store.baseUrl();
  }

  /** 本次会话解析出的真实站点 origin（域名轮换后可能变化） */
  private static activeBase: string = '';
  /** 会话代次：切换线路后，旧请求的完成回调不得再把 activeBase 钉回旧 origin。 */
  private static session: number = 0;
  private static sessionGuard: () => boolean = (): boolean => true;

  static setSessionGuard(guard: () => boolean): void {
    SiteService.sessionGuard = guard;
  }

  private static guardOf(isActive?: () => boolean): () => boolean {
    if (isActive === undefined) {
      return SiteService.sessionGuard;
    }
    return (): boolean => isActive() && SiteService.sessionGuard();
  }

  /** 切换线路/手动同步后清空会话内的 activeBase 与线路缓存 */
  static resetActive(): void {
    SiteService.session++;
    SiteService.activeBase = '';
  }

  /** 清空 activeBase 并丢弃线路解析缓存（重解析/清除缓存时使用） */
  static resetSession(): void {
    SiteService.resetActive();
    DomainResolver.invalidate();
  }

  static activeBaseUrl(): string {
    return SiteService.activeBase;
  }

  static resolvedBase(): string {
    return SiteService.activeBase.length > 0 ? SiteService.activeBase : Store.baseUrl();
  }

  /**
   * 统一入口：依次尝试 activeBase / 用户配置 / 官方线路，
   * 由 HttpClient 处理 3xx 与「加载中」网关页，成功后锁定真实 origin。
   */
  private static async request(path: string, requireContent: boolean = true,
    allowCacheFallback: boolean = true, retried: boolean = false,
    isActive?: () => boolean): Promise<string> {
    const guard: () => boolean = SiteService.guardOf(isActive);
    if (!guard()) {
      throw new HttpAbortedError();
    }
    const session: number = SiteService.session;
    const seeds: string[] = [];
    const rawCustom: string = Store.customLine();
    const customOrigin: string = rawCustom.length > 0 ? HttpClient.originOf(rawCustom) : '';
    const custom: string = customOrigin.length > 0 ? customOrigin : rawCustom;
    // 重试轮不再优先不可用的自定义线路
    if (custom.length > 0 && !retried) {
      seeds.push(custom);
    }
    if (SiteService.activeBase.length > 0) {
      seeds.push(SiteService.activeBase);
    }
    // 首屏不等待线路解析：先用缓存/自定义/内置线路请求，解析在后台并行
    const routes: string[] = DomainResolver.readyRoutes();
    DomainResolver.warm();
    for (let i = 0; i < routes.length; i++) {
      seeds.push(routes[i]);
    }
    seeds.push(Store.baseUrl());
    for (let i = 0; i < Store.OFFICIAL_LINES.length; i++) {
      seeds.push(Store.OFFICIAL_LINES[i]);
    }
    const t0: number = Date.now();
    const tried: string[] = [];
    let last: string = '线路不可用';
    let attempts: number = 0;
    for (let i = 0; i < seeds.length; i++) {
      if (!guard()) {
        throw new HttpAbortedError();
      }
      const seed: string = seeds[i];
      if (tried.indexOf(seed) >= 0) {
        continue;
      }
      tried.push(seed);
      attempts++;
      if (attempts > 10) {
        break;
      }
      const isCustomSeed: boolean = custom.length > 0 && seed === custom;
      try {
        const ttl: number = path.startsWith('/archives/') ? 15 * 60 * 1000 : 5 * 60 * 1000;
        // 详情页内嵌带时效签名的视频地址，绝不能复用旧 HTML：缓存命中会让下载拿到过期 m3u8。
        const r: Fetched = path.startsWith('/archives/') ?
          await HttpClient.fetchPage(seed + path, seed + '/', {}, guard) :
          await HttpClient.getPageCached(seed + path, seed + '/', path, ttl,
            (html: string) => !requireContent || DomainResolver.isContent(html), allowCacheFallback,
            retried ? 0 : 4000, guard);
        if (!guard()) {
          throw new HttpAbortedError();
        }
        if (requireContent && !SiteService.looksLikeContent(r.html)) {
          last = '非内容页';
          continue;
        }
        let origin: string = '';
        if (isCustomSeed) {
          // 自定义线路成功时固定记回它本身：canonical/og:url、跨域名缓存里的旧 url 不能把当前线路改回官方。
          origin = custom;
        } else {
          origin = HttpClient.declaredOrigin(r.html);
          if (origin.length === 0) {
            origin = HttpClient.originOf(r.url);
          }
          // 走官方入口成功时记住入口本身：国内访问的落地域会轮换，钉住随机内容域反而更脆。
          const official: string = DomainResolver.lineOf(seed);
          if (official.length > 0) {
            origin = official;
          }
        }
        if (origin.length > 0) {
          if (!guard()) {
            throw new HttpAbortedError();
          }
          if (session === SiteService.session && origin !== SiteService.activeBase) {
            SiteService.activeBase = origin;
            console.info('active base -> ' + origin);
          }
          DomainResolver.reportSuccess();
        }
        if (path === '/') {
          console.info('first screen ok in ' + (Date.now() - t0).toString() + 'ms');
        }
        return r.html;
      } catch (e) {
        if ((e as Error).name === 'HttpAbortedError' || !guard()) {
          throw new HttpAbortedError();
        }
        last = (e as Error).message;
        if (seed === SiteService.activeBase) {
          // 当前 base 已失效：清掉，后续请求不再先等它超时
          SiteService.activeBase = '';
        }
        DomainResolver.reportFailure(seed);
      }
    }
    if (!retried) {
      if (!guard()) {
        throw new HttpAbortedError();
      }
      // 首轮失败：等待后台解析结果，再重试一次
      const r0: number = Date.now();
      const resolved: string[] = await DomainResolver.routes(false, false, guard);
      if (!guard()) {
        throw new HttpAbortedError();
      }
      if (path === '/') {
        console.info('first screen resolve wait ' + (Date.now() - r0).toString() + 'ms');
      }
      if (resolved.length > 0) {
        return SiteService.request(path, requireContent, allowCacheFallback, true, guard);
      }
    }
    throw new Error(last);
  }

  /** 判定是否为站点真实内容页（列表或详情），用于剔除网关页 / SEO doorway */
  private static looksLikeContent(html: string): boolean {
    return DomainResolver.isContent(html);
  }

  /** 从详情绝对地址中取出 path，便于换域名后复用 */
  private static pathOf(url: string): string {
    const scheme: number = url.indexOf('://');
    if (scheme < 0) {
      return url.startsWith('/') ? url : '/' + url;
    }
    const slash: number = url.indexOf('/', scheme + 3);
    return slash < 0 ? '/' : url.substring(slash);
  }

  /**
   * 同步最新地址：内容域名是通配子域，按「单词 × 后缀」并发生成候选，
   * 逐个验证是否为真实内容页，返回可用 origin 列表。
   */
  static async discoverLatest(): Promise<string[]> {
    const guard: () => boolean = SiteService.guardOf();
    const candidates: string[] = [];
    for (let i = 0; i < Store.OFFICIAL_LINES.length; i++) {
      candidates.push(Store.OFFICIAL_LINES[i]);
    }
    const tasks: Promise<string>[] = [];
    for (let i = 0; i < candidates.length && i < 12; i++) {
      tasks.push(DomainResolver.probeContent(candidates[i], false, guard));
    }
    const results: string[] = await Promise.all(tasks);
    const working: string[] = [];
    for (let i = 0; i < results.length; i++) {
      const origin: string = results[i];
      if (origin.length > 0 && working.indexOf(origin) < 0) {
        working.push(origin);
      }
    }
    return working;
  }

  /** 解析详情页全部 dplayer data-config（可能 1–2 段视频） */
  private static videoUrlsOf(html: string): string[] {
    const out: string[] = [];
    const configs: string[] = HtmlUtil.all(html, "data-config='([\\s\\S]*?)'", 4);
    for (let i = 0; i < configs.length; i++) {
      const cfg: string = configs[i];
      let url: string = '';
      try {
        const parsed: DplayerConfig = JSON.parse(cfg) as DplayerConfig;
        if (parsed.video !== undefined && parsed.video.url !== undefined) {
          url = parsed.video.url;
        }
      } catch (e) {
        url = '';
      }
      if (url.length === 0) {
        url = HtmlUtil.pick(cfg, '"url"\\s*:\\s*"(https?:[^"]+\\.m3u8[^"]*)"');
      }
      url = url.replace(new RegExp('\\\\/', 'g'), '/');
      if (url.length > 0 && out.indexOf(url) < 0) {
        out.push(url);
      }
    }
    return out;
  }

  // ---------------- 详情 ----------------

  /**
   * 短视频流专用：只解析详情页 dplayer 中的视频地址，不构建正文块。
   * 详情页必须实时请求（视频地址带时效签名），复用旧 HTML 会导致起播失败。
   */
  static async loadVideoUrls(url: string): Promise<string[]> {
    const html: string = await SiteService.request(SiteService.pathOf(url), true, false);
    return SiteService.videoUrlsOf(html);
  }

  static async loadDetail(url: string): Promise<PostDetail> {
    const detailRules: DetailRules = ParserConfig.get().detail;
    // 详情禁用 24h HTML 缓存回退：失败时交给 OfflineService 的本地图文
    const html: string = await SiteService.request(SiteService.pathOf(url), true, false);
    const base: string = SiteService.resolvedBase();

    let title: string = '';
    for (let ti = 0; ti < detailRules.title.length && title.length === 0; ti++) {
      title = HtmlUtil.strip(HtmlUtil.pick(html, detailRules.title[ti]));
    }

    const author: string = HtmlUtil
      .pick(html, '"author"[\\s\\S]{0,120}?"name"\\s*:\\s*"([^"]+)"')
      .trim();
    const dateIso: string = HtmlUtil.pick(html, '"datePublished"\\s*:\\s*"([^"]+)"');
    const durationRaw: string = HtmlUtil.pick(html, '"duration"\\s*:\\s*"(PT[^"]+)"');
    const section: string = HtmlUtil.pick(html, '"articleSection"\\s*:\\s*"([^"]+)"');
    const ogCover: string = HtmlUtil.pick(html, '<meta property="og:image" content="([^"]+)"');
    let cover: string = '';

    // 视频：div.dplayer 的 data-config 内 video.url（HLS，AES-128）
    const videoUrls: string[] = SiteService.videoUrlsOf(html);
    const videoUrl: string = videoUrls.length > 0 ? videoUrls[0] : '';

    // 正文：articleBody 子树，截止到标签栏 / 相关推荐
    let body: string = '';
    for (let bi = 0; bi < detailRules.bodyEnd.length && body.length === 0; bi++) {
      body = HtmlUtil.sliceFrom(html, detailRules.bodyStart, detailRules.bodyEnd[bi]);
    }
    if (body.length === 0) {
      body = HtmlUtil.sliceFrom(html, 'class="post-content"', '<footer');
    }
    let clean: string = body
      .replace(new RegExp('<script[\\s\\S]*?</script>', 'gi'), '')
      .replace(new RegExp('<style[\\s\\S]*?</style>', 'gi'), '')
      .replace(new RegExp('<blockquote class="article-address"[\\s\\S]*?</blockquote>', 'g'), '')
      .replace(new RegExp('<div class="article-ads-btn"[\\s\\S]*?</div>', 'g'), '')
      .replace(new RegExp('<div class="article-download"[\\s\\S]*?</div>', 'g'), '')
      .replace(new RegExp('<video[\\s\\S]*?</video>', 'gi'), '')
      .replace(new RegExp('<iframe[\\s\\S]*?</iframe>', 'gi'), '');
    const tabsAt: number = clean.indexOf('<div class="content-tabs"');
    if (tabsAt > 0) {
      clean = clean.substring(0, tabsAt);
    }

    // 图片与段落按出现顺序合并
    const refs: BlockRef[] = [];
    const imgReg = new RegExp('<img[^>]*>', 'gi');
    let im = imgReg.exec(clean);
    while (im !== null) {
      const tag: string = im[0];
      let src: string = '';
      for (let ai = 0; ai < detailRules.imageAttrs.length && src.length === 0; ai++) {
        src = HtmlUtil.attr(tag, detailRules.imageAttrs[ai]);
      }
      // 跳过主题占位图与顶部广告位（广告图也带懒加载地址，但标了 no-zoom / article-top-banner）
      if (src.length > 0 && src.indexOf('/usr/plugins/') < 0 && src.indexOf('zw.png') < 0 &&
        tag.indexOf('no-zoom') < 0 && tag.indexOf('article-top-banner') < 0) {
        refs.push(new BlockRef(im.index, 'image', '', HtmlUtil.abs(base, src)));
      }
      im = imgReg.exec(clean);
    }
    const pReg = new RegExp('<p[^>]*>([\\s\\S]*?)</p>', 'g');
    let pm = pReg.exec(clean);
    while (pm !== null) {
      const text: string = HtmlUtil.strip(pm[1]);
      if (!SiteService.isNoise(text)) {
        const ref: BlockRef = new BlockRef(pm.index, 'text', text, '');
        ref.html = pm[1];
        refs.push(ref);
      }
      pm = pReg.exec(clean);
    }
    refs.sort((a: BlockRef, b: BlockRef) => a.index - b.index);

    const blocks: ContentBlock[] = [];
    let imageCount: number = 0;
    for (let i = 0; i < refs.length; i++) {
      const r: BlockRef = refs[i];
      if (r.kind === 'image') {
        blocks.push({ kind: 'image', text: '', src: r.src });
        imageCount++;
        if (cover.length === 0) {
          cover = r.src;
        }
      } else {
        blocks.push({ kind: 'text', text: r.text, src: '', segments: SiteService.segmentsOf(r.html, base) });
      }
      if (blocks.length >= 120) {
        break;
      }
    }
    if (cover.length === 0 && ogCover.length > 0 && ogCover.indexOf('social.jpg') < 0) {
      cover = ogCover;
    }

    let tagBlock: string = HtmlUtil.pick(html, 'id="article-tags"[^>]*>([\\s\\S]*?)</nav>');
    if (tagBlock.length === 0) {
      // 旧模板兜底：tests/fixtures/detail.html 仍是 class="keywords"。
      tagBlock = HtmlUtil.pick(html, 'class="keywords[^"]*"[^>]*>([\\s\\S]*?)</div>');
    }
    const tags: string[] = [];
    const rawTags: string[] = HtmlUtil.all(tagBlock, '<a[^>]*>([^<]+)</a>', 20);
    for (let i = 0; i < rawTags.length; i++) {
      const t: string = HtmlUtil.strip(rawTags[i]);
      if (t.length > 0) {
        tags.push(t);
      }
    }

    const detail: PostDetail = {
      id: HtmlUtil.pick(url, '/archives/(\\d+)'),
      url: url,
      title: title.length > 0 ? title : '详情',
      author: author.length > 0 ? author : '每日大赛',
      dateText: dateIso.length > 10 ? dateIso.substring(0, 10) : '',
      duration: Fmt.duration(durationRaw),
      section: section,
      tags: tags,
      videoUrl: videoUrl,
      videoUrls: videoUrls,
      cover: HtmlUtil.abs(base, cover),
      blocks: blocks,
      imageCount: imageCount
    };
    return detail;
  }

  /** 段落片段转纯文本：保留段内空白（分段拼接时链接前后的空格不丢），再由渲染端折叠。 */
  private static plainOf(fragment: string): string {
    const noTags: string = fragment.replace(new RegExp('<[^>]+>', 'g'), ' ');
    return HtmlUtil.decode(noTags).replace(new RegExp('\\s+', 'g'), ' ');
  }

  /** 把段落 HTML 拆成「文本 / 链接」分段；只认 <a href>，其余标签一律当纯文本。 */
  private static segmentsOf(html: string, base: string): ContentSegment[] {
    const out: ContentSegment[] = [];
    // 绝大多数段落没有链接：先做一次廉价判断，避免重复 strip 整段文本。
    if (html.length === 0 || (html.indexOf('<a') < 0 && html.indexOf('<A') < 0)) {
      return out;
    }
    const re = new RegExp('<a\\b[^>]*href\\s*=\\s*"([^"]*)"[^>]*>([\\s\\S]*?)</a>', 'gi');
    let last: number = 0;
    let m = re.exec(html);
    while (m !== null) {
      const before: string = SiteService.plainOf(html.substring(last, m.index));
      if (before.length > 0) {
        out.push({ text: before, href: '' });
      }
      const label: string = SiteService.plainOf(m[2]);
      if (label.length > 0) {
        out.push({ text: label, href: HtmlUtil.abs(base, m[1]) });
      }
      last = re.lastIndex;
      m = re.exec(html);
    }
    const tail: string = SiteService.plainOf(html.substring(last));
    if (tail.length > 0) {
      out.push({ text: tail, href: '' });
    }
    if (out.length > 0) {
      out[0].text = out[0].text.replace(new RegExp('^\\s+'), '');
      const end: ContentSegment = out[out.length - 1];
      end.text = end.text.replace(new RegExp('\\s+$'), '');
    }
    const clean: ContentSegment[] = [];
    for (let i = 0; i < out.length; i++) {
      if (out[i].text.length > 0) {
        clean.push(out[i]);
      }
    }
    return clean;
  }

  private static isNoise(text: string): boolean {
    if (text.length < 8) {
      return true;
    }
    if (text.startsWith('关键词') || text.startsWith('QQ群') || text.startsWith('群号') ||
      text.indexOf('扫码') >= 0 || text.indexOf('点击加入') >= 0 ||
      text.indexOf('商务合作') >= 0 || text.indexOf('防失联') >= 0) {
      return true;
    }
    const noise: string[] = [
      '最新地址',
      '永久地址',
      '推荐浏览器',
      '邮箱自动回复',
      '谨防假冒',
      '下载每日大赛',
      '复制最新网址',
      '在线约炮',
      '同城约炮',
      '杏吧直播',
      '免费看黄片',
      '官方网址',
      '重磅热瓜',
      '温馨提示'
    ];
    for (let i = 0; i < noise.length; i++) {
      if (text.indexOf(noise[i]) >= 0) {
        return true;
      }
    }
    if (text.startsWith('http') && text.indexOf(' ') < 0) {
      return true;
    }
    return false;
  }
  /** 供 FeedService 复用的 HTML 请求 */
  static async fetchHtml(path: string, requireContent: boolean = true): Promise<string> {
    return SiteService.request(path, requireContent);
  }

  /** 相对/绝对链接统一成 path */
  static toPath(url: string): string {
    return SiteService.pathOf(url);
  }

  /** 供评论等服务复用的纯文本请求 */
  static async fetchText(path: string): Promise<string> {
    return SiteService.request(path, false);
  }
}

interface DplayerVideo {
  url?: string;
}

interface DplayerConfig {
  video?: DplayerVideo;
}
