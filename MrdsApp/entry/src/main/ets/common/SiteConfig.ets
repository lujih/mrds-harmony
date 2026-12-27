/**
 * 站点与客户端常量集中配置。
 * 域名/后缀轮换时优先改这里；线上可通过「立即同步」动态获取，无需发版。
 */
export class SiteConfig {
  // ---------- 官方入口 ----------
  /** 国内访问：发布页上的地址会不定时轮换，真实值由 DomainResolver 解析。 */
  static readonly DOMESTIC_LINE: string = 'https://mrds115.com';
  /** 海外访问：几乎不变，国内访问不可达时兜底。 */
  static readonly OVERSEAS_LINE: string = 'https://mrds.com';
  static readonly OFFICIAL_LINES: string[] = [SiteConfig.DOMESTIC_LINE, SiteConfig.OVERSEAS_LINE];
  static readonly DEFAULT_BASE: string = SiteConfig.DOMESTIC_LINE;

  /** 离线视频下载暂时搁置：关闭入口与后台任务 */
  static readonly DOWNLOAD_ENABLED: boolean = true;

  // ---------- 图床 AES-128-CBC（与站点 tbxw/zzz.js 一致） ----------
  static readonly IMAGE_KEY: Uint8Array = new Uint8Array([
    0x66, 0x35, 0x64, 0x39, 0x36, 0x35, 0x64, 0x66,
    0x37, 0x35, 0x33, 0x33, 0x36, 0x32, 0x37, 0x30
  ]);
  static readonly IMAGE_IV: Uint8Array = new Uint8Array([
    0x39, 0x37, 0x62, 0x36, 0x30, 0x33, 0x39, 0x34,
    0x61, 0x62, 0x63, 0x32, 0x66, 0x62, 0x65, 0x31
  ]);

  // ---------- 应用内更新 ----------
  // 公开源码仓库：https://github.com/lujih/mrds-harmony
  // 应用内更新由 UpdateService 直接读取该仓库的 GitHub Releases 最新正式版本（tag 为 vX.Y.Z）。
  // 下方 parserUrls 仍用于可选的远程解析规则；默认关闭，不参与更新检查。
  /** 远程解析规则 parser.json 地址；手动分发时默认关闭远程刷新 */
  static parserUrls(): string[] {
    const urls: string[] = [];
    if (SiteConfig.CHANNEL_PARSER_URL.length > 0) {
      urls.push(SiteConfig.CHANNEL_PARSER_URL);
    }
    return urls;
  }

  static readonly CHANNEL_PARSER_URL: string = '';

  static readonly APP_VERSION: string = '1.8.11';
}
