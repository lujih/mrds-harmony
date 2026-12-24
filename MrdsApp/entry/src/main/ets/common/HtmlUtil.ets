/**
 * 轻量 HTML 工具：站点为服务端渲染页面，客户端用正则 + 状态机抽取结构化数据。
 * 只依赖 ArkTS 内置 RegExp，无第三方解析库。
 */
export class HtmlUtil {
  private static readonly SCRIPT: string = '<script[\\s\\S]*?</script>';
  private static readonly STYLE: string = '<style[\\s\\S]*?</style>';
  private static readonly TAG: string = '<[^>]+>';
  private static readonly WS: string = '\\s+';
  private static readonly MAX_CODE_POINT: number = 0x10FFFF;

  /** 解码常见实体与数字实体 */
  static decode(input: string): string {
    let out: string = input
      .replace(new RegExp('&nbsp;', 'g'), ' ')
      .replace(new RegExp('&quot;', 'g'), '"')
      .replace(new RegExp('&#39;', 'g'), "'")
      .replace(new RegExp('&apos;', 'g'), "'")
      .replace(new RegExp('&lt;', 'g'), '<')
      .replace(new RegExp('&gt;', 'g'), '>')
      .replace(new RegExp('&mdash;', 'g'), '—')
      .replace(new RegExp('&hellip;', 'g'), '…')
      .replace(new RegExp('&amp;', 'g'), '&');

    // 数字实体一次扫描：支持十进制与 &#x..; / &#X..; 十六进制，坏值保留原文。
    let decoded: string = '';
    let i: number = 0;
    while (i < out.length) {
      const start: number = out.indexOf('&#', i);
      if (start < 0) {
        decoded += out.substring(i);
        break;
      }
      decoded += out.substring(i, start);
      const semi: number = out.indexOf(';', start + 2);
      if (semi > start + 2 && semi - start <= 12) {
        const body: string = out.substring(start + 2, semi);
        let code: number = -1;
        if (new RegExp('^[xX][0-9a-fA-F]{1,8}$').test(body)) {
          code = parseInt(body.substring(1), 16);
        } else if (new RegExp('^[0-9]{1,8}$').test(body)) {
          code = parseInt(body, 10);
        }
        const valid: boolean = code > 0 && code <= HtmlUtil.MAX_CODE_POINT &&
          !(code >= 0xD800 && code <= 0xDFFF);
        if (valid) {
          decoded += String.fromCodePoint(code);
          i = semi + 1;
          continue;
        }
      }
      decoded += '&';
      i = start + 1;
    }
    return decoded;
  }

  /** 去标签取纯文本（含脚本/样式清理、空白折叠） */
  static strip(input: string): string {
    // 绝大多数评论是纯文本：没有标签和实体时只做一次空白折叠，跳过 8 次正则替换与解码。
    if (input.indexOf('<') < 0 && input.indexOf('&') < 0) {
      return input.replace(new RegExp(HtmlUtil.WS, 'g'), ' ').trim();
    }
    const noScript: string = input
      .replace(new RegExp(HtmlUtil.SCRIPT, 'gi'), ' ')
      .replace(new RegExp(HtmlUtil.STYLE, 'gi'), ' ')
      .replace(new RegExp('<!--[\\s\\S]*?-->', 'g'), ' ');
    const plain: string = noScript
      .replace(new RegExp('<br\\s*/?>', 'gi'), ' ')
      .replace(new RegExp('</p>', 'gi'), ' ')
      .replace(new RegExp(HtmlUtil.TAG, 'g'), ' ');
    return HtmlUtil.decode(plain).replace(new RegExp(HtmlUtil.WS, 'g'), ' ').trim();
  }

  /** 取标签属性值，支持双/单引号 */
  static attr(tag: string, name: string): string {
    // 左边界避免 src 命中 data-src、alt 命中 data-alt；属性名大小写不敏感。
    const safe: string = HtmlUtil.escapeRegExp(name);
    const dq = new RegExp('(?:^|\\s)' + safe + '\\s*=\\s*"([^"]*)"', 'i').exec(tag);
    if (dq !== null) {
      return HtmlUtil.decode(dq[1]);
    }
    const sq = new RegExp('(?:^|\\s)' + safe + "\\s*=\\s*'([^']*)'", 'i').exec(tag);
    if (sq !== null) {
      return HtmlUtil.decode(sq[1]);
    }
    return '';
  }

  private static escapeRegExp(input: string): string {
    const special: string = '.*+?^${}()|[]\\';
    let out: string = '';
    for (let i = 0; i < input.length; i++) {
      const ch: string = input.charAt(i);
      if (special.indexOf(ch) >= 0) {
        out += '\\';
      }
      out += ch;
    }
    return out;
  }

  /** 第一个匹配的分组内容，失败返回 '' */
  static pick(input: string, pattern: string): string {
    const m = new RegExp(pattern).exec(input);
    if (m !== null && m.length > 1) {
      return m[1];
    }
    return '';
  }

