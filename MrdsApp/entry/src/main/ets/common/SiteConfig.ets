/**
 * 站点与客户端常量集中配置。
 * 域名/后缀轮换时优先改这里；线上可通过「立即同步」动态获取，无需发版。
 */
export class SiteConfig {
  // ---------- 官方入口 ----------
  static readonly DEFAULT_BASE: string = 'https://www.mrds66.com';

  /** 离线视频下载暂时搁置：关闭入口与后台任务 */
  static readonly DOWNLOAD_ENABLED: boolean = false;
  static readonly MIRRORS: string[] = [
    'https://www.mrds66.com',
    'https://mrds.com',
    'https://anxiety.ulnvathjr.cc',
    'https://mrdsy9.com',
    'https://mrdsv5.com',
    'https://mrdsv6.com',
    'https://mrdsv7.com',
    'https://mrdsv4.com',
    'https://mrdst1.com'
  ];

  /** 解析用种子：canonical 优先，网关兜底 */
  static readonly SEEDS: string[] = [
    'https://www.mrds66.com',
    'https://mrds.com',
    'https://anxiety.ulnvathjr.cc',
    'https://mrdsy9.com',
    'https://mrdsv5.com',
    'https://mrdsv6.com',
    'https://mrdsv7.com',
    'https://mrdsv4.com',
    'https://mrdst1.com'
  ];

  /** 真正的 JS 跳转网关（canonical 不在此列） */
  static readonly GATEWAYS: string[] = [
    'https://mrdsy9.com',
    'https://mrdsv5.com',
    'https://mrdsv6.com',
    'https://mrdsv7.com',
    'https://mrdsv4.com',
    'https://mrdst1.com'
  ];

  /** 通配子域的单词表（3 条线路中转页使用随机单词 + 固定后缀） */
  static readonly DOMAIN_WORDS: string[] = [
    'actual', 'adviser', 'bear', 'angry', 'alone', 'area',
    'cap', 'below', 'big', 'cat', 'beyond', 'aide', 'ancient'
  ];

  /** 动态解析失败时的静态后缀兜底 */
  static readonly FALLBACK_SUFFIXES: string[] = ['baabfkmxe.cc', 'txapgzcyw.cc', 'kgkwmqvvs.cc'];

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

  static readonly APP_VERSION: string = '1.8.1';
}
