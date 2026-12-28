import { PageResult, PostItem } from '../model/Models';
import { HtmlUtil } from '../common/HtmlUtil';
import { ListRules, ParserConfig } from './ParserConfig';
import { Diag } from './Diag';
import { SiteService } from './SiteService';

/** 站点列表流：首页 / 分类 / 搜索 + 列表解析 */
export class FeedService {
  static categoryName(slug: string): string {
    for (let i = 0; i < SiteService.CATEGORIES.length; i++) {
      if (SiteService.CATEGORIES[i].slug === slug) {
        return SiteService.CATEGORIES[i].name;
      }
    }
    return slug;
  }

  static async loadHome(page: number): Promise<PageResult> {
    const path: string = page <= 1 ? '/' : '/page/' + page.toString() + '/';
    return FeedService.loadPage(path, page, 'home');
  }

  static async loadCategory(slug: string, page: number): Promise<PageResult> {
    const path: string =
      page <= 1 ? '/category/' + slug + '/' : '/category/' + slug + '/' + page.toString() + '/';
    return FeedService.loadPage(path, page, 'category');
  }

  static async loadSearch(keyword: string, page: number): Promise<PageResult> {
    // 只去掉首尾空白：保留大小写与词间空格，避免改变用户搜索语义。
    const normalized: string = keyword.trim();
    const kw: string = encodeURIComponent(normalized);
    const path: string =
      page <= 1 ? '/search/' + kw + '/' : '/search/' + kw + '/' + page.toString() + '/';
    return FeedService.loadPage(path, page, 'search');
  }

  /** 统一记录取数/解析耗时；缓存命中参数为 M1 的 FeedRepository 预留，当前恒为 false。 */
  private static async loadPage(path: string, page: number, kind: string): Promise<PageResult> {
    const fetchAt: number = Date.now();
    let fetchMs: number = -1;
    let parseAt: number = 0;
    let parseMs: number = -1;
    try {
      const html: string = await SiteService.fetchHtml(path);
      fetchMs = Date.now() - fetchAt;
      parseAt = Date.now();
      const result: PageResult = FeedService.parseList(html, page, path);
      parseMs = Date.now() - parseAt;
      Diag.feedLoad(kind, page, true, fetchMs, parseMs, result.items.length, false);
      return result;
    } catch (e) {
      if (fetchMs < 0) {
        fetchMs = Date.now() - fetchAt;
      }
      if (parseAt > 0) {
        parseMs = Date.now() - parseAt;
      }
      Diag.feedLoad(kind, page, false, fetchMs, parseMs, 0, false);
      throw (e as Error);
    }
  }

  /** 读取标签原始属性值（不解码实体），供 next href 之后统一 decode */
  private static rawAttr(tag: string, name: string): string {
    const dq = new RegExp('(?:^|\\s)' + name + '\\s*=\\s*"([^"]*)"', 'i').exec(tag);
    if (dq !== null) {
      return dq[1];
    }
    const sq = new RegExp('(?:^|\\s)' + name + "\\s*=\\s*'([^']*)'", 'i').exec(tag);
    return sq !== null ? sq[1] : '';
  }

  private static hasToken(value: string, token: string): boolean {
    const parts: string[] = value.toLowerCase().split(new RegExp('\\s+'));
    for (let i = 0; i < parts.length; i++) {
      if (parts[i] === token) {
        return true;
      }
    }
    return false;
  }

  private static isNextClass(value: string): boolean {
    const parts: string[] = value.toLowerCase().split(new RegExp('\\s+'));
    for (let i = 0; i < parts.length; i++) {
      const token: string = parts[i];
      if (token === 'next' || token === 'nextpage' || token === 'next-page' ||
        token === 'page-next' || token === 'nav-next' || token === 'pagination-next' ||
        token.startsWith('next-') || token.endsWith('-next')) {
        return true;
      }
    }
    return false;
  }

  private static usableHref(href: string): boolean {
    const h: string = href.trim();
    return h.length > 0 && !h.startsWith('#') && !/^javascript:/i.test(h);
  }

  /** 优先配置规则，再用带 next 类/rel=next 的实际标签兜底 */
  private static extractNextHref(html: string, configuredPattern: string): string {
    if (configuredPattern.length > 0) {
      const configured: string = HtmlUtil.pick(html, configuredPattern).trim();
      if (FeedService.usableHref(configured)) {
        return configured;
      }
    }
    const tags: string[] = HtmlUtil.all(html, '(<(?:a|link)\\b[^>]*>)', 600);
    for (let i = 0; i < tags.length; i++) {
      const tag: string = tags[i];
      const lower: string = tag.toLowerCase();
      let matched: boolean = false;
      if (lower.startsWith('<link')) {
        matched = FeedService.hasToken(HtmlUtil.attr(tag, 'rel'), 'next');
      } else {
        matched = FeedService.isNextClass(HtmlUtil.attr(tag, 'class')) ||
          FeedService.hasToken(HtmlUtil.attr(tag, 'rel'), 'next');
      }
      if (!matched) {
        continue;
      }
      const href: string = FeedService.rawAttr(tag, 'href').trim();
      if (FeedService.usableHref(href)) {
        return href;
      }
    }
    return '';
  }

