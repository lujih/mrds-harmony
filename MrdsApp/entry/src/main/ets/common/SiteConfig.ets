/**
 * 站点与客户端常量集中配置。
 * 发布页、国内入口与内容后缀由远程签名配置 RouteConfig 更新；这里只保留首次启动的兜底种子。
 * 即使发布页地址再次迁移，只要稳定配置源可达，也无需发版。
 */
export class SiteConfig {
  /** 隐私政策版本；内容或数据流发生实质变化时递增，旧同意需重新确认。 */
  static readonly PRIVACY_VERSION: number = 1;
  static readonly PRIVACY_CONTACT_URL: string = 'https://github.com/lujih/mrds-harmony/issues';
  // ---------- 官方入口 ----------
  /** 国内访问兜底入口：真实值由 DomainResolver 从发布页解析；发布页不可达时使用此入口。 */
  static readonly DOMESTIC_LINE: string = 'https://mrds116.com';
  /** 海外访问：几乎不变，国内访问不可达时兜底。 */
  static readonly OVERSEAS_LINE: string = 'https://mrds.com';
  static readonly OFFICIAL_LINES: string[] = [SiteConfig.DOMESTIC_LINE, SiteConfig.OVERSEAS_LINE];
  static readonly DEFAULT_BASE: string = SiteConfig.DOMESTIC_LINE;
  /** 与 AppScope/app.json5 的 versionCode 保持一致；远程配置据此判断最低客户端版本。 */
  static readonly APP_VERSION_CODE: number = 1000039;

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
  // ---------- 远程线路快照 ----------
  // 控制面由人工维护 route-seeds.json、Actions 生成签名快照并发布到独立 route-data 分支。
  // 客户端只面向这些稳定地址读取快照；GitHub Raw 为主源，jsDelivr 为独立镜像。
  static readonly ROUTE_CONFIG_URLS: string[] = [
    'https://raw.githubusercontent.com/lujih/mrds-harmony/route-data/routes.json',
    'https://fastly.jsdelivr.net/gh/lujih/mrds-harmony@route-data/routes.json',
    'https://gcore.jsdelivr.net/gh/lujih/mrds-harmony@route-data/routes.json',
    'https://cdn.jsdelivr.net/gh/lujih/mrds-harmony@route-data/routes.json'
  ];
  static readonly ROUTE_CONFIG_KEY_ID: string = 'mrds-routes-2026-12';
  /** ECDSA P-256 公钥（SubjectPublicKeyInfo DER，Base64）；私钥只保存在发布端密钥库。 */
  static readonly ROUTE_CONFIG_PUBLIC_KEY: string =
    'MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEZquZvuKQRmR9mJkUP89demXEtpkM7q5/7iiP94dgwfu6PcWRmnkgq89Y1xPZf2pYpUM7r4hsfXEaLdyPuEqAVw==';

  static routeConfigUrls(): string[] {
    return SiteConfig.ROUTE_CONFIG_URLS.slice(0);
  }

  /** 旧解析器远程刷新入口保持默认关闭；线路种子改由 RouteConfig 独立管理。 */
  static parserUrls(): string[] {
    const urls: string[] = [];
    if (SiteConfig.CHANNEL_PARSER_URL.length > 0) {
      urls.push(SiteConfig.CHANNEL_PARSER_URL);
    }
    return urls;
  }

  static readonly CHANNEL_PARSER_URL: string = '';

  static readonly APP_VERSION: string = '1.9.2';
}