  /** 全部匹配的分组内容 */
  static all(input: string, pattern: string, limit: number = 200): string[] {
    const out: string[] = [];
    const reg = new RegExp(pattern, 'g');
    let m = reg.exec(input);
    while (m !== null && out.length < limit) {
      out.push(m.length > 1 ? m[1] : m[0]);
      if (m.index === reg.lastIndex) {
        reg.lastIndex = reg.lastIndex + 1;
      }
      m = reg.exec(input);
    }
    return out;
  }

  /** 按标签整体切块：<article ...>...</article> */
  static blocks(input: string, tag: string): string[] {
    return HtmlUtil.all(input, '<' + tag + '\\b[\\s\\S]*?</' + tag + '>', 400);
  }

  /** 从 from 开始的第 n 个分隔符位置，用于截取子树 */
  static sliceFrom(input: string, startPattern: string, endPattern: string): string {
    const startReg = new RegExp(startPattern).exec(input);
    if (startReg === null) {
      return '';
    }
    const from: number = startReg.index;
    const rest: string = input.substring(from);
    const endReg = new RegExp(endPattern).exec(rest);
    if (endReg === null || endReg.index <= 0) {
      return rest;
    }
    return rest.substring(0, endReg.index);
  }

  /** 绝对化 URL，处理 //、/、./、../、?query、#fragment 与空值（不引入外部库） */
  static abs(base: string, url: string): string {
    const u: string = (url ?? '').trim();
    if (u.length === 0) {
      return '';
    }
    if (new RegExp('^[A-Za-z][A-Za-z0-9+.-]*:').test(u)) {
      return u;
    }
    if (u.startsWith('//')) {
      const schemeMatch = new RegExp('^([A-Za-z][A-Za-z0-9+.-]*):').exec(base);
      const scheme: string = schemeMatch !== null && schemeMatch[1].toLowerCase() === 'http' ? 'http' : 'https';
      return scheme + ':' + u;
    }
    const cleanBase: string = (base ?? '').trim();
    const schemeAt: number = cleanBase.indexOf('://');
    if (schemeAt < 0) {
      return u;
    }
    const hashAt: number = cleanBase.indexOf('#');
    const baseNoHash: string = hashAt >= 0 ? cleanBase.substring(0, hashAt) : cleanBase;
    const queryAt: number = baseNoHash.indexOf('?');
    const baseNoQuery: string = queryAt >= 0 ? baseNoHash.substring(0, queryAt) : baseNoHash;
    const authStart: number = schemeAt + 3;
    const slashAt: number = baseNoQuery.indexOf('/', authStart);
    const origin: string = slashAt >= 0 ? baseNoQuery.substring(0, slashAt) : baseNoQuery;
    let basePath: string = slashAt >= 0 ? baseNoQuery.substring(slashAt) : '/';
    if (basePath.length === 0) {
      basePath = '/';
    }
    if (u.startsWith('#')) {
      const baseSuffix: string = queryAt >= 0 ? baseNoHash.substring(queryAt) : '';
      return origin + basePath + baseSuffix + u;
    }
    let pathPart: string = u;
    let suffix: string = '';
    const suffixAtQ: number = u.indexOf('?');
    const suffixAtH: number = u.indexOf('#');
    let suffixAt: number = -1;
    if (suffixAtQ >= 0 && suffixAtH >= 0) {
      suffixAt = Math.min(suffixAtQ, suffixAtH);
    } else if (suffixAtQ >= 0) {
      suffixAt = suffixAtQ;
    } else if (suffixAtH >= 0) {
      suffixAt = suffixAtH;
    }
    if (suffixAt >= 0) {
      pathPart = u.substring(0, suffixAt);
      suffix = u.substring(suffixAt);
    }
    if (pathPart.length === 0) {
      return origin + basePath + suffix;
    }
    let merged: string = '';
    if (pathPart.startsWith('/')) {
      merged = pathPart;
    } else {
      const dirEnd: number = basePath.lastIndexOf('/');
      const dir: string = basePath.substring(0, dirEnd + 1);
      merged = dir + pathPart;
    }
    return origin + HtmlUtil.normalizePath(merged) + suffix;
  }

  private static normalizePath(path: string): string {
    const trailing: boolean = path.endsWith('/') || path.endsWith('/.') ||
      path.endsWith('/..') || path === '.' || path === '..';
    const segments: string[] = path.split('/');
    const stack: string[] = [];
    for (let i = 0; i < segments.length; i++) {
      const seg: string = segments[i];
      if (seg.length === 0 || seg === '.') {
        continue;
      }
      if (seg === '..') {
        if (stack.length > 0) {
          stack.pop();
        }
        continue;
      }
      stack.push(seg);
    }
    let result: string = '/' + stack.join('/');
    if (trailing && result !== '/') {
      result += '/';
    }
    return result;
  }
}