  /** 将解析出的 next href 解码、相对当前页绝对化，再转成同源 path；无有效 next 返回 '' */
  private static resolveNextPath(html: string, path: string): string {
    const configured: string = ParserConfig.get().search.next;
    const href: string = FeedService.extractNextHref(html, configured);
    if (href.length === 0) {
      return '';
    }
    const decoded: string = HtmlUtil.decode(href).trim();
    if (!FeedService.usableHref(decoded)) {
      return '';
    }
    const base: string = SiteService.resolvedBase();
    const pageUrl: string = HtmlUtil.abs(base, path);
    const absolute: string = HtmlUtil.abs(pageUrl, decoded);
    if (!/^https?:\/\//i.test(absolute) || absolute.indexOf('://') < 0) {
      return '';
    }
    return SiteService.toPath(absolute);
  }

  private static parseList(html: string, page: number, path: string): PageResult {
    const base: string = SiteService.resolvedBase();
    const listRules: ListRules = ParserConfig.get().list;
    const items: PostItem[] = [];
    const seen: string[] = [];
    const arts: string[] = HtmlUtil.blocks(html, 'article');
    for (let i = 0; i < arts.length; i++) {
      const art: string = arts[i];
      if (art.indexOf('ad-item') >= 0) {
        continue;
      }
      const link: string = HtmlUtil.pick(art, '<meta itemprop="url mainEntityOfPage" content="([^"]+)"');
      if (link.length === 0) {
        continue;
      }
      const url: string = HtmlUtil.abs(base, link);
      const id: string = HtmlUtil.pick(url, '/archives/(\\d+)');
      if (id.length === 0 || seen.indexOf(id) >= 0) {
        continue;
      }
      seen.push(id);

      let titleHtml: string = '';
      for (let ti = 0; ti < listRules.title.length && titleHtml.length === 0; ti++) {
        titleHtml = HtmlUtil.pick(art, listRules.title[ti]);
      }
      const cut: number = titleHtml.indexOf('<div class="wrap"');
      if (cut >= 0) {
        titleHtml = titleHtml.substring(0, cut);
      }
      let title: string = HtmlUtil.strip(titleHtml);
      if (title.length === 0) {
        const imgTag: string = HtmlUtil.pick(art, '(<img[^>]*>)');
        if (imgTag.length > 0) {
          title = HtmlUtil.attr(imgTag, 'alt').trim();
        }
      }

      let cover: string = '';
      for (let ci = 0; ci < listRules.cover.length && cover.length === 0; ci++) {
        cover = HtmlUtil.pick(art, listRules.cover[ci]);
      }

      const info: string = HtmlUtil.pick(art, listRules.infoBlock);
      const author: string = HtmlUtil
        .pick(info, listRules.author)
        .replace(new RegExp('•', 'g'), '')
        .trim();
      let dateIso: string = HtmlUtil.pick(art, listRules.dateMeta);
      if (dateIso.length === 0) {
        dateIso = HtmlUtil.pick(art, 'itemprop="dateModified" content="([^"]+)"');
      }
      let dateText: string = HtmlUtil
        .pick(info, listRules.dateText)
        .replace(new RegExp('•', 'g'), '')
        .trim();
      if (dateText.length === 0 && dateIso.length >= 10) {
        dateText = dateIso.substring(0, 10);
      }
      const cats: string[] = HtmlUtil.all(info, '<span>([^<]+)</span>', 8);
      let categories: string = '';
      for (let ci = 0; ci < cats.length; ci++) {
        const cat: string = cats[ci].trim();
        if (cat.length > 0 && categories.indexOf(cat) < 0) {
          categories = categories.length > 0 ? categories + ' / ' + cat : cat;
        }
      }
      const badge: string = HtmlUtil.pick(art, listRules.badge).trim();

      // 旧模板 / 锁定内容可能无标题与时间；只要还有封面就保留，避免静默丢卡
      if (title.length === 0 && dateIso.length === 0 && cover.length === 0) {
        continue;
      }

      if (title.length === 0) {
        title = art.indexOf('dplayer') >= 0 || art.indexOf('video') >= 0 ? '视频内容' : '图集内容';
      }
      const item: PostItem = {
        id: id,
        url: url,
        title: title,
        cover: HtmlUtil.abs(base, cover),
        author: author.length > 0 ? author : '每日大赛',
        dateText: dateText,
        dateIso: dateIso,
        categories: categories,
        badge: badge
      };
      items.push(item);
      if (items.length >= 60) {
        break;
      }
    }
    if (items.length === 0) {
      Diag.parseEmptyPage(path);
    }
    const nextPath: string = FeedService.resolveNextPath(html, path);
    const hasMore: boolean = nextPath.length > 0;
    const result: PageResult = { items: items, page: page, hasMore: hasMore };
    return result;
  }

  // ---------------- 详情 ----------------

}
