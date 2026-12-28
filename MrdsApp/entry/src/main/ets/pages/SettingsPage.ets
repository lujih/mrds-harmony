import { HdsNavDestination } from '@kit.UIDesignKit';
import { AmbientGlow, GlassPanel, RoundBackButton } from '../view/LightChrome';
import { SettingsSwitchPill } from '../view/SettingsSwitchPill';
import { C, Light } from '../common/Theme';
import { Layout } from '../common/Layout';
import { HttpCache } from '../service/HttpCache';
import { HttpClient } from '../net/HttpClient';
import { OfflineService } from '../service/OfflineService';
import { VideoDownloadService } from '../service/VideoDownloadService';
import { DomainResolver, RouteLine, RouteStatus } from '../service/DomainResolver';
import { RouteConfig } from '../service/RouteConfig';
import { ParserConfig } from '../service/ParserConfig';
import { HealthItem, HealthReport, SiteHealth } from '../service/SiteHealth';
import { SiteService } from '../service/SiteService';
import { Nav } from '../service/Nav';
import { Store } from '../service/Store';

/**
 * 设置页视觉补充值：光感令牌（Light）之外的本地档位，集中定义避免散落。
 */
const SETTINGS_ROW_DIVIDER: string = Light.hairline;

/** 备用线路行：URL 与最近一次探测结果同存，避免下标数组错位。 */
class SettingsRouteRow {
  url: string = '';
  label: string = '';
  target: string = '';
  latency: string = '未检测';

  constructor(url: string, label: string, target: string, latency: string) {
    this.url = url;
    this.label = label;
    this.target = target;
    this.latency = latency;
  }
}

/**
 * 设置页（沉浸光感版）：线路 / 网络 / 播放 / 离线视频入口 / 数据分组，对应后端设置项。
 * 视觉按鸿蒙7 光感语言：环境光晕背景（AmbientGlow）、透至状态栏的玻璃顶栏、
 * 玻璃浮卡分组（GlassPanel）、分节标题+一句口径说明、60 高「主文案 + 副文案 + 右侧值区」行；
 * 危险动作只保留文字层级。检查更新与版本详情在关于页（AboutPage），入口已迁到我的页。
 * 业务逻辑（保存 / 校验 / Toast / 二次确认）与原实现一致。
 */
@Component
export struct SettingsPage {
  @StorageProp('blurCover') blurCover: boolean = false;
  @StorageProp('privacyProtectEnabled') privacyProtectEnabled: boolean = true;
  @StorageProp('topAvoid') topAvoid: number = 0;
  @State proxyOn: boolean = Store.proxyEnabled();
  @State proxyHost: string = Store.proxyHost();
  @State proxyPort: number = Store.proxyPort();
  @State mirrorRows: SettingsRouteRow[] = [];
  @State probing: boolean = false;
  @State discovering: boolean = false;
  @StorageProp('downloadRev') downloadRev: number = 0;
  @StorageProp('videoDownloadSupported') videoDownloadSupported: boolean = false;
  @State mirrorExpanded: boolean = false;
  @State customExpanded: boolean = false;
  @State customLine: string = '';
  /** 当前线路的页面快照。activeBase 是会话内静态值，切换后必须显式刷新才能驱动 UI 重绘。 */
  @State currentBase: string = Store.DEFAULT_BASE;
  @State routeCache: string[] = [];
  @State routeAge: string = '';
  @State routeLatency: string = '';
  @State configLabel: string = '';
  /** 当前按下的设置项 key；显式触摸状态机清零，杜绝 pressed 覆膜滞留泛白。 */
  @State pressedRow: string = '';
  @State sidePad: number = 0;
  @State batchCacheRunning: boolean = false;
  @State batchCacheDone: number = 0;
  @State batchCacheTotal: number = 0;
  private batchCacheCancel: boolean = false;
  private pageActive: boolean = true;

  aboutToAppear(): void {
    this.pageActive = true;
    this.downloadRev = AppStorage.get<number>('downloadRev') ?? 0;
    const rawCustom: string = Store.customLine();
    const customOrigin: string = rawCustom.length > 0 ? HttpClient.originOf(rawCustom) : '';
    this.customLine = customOrigin.length > 0 ? customOrigin : rawCustom;
    this.refreshRouteStatus();
  }

  aboutToDisappear(): void {
    this.pageActive = false;
  }

  /** 展示当前实际生效线路：优先 activeBase，其次用户保存的 baseUrl */
  private displayBase(): string {
    return this.currentBase;
  }

  /** 当前线路标题：能识别出国内/海外时带上标签 */
  private lineTitle(): string {
    const label: string = DomainResolver.labelOf(this.displayBase());
    return label.length > 0 ? '当前线路 · ' + label : '当前线路';
  }

  /** 状态栏避让高度（沉浸式布局由 EntryAbility 下发 px，这里换算成 vp） */
  private topInset(): number {
    return this.getUIContext().px2vp(this.topAvoid);
  }

  private downloadSub(): string {
    // 读取响应式 revision，服务发布进度后此摘要随之刷新。
    if (this.downloadRev < 0) {
      return '';
    }
    if (!this.videoDownloadSupported) {
      return '当前系统仅支持图文离线缓存';
    }
    const n: number = VideoDownloadService.count();
    const active: number = VideoDownloadService.activeCount();
    const bytes: string = VideoDownloadService.formatBytes(VideoDownloadService.totalBytes());
    return active > 0 ? (n.toString() + ' 个已缓存 · ' + active.toString() + ' 项待处理 · ' + bytes) :
      (n.toString() + ' 个已缓存 · ' + bytes);
  }


  /** 线路缓存副文案：条数 + 缓存年龄（+ 最近一次内容探测结果） */
  private routeSub(): string {
    const config: string = this.configLabel.length > 0 ? this.configLabel + ' · ' : '';
    const base: string = config + '可用候选 ' + this.routeCache.length.toString() + ' 条 · ' + this.routeAge;
    return this.routeLatency.length > 0 ? base + ' · 探测 ' + this.routeLatency : base;
  }

  private normalizeOrigin(url: string): string {
    let out: string = url.trim();
    while (out.length > 0 && out.charAt(out.length - 1) === '/') {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }

  /** 备用列表 = 自定义优先线路 + 发布页解析出的国内/海外线路，去重后排除当前线路。 */
  private rebuildMirrorRows(): void {
    const urls: string[] = [];
    const labels: string[] = [];
    const targets: string[] = [];
    const add = (raw: string, label: string, target: string): void => {
      const u: string = this.normalizeOrigin(raw);
      if (u.length > 0 && urls.indexOf(u) < 0) {
        urls.push(u);
        labels.push(label);
        targets.push(this.normalizeOrigin(target));
      }
    };
    const rawCustom: string = Store.customLine();
    const customOrigin: string = rawCustom.length > 0 ? HttpClient.originOf(rawCustom) : '';
    add(customOrigin.length > 0 ? customOrigin : rawCustom, '自定义', '');
    const lines: RouteLine[] = DomainResolver.linesOf();
    for (let i = 0; i < lines.length; i++) {
      add(lines[i].url, lines[i].label, lines[i].target);
    }
    const old: SettingsRouteRow[] = this.mirrorRows;
    const rows: SettingsRouteRow[] = [];
    for (let i = 0; i < urls.length; i++) {
      let latency: string = '未检测';
      for (let j = 0; j < old.length; j++) {
        if (old[j].url === urls[i]) {
          latency = old[j].latency;
          break;
        }
      }
      rows.push(new SettingsRouteRow(urls[i], labels[i], targets[i], latency));
    }
    this.mirrorRows = rows;
  }

  /** 行是否是当前生效线路：入口或解析目标命中都算。 */
  private isCurrentRow(row: SettingsRouteRow): boolean {
    const current: string = this.normalizeOrigin(this.displayBase());
    return row.url === current || (row.target.length > 0 && row.target === current);
  }

  private async autoDiscover(): Promise<void> {
    if (this.discovering) {
      return;
    }
    this.discovering = true;
    this.toast('正在刷新线路清单并在本机探测候选…', 1600);
    try {
      const config = await RouteConfig.refresh(true);
      if (config.updateRequired) {
        this.refreshRouteStatus();
        this.toast(config.message, 2400);
        return;
      }
      // 强制刷新官方候选池（ignoreCustom 只影响本次返回的候选列表，不修改用户配置）；有自定义线路时随后保留 custom。
      await SiteService.fetchRouteLines(true);
      const status: RouteStatus = DomainResolver.status();
      const hasCustom: boolean = Store.customLine().length > 0;
      if (hasCustom) {
        // 自定义线路始终优先：同步只刷新官方候选池，不清除自定义线路、不覆盖 baseUrl。
        // 清掉此前 fallback 留下的 activeBase，避免头部显示官方、提示却说仍优先自定义。
        SiteService.resetActive();
        this.refreshRouteStatus();
        if (!status.lastAttemptOk || status.attemptTarget.length === 0) {
          const reason: string = status.lastError.length > 0 ? status.lastError : '未获取到可用线路';
          this.toast(reason + '，仍优先使用自定义线路', 2400);
        } else {
          this.toast('线路清单已刷新，仍优先使用自定义线路', 1800);
        }
        return;
      }
      if (!status.lastAttemptOk || status.attemptTarget.length === 0) {
        this.refreshRouteStatus();
        const reason: string = status.lastError.length > 0 ? status.lastError : '未获取到可用线路';
        this.toast(reason + '，已保留当前线路', 2400);
        return;
      }
      const picked: string = this.normalizeOrigin(status.attemptTarget);
      await Store.applyResolvedRoute(picked, Store.customLine().length > 0);
      this.customLine = Store.customLine();
      SiteService.resetActive();
      this.refreshRouteStatus();
      let message: string = '已切换到 ' + picked.replace('https://', '');
      if (!config.ok) {
        message += '（清单源暂不可用，使用' + (config.source === '内置' ? '内置快照' :
          '缓存清单 #' + config.sequence.toString()) + '）';
      }
      this.toast(message, config.ok ? 1800 : 2600);
    } catch (e) {
      this.refreshRouteStatus();
      this.toast('线路同步失败：' + (e as Error).message, 2000);
    } finally {
      this.discovering = false;
    }
  }

  private async switchLine(url: string): Promise<void> {
    const target: string = this.normalizeOrigin(url);
    if (target.length === 0) {
      return;
    }
    const rawCustom: string = Store.customLine();
    const customOrigin: string = rawCustom.length > 0 ? HttpClient.originOf(rawCustom) : '';
    const custom: string = customOrigin.length > 0 ? customOrigin : this.normalizeOrigin(rawCustom);
    if (custom.length > 0 && target === custom) {
      // 点自定义行本身不撤销自定义线路，只把会话切回优先使用它。
      SiteService.resetActive();
      this.refreshRouteStatus();
      this.toast('已切回自定义线路', 1600);
      return;
    }
    // 自定义线路在解析时永远优先；显式切换其他线路先确认，再原子撤销自定义线路并切到目标。
    const hadCustom: boolean = rawCustom.length > 0;
    if (hadCustom) {
      const decision: number = await this.askConfirm('切换线路',
        '切换后将不再优先使用自定义线路，确定吗？', '切换');
      if (decision !== 1) {
        return;
      }
    }
    try {
      // baseUrl 与自定义线路清除在同一次 Store 事务里落盘，失败整体回滚，避免只清掉 custom。
      await Store.applyResolvedRoute(target, hadCustom);
    } catch (e) {
      this.customLine = Store.customLine();
      this.refreshRouteStatus();
      this.toast('切换线路失败：' + (e as Error).message, 2000);
      return;
    }
    this.customLine = Store.customLine();
    SiteService.resetActive();
    this.refreshRouteStatus();
    this.toast('已切换到 ' + target.replace('https://', '') + '，返回首页下拉刷新', 1800);
  }

  /** 统一线路检测：真实内容探测全部候选；当前线路失效时自动换到最快可用线路。 */
  private async probeAll(): Promise<void> {
    if (this.probing) {
      return;
    }
    this.probing = true;
    try {
      this.rebuildMirrorRows();
      const active: string = this.normalizeOrigin(this.displayBase());
      const candidates: string[] = [];
      if (active.length > 0) {
        candidates.push(active);
      }
      for (let i = 0; i < this.mirrorRows.length; i++) {
        candidates.push(this.mirrorRows[i].url);
        if (this.mirrorRows[i].target.length > 0) {
          candidates.push(this.mirrorRows[i].target);
        }
      }
      const lines: RouteLine[] = DomainResolver.linesOf();
      for (let i = 0; i < lines.length; i++) {
        candidates.push(lines[i].url);
        if (lines[i].target.length > 0) {
          candidates.push(lines[i].target);
        }
      }
      const report: HealthReport = await SiteHealth.check(candidates);
      const activeItem: HealthItem | null = this.activeHealth(report, active);
      this.routeLatency = activeItem === null ? '' :
        (activeItem.ok ? activeItem.latency.toString() + ' ms' : '失败 / 超时');
      if (activeItem !== null && activeItem.ok) {
        this.toast('当前线路可用 · ' + activeItem.latency.toString() + ' ms', 1600);
      } else if (report.best.length > 0) {
        this.toast('当前线路不可用 · 最快 ' + report.best.replace('https://', '') + ' · ' +
          report.bestLatency.toString() + ' ms，可在列表切换', 2400);
      } else {
        this.toast('未找到可用线路', 1800);
      }
      const next: SettingsRouteRow[] = [];
      for (let i = 0; i < this.mirrorRows.length; i++) {
        const row: SettingsRouteRow = this.mirrorRows[i];
        next.push(new SettingsRouteRow(row.url, row.label, row.target,
          this.rowLatency(report, row)));
      }
      this.mirrorRows = next;
    } catch (e) {
      this.routeLatency = '检测失败';
      this.toast('线路检测失败：' + (e as Error).message, 1800);
    } finally {
      this.probing = false;
    }
  }

  /** 行内耗时：入口与解析目标任一可用即算可用，优先显示入口自己的结果。 */
  private rowLatency(report: HealthReport, row: SettingsRouteRow): string {
    const direct: HealthItem | null = SiteHealth.itemOf(report, row.url);
    if (direct !== null && direct.ok) {
      return direct.latency.toString() + ' ms';
    }
    const via: HealthItem | null = row.target.length > 0 ? SiteHealth.itemOf(report, row.target) : null;
    if (via !== null && via.ok) {
      return via.latency.toString() + ' ms';
    }
    if (direct !== null || via !== null) {
      return '不可用';
    }
    return '未检测';
  }

  /** 当前线路健康：active 可能是入口或解析目标，任一可用即算当前线路可用。 */
  private activeHealth(report: HealthReport, active: string): HealthItem | null {
    const direct: HealthItem | null = SiteHealth.itemOf(report, active);
    if (direct !== null && direct.ok) {
      return direct;
    }
    const lines: RouteLine[] = DomainResolver.linesOf();
    for (let i = 0; i < lines.length; i++) {
      const url: string = this.normalizeOrigin(lines[i].url);
      const target: string = this.normalizeOrigin(lines[i].target);
      if (url !== active && target !== active) {
        continue;
      }
      const pair: string = url === active ? target : url;
      const item: HealthItem | null = pair.length > 0 ? SiteHealth.itemOf(report, pair) : null;
      if (item !== null && item.ok) {
        return item;
      }
    }
    return direct;
  }

  build() {
    HdsNavDestination() {
      Stack() {
        AmbientGlow()

        Column() {
          this.topBar()

        Scroll() {
          Column() {
            // ——— 网络与线路
            this.groupLabel('网络与线路', '当前线路优先，高级项按需展开', true)
            Column() {
              GlassPanel({ radius: 24 }) {
                Column() {
                  this.currentLineRow()
                  this.plainRow('自动获取最新地址',
                    () => '从发布页同步国内 / 海外线路',
                    () => (this.discovering ? '同步中' : '同步'),
                    false,
                    true,
                    () => {
                      this.autoDiscover();
                    })
                  this.plainRow('备用线路',
                    () => '国内 / 海外 · 展开后单条切换',
                    () => (this.mirrorExpanded ? '收起' : '展开'),
                    false,
                    true,
                    () => {
                      this.mirrorExpanded = !this.mirrorExpanded;
                      if (this.mirrorExpanded) {
                        this.rebuildMirrorRows();
                      }
                    })
                  if (this.mirrorExpanded) {
                    ForEach(this.mirrorRows, (row: SettingsRouteRow) => {
                      this.mirrorRow(row)
                    }, (row: SettingsRouteRow) => row.url + ':' + row.label + ':' + row.target + ':' + row.latency)
                  }
                  this.customLineRow()
                  this.routeCacheRow()
                  this.switchRow('HTTP 代理',
                    () => '开启后填写 host / port 再保存',
                    () => this.proxyOn,
                    true,
                    () => {
                      this.proxyOn = !this.proxyOn;
                      Store.setProxy(this.proxyOn, this.proxyHost, this.proxyPort);
                    })
                  if (this.proxyOn) {
                    this.proxyPanel()
                  }
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })

            // ——— 播放与隐私
            this.groupLabel('播放与隐私', '前台体验与最近任务保护', false)
            Column() {
              GlassPanel({ radius: 24 }) {
                Column() {
                  this.switchRow('封面隐私模糊',
                    () => '公共场合浏览自动打码封面',
                    () => this.blurCover,
                    false,
                    () => {
                      Store.setBlur(!this.blurCover);
                    })
                  this.switchRow('后台隐私保护',
                    () => '多任务/后台隐藏页面，前台截屏不受影响',
                    () => this.privacyProtectEnabled,
                    true,
                    () => {
                      Store.setPrivacyProtect(!this.privacyProtectEnabled);
                    })
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })

            // ——— 离线与存储
            this.groupLabel('离线与存储', '下载内容与页面缓存', false)
            Column() {
              GlassPanel({ radius: 24 }) {
                Column() {
                  this.plainRow('离线视频管理',
                    () => this.downloadSub(),
                    () => '查看',
                    false,
                    false,
                    () => {
                      Nav.push('offline-video', new Object());
                    })
                  this.plainRow('缓存全部收藏',
                    () => this.batchCacheRunning ?
                      '批量缓存中 ' + this.batchCacheDone.toString() + '/' + this.batchCacheTotal.toString() + ' · 点击取消' :
                      '把收藏批量加入离线队列',
                    () => this.batchCacheRunning ? '取消' : '缓存',
                    this.batchCacheRunning,
                    true,
                    () => {
                      this.cacheAllFavorites();
                    })
                  this.plainRow('清除页面缓存',
                    () => '封面与页面临时文件',
                    () => '清除',
                    true,
                    true,
                    () => {
                      this.confirmClearCache();
                    })
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })

            // ——— 数据与维护
            this.groupLabel('数据与维护', '本机记录、页面规则与诊断', false)
            Column() {
              GlassPanel({ radius: 24 }) {
                Column() {
                  this.plainRow('清除浏览历史',
                    () => '不可恢复',
                    () => '清除',
                    true,
                    false,
                    () => {
                      this.confirmClear('浏览历史', true);
                    })
                  this.plainRow('清除搜索记录',
                    () => '搜索历史与联想词',
                    () => '清除',
                    true,
                    true,
                    () => {
                      this.confirmClear('搜索记录', false);
                    })
                  this.infoRow('页面解析规则',
                    () => '列表 / 详情 / 搜索 · 内置 v' + ParserConfig.version().toString() + ' · ' +
                      ParserConfig.updatedAt() + ' · 随应用版本更新',
                    true)
                  this.plainRow('诊断信息',
                    () => '崩溃、卡顿与启动耗时（仅本机）',
                    () => '查看',
                    false,
                    true,
                    () => {
                      this.showDiag();
                    })
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })

            // 版权声明：只做页脚说明，不占分组行
            Column({ space: 6 }) {
              Text('每日大赛 HarmonyOS 原生客户端：ArkTS + ArkUI 构建界面，AVPlayer 原生解码站点 HLS 视频流，列表与详情由站点页面实时解析，无 WebView 容器。')
                .fontSize(C.fsMicro)
                .lineHeight(19)
                .fontColor(C.muted)
                .width('100%')
              Text('内容版权归「每日大赛」站点及原作者所有；本客户端仅提供浏览能力。')
                .fontSize(C.fsMicro)
                .lineHeight(19)
                .fontColor(C.faint)
                .width('100%')
            }
            .width('100%')
            .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: 14 })
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          // 顶部 2 + 首组标签 2 对齐设计稿的 settings-scroll padding；底部留 32 呼吸空间
          .padding({ top: 2, bottom: 32 })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
        .edgeEffect(EdgeEffect.Spring)
        }
        .width('100%')
        .height('100%')
      }
      .width('100%')
      .height('100%')
      .backgroundColor(C.ground)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const width: number = Number(newArea.width);
        if (width > 0) {
          this.sidePad = Layout.readSidePad(width);
        }
      })
    }
    .hideTitleBar(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
  }

  private async cacheAllFavorites(): Promise<void> {
    if (this.batchCacheRunning) {
      this.batchCacheCancel = true;
      this.toast('正在取消批量缓存…', 1200);
      return;
    }
    const favs = Store.favorites();
    this.batchCacheTotal = favs.length;
    this.batchCacheDone = 0;
    this.batchCacheCancel = false;
    this.batchCacheRunning = true;
    let queued: number = 0;
    let failed: number = 0;
    try {
      for (let i = 0; i < favs.length; i++) {
        if (this.batchCacheCancel) {
          break;
        }
        const item = favs[i].item;
        if (OfflineService.has(item.id)) {
          this.batchCacheDone = i + 1;
          continue;
        }
        try {
          const detail = await SiteService.loadDetail(item.url);
          if (OfflineService.enqueue(item, detail)) {
            queued++;
          } else {
            failed++;
          }
        } catch (e) {
          failed++;
        }
        this.batchCacheDone = i + 1;
      }
      const cancelled: boolean = this.batchCacheCancel;
      if (cancelled) {
        this.toast('已取消，本次加入 ' + queued.toString() + ' 条', 1800);
      } else if (queued > 0) {
        this.toast('已加入 ' + queued.toString() + ' 条离线缓存', 1800);
      } else if (failed > 0) {
        this.toast('批量缓存完成，' + failed.toString() + ' 条失败', 1800);
      } else {
        this.toast('收藏已全部缓存或队列中', 1800);
      }
    } catch (e) {
      this.toast('批量缓存失败：' + (e as Error).message, 1800);
    } finally {
      this.batchCacheRunning = false;
      this.batchCacheCancel = false;
    }
  }

  private showDiag(): void {
    Nav.push('diag', new Object());
  }

  private async confirmClearCache(): Promise<void> {
    const size: number = HttpCache.size();
    const decision: number = await this.askConfirm('清除页面缓存',
      '将清理 ' + Math.round(size / 1024).toString() + ' KB 图片缓存，操作不可恢复。', '清除');
    if (decision === 1) {
      const count: number = HttpCache.clear();
      this.toast('已清理 ' + count.toString() + ' 个缓存文件', 1600);
    }
  }

  private async confirmClear(name: string, history: boolean): Promise<void> {
    const decision: number = await this.askConfirm('清除' + name, '此操作不可恢复，确认继续？', '清除');
    if (decision === 1) {
      if (history) {
        await Store.clearHistory();
      } else {
        await Store.clearSearch();
      }
      this.toast(name + '已清除', 1500);
    }
  }

  /** 重新解析线路并顺带做一次内容探测（原「重新解析 + 探测」两个动作合一） */
  private reprobeRoute(): void {
    SiteService.resetSession();
    this.routeLatency = '解析中…';
    DomainResolver.force((): boolean => this.pageActive).then((status: string): void => {
      if (!this.pageActive) {
        return;
      }
      this.refreshRouteStatus();
      if (status === 'applied') {
        this.probeAll();
      } else if (status !== 'aborted') {
        this.routeLatency = '解析失败';
      }
    }).catch((): void => {
      if (this.pageActive) {
        this.routeLatency = '解析失败';
      }
    });
  }

  private clearRouteCache(): void {
    DomainResolver.clearCache();
    SiteService.resetActive();
    this.routeLatency = '';
    this.refreshRouteStatus();
    this.toast('已清除线路缓存', 1500);
  }

  private refreshRouteStatus(): void {
    const active: string = SiteService.activeBaseUrl();
    const custom: string = Store.customLine();
    const customOrigin: string = custom.length > 0 ? HttpClient.originOf(custom) : '';
    const activeOrigin: string = active.length > 0 ? HttpClient.originOf(active) : '';
    if (custom.length > 0 &&
      (active.length === 0 ||
        (customOrigin.length > 0 ? activeOrigin === customOrigin :
          this.normalizeOrigin(active) === this.normalizeOrigin(custom)))) {
      // 自定义线路存在且未被 fallback 时，它就是当前优先线路（保存后立即反映，不等下一次请求）。
      this.currentBase = customOrigin.length > 0 ? customOrigin : custom;
    } else {
      this.currentBase = active.length > 0 ? active : Store.baseUrl();
    }
    const st: RouteStatus = DomainResolver.status();
    const config = RouteConfig.snapshot();
    this.configLabel = '线路清单 #' + config.sequence.toString() + ' · ' + RouteConfig.sourceName(config.source);
    this.routeCache = st.routes;
    if (st.savedAt <= 0) {
      this.routeAge = '未缓存';
    } else {
      const mins: number = Math.max(0, Math.round((Date.now() - st.savedAt) / 60000));
      this.routeAge = mins.toString() + ' 分钟前';
    }
    this.rebuildMirrorRows();
  }

  private toast(message: string, duration: number): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: duration });
    } catch (e) {
    }
  }

  private async askConfirm(title: string, message: string, confirmText: string): Promise<number> {
    try {
      const res = await this.getUIContext().getPromptAction().showDialog({
        title: title,
        message: message,
        buttons: [
          { text: '取消', color: C.muted },
          { text: confirmText, color: C.flame }
        ]
      });
      return res.index;
    } catch (e) {
      return -1;
    }
  }

  private trackRowPress(key: string, event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      this.pressedRow = key;
    } else if (event.type === TouchType.Move || event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (this.pressedRow.length > 0) {
        this.pressedRow = '';
      }
    }
  }

  private releaseRowPress(): void {
    if (this.pressedRow.length > 0) {
      this.pressedRow = '';
    }
  }

  // ======================= 顶栏 =======================

  /**
   * 玻璃顶栏（沉浸）：透到状态栏下，背景是玻璃强面 + 系统模糊，
   * 底部压一条白 17% 高光线与内容层分开；返回是玻璃浮钮。
   * 线路检测只保留当前线路行内一个入口，避免同一动作在顶栏和数据组重复出现。
   */
  @Builder
  topBar() {
    Row({ space: 12 }) {
      RoundBackButton({
        onTap: () => {
          Nav.pop();
        }
      })

      Text('设置')
        .fontSize(C.fsHero)
        .fontWeight(800)
        .letterSpacing(-0.5)
        .fontColor(C.paper)
        .maxLines(2)
        .layoutWeight(1)
    }
    .width('100%')
    .height(60 + this.topInset())
    .padding({ left: 16 + this.sidePad, right: C.pageH + this.sidePad, top: this.topInset() })
    .backgroundColor(Light.glassStrong)
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
    .border({ width: { bottom: 1 }, color: { bottom: Light.glassLine } })
  }

  // ======================= 分组与通用行 =======================

  /**
   * 分节头：标题 16/700 + 一句口径说明（12.5），说明该组管什么；
   * 首组上方只留 14 的呼吸，其余组 28，与组内 60 行高拉开层级。
   */
  @Builder
  groupLabel(label: string, desc: string, first: boolean) {
    Column({ space: 3 }) {
      Text(label)
        .fontSize(C.fsBody)
        .fontWeight(700)
        .fontColor(C.paper)
        .maxLines(2)
      Text(desc)
        .fontSize(C.fsSub)
        .fontColor(C.muted)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: first ? 14 : 28, bottom: 10 })
  }

  /**
   * 通用设置行：60 高、左右 18 内边距、左侧主/副文案（15/600 + 12.5）、右侧文字动作（13）。
   * 分割线收进内边距（左右各 18），与文字列同边；按压时白 10% 覆膜。
   * 动态文案都用取值回调传入，保证状态变化后行内文字跟着刷新。
   */
  @Builder
  plainRow(title: string, subOf: () => string, actionOf: () => string, danger: boolean, topLine: boolean,
    onTap: () => void) {
    Column() {
      if (topLine) {
        Column() {
          Row()
            .width('100%')
            .height(1)
            .backgroundColor(SETTINGS_ROW_DIVIDER)
        }
        .width('100%')
        .padding({ left: 18, right: 18 })
      }

      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(title)
            .fontSize(C.fsBodySm)
            .fontWeight(600)
            .letterSpacing(-0.1)
            .fontColor(C.paper)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(subOf())
            .fontSize(C.fsSub)
            .fontColor(C.muted)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(actionOf())
          .fontSize(C.fsSub)
          .fontWeight(600)
          .fontColor(danger ? Light.warnInk : C.paper)
          .maxLines(2)
      }
      .width('100%')
      .constraintSize({ minHeight: 64 })
      .padding({ left: 18, right: 18 })
      .backgroundColor(this.pressedRow === 'plain:' + title ? Light.pressed : 0x00000000)
      .onTouch((event: TouchEvent) => {
        this.trackRowPress('plain:' + title, event);
      })
      .accessibilityText(title + '，' + actionOf())
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .onClick(() => {
        this.releaseRowPress();
        onTap();
      })
    }
    .width('100%')
  }

  /** 开关行：整行可点，开关只作视觉呈现（状态从闭包实时读），版式与 plainRow 一致 */
  @Builder
  infoRow(title: string, subOf: () => string, topLine: boolean) {
    Column() {
      if (topLine) {
        Column() {
          Row()
            .width('100%')
            .height(1)
            .backgroundColor(SETTINGS_ROW_DIVIDER)
        }
        .width('100%')
        .padding({ left: 18, right: 18 })
      }

      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(title)
            .fontSize(C.fsBodySm)
            .fontWeight(600)
            .letterSpacing(-0.1)
            .fontColor(C.paper)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(subOf())
            .fontSize(C.fsSub)
            .fontColor(C.muted)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .constraintSize({ minHeight: 64 })
      .padding({ left: 18, right: 18 })
      .accessibilityText(title + '：' + subOf())
    }
    .width('100%')
  }

  @Builder
  switchRow(title: string, subOf: () => string, isOnOf: () => boolean, topLine: boolean, onTap: () => void) {
    Column() {
      if (topLine) {
        Column() {
          Row()
            .width('100%')
            .height(1)
            .backgroundColor(SETTINGS_ROW_DIVIDER)
        }
        .width('100%')
        .padding({ left: 18, right: 18 })
      }

      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(title)
            .fontSize(C.fsBodySm)
            .fontWeight(600)
            .letterSpacing(-0.1)
            .fontColor(C.paper)
            .maxLines(2)
          Text(subOf())
            .fontSize(C.fsSub)
            .fontColor(C.muted)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        SettingsSwitchPill({ isOn: isOnOf() })
      }
      .width('100%')
      .constraintSize({ minHeight: 64 })
      .padding({ left: 18, right: 18 })
      .backgroundColor(this.pressedRow === 'switch:' + title ? Light.pressed : 0x00000000)
      .onTouch((event: TouchEvent) => {
        this.trackRowPress('switch:' + title, event);
      })
      .accessibilityText(title + '，' + (isOnOf() ? '已开启' : '已关闭'))
      .accessibilityRole(AccessibilityRoleType.SWITCH)
      .accessibilityChecked(isOnOf())
      .onClick(() => {
        this.releaseRowPress();
        onTap();
      })
    }
    .width('100%')
  }

  // ======================= 线路 =======================

  /**
   * 当前线路（签名光带）：host 是本页最大的字（17/700 等宽），
   * 右侧是「当前」朱砂 tint pill + 「检测」动作；探测中点与动作一起变灰。
   * 这是本品独有的东西——9 条镜像在哪条上、快不快，一眼可见。
   */
  @Builder
  currentLineRow() {
    Row({ space: 12 }) {
      Column({ space: 4 }) {
        Text(this.lineTitle())
          .fontSize(C.fsSub)
          .fontColor(C.muted)
          .maxLines(2)
        Text(this.displayBase().replace('https://', ''))
          .fontSize(C.fsTitle)
          .fontWeight(700)
          .fontFeature('"tnum" 1')
          .fontColor(C.paper)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Row({ space: 10 }) {
        Row({ space: 5 }) {
          Row()
            .width(6)
            .height(6)
            .borderRadius(3)
            .backgroundColor(C.flame)
          Text('当前')
            .fontSize(C.fsMicro)
            .fontWeight(700)
            .fontColor(Light.flameTintInk)
            .maxLines(2)
        }
        .alignItems(VerticalAlign.Center)
        .padding({ left: 9, right: 10, top: 4, bottom: 4 })
        .backgroundColor(Light.flameTintBg)
        .border({ width: 1, color: Light.glassLineStrong })
        .borderRadius(C.pill)

        Text(this.probing ? '检测中' : '检测')
          .fontSize(C.fsSub)
          .fontWeight(600)
          .fontColor(C.paper)
          .constraintSize({ minHeight: 48, minWidth: 48 })
          .padding({ left: 8, top: 16, bottom: 16 })
          .accessibilityText('检测并修复全部线路')
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .onClick(() => {
            this.probeAll();
          })
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .constraintSize({ minHeight: 74 })
    .padding({ left: 18, right: 18 })
    .accessibilityText('当前线路，' + this.displayBase().replace('https://', ''))
  }

  /** 备用线路单条：副文案是上一轮探测结果，非当前项可「切换」 */
  @Builder
  mirrorRow(row: SettingsRouteRow) {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Text(row.url.replace('https://', ''))
          .fontSize(C.fsBodySm)
          .fontWeight(600)
          .letterSpacing(-0.1)
          .fontColor(this.isCurrentRow(row) ? C.paper : C.paperSoft)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(row.label.length > 0 ? row.label + ' · ' + row.latency : row.latency)
          .fontSize(C.fsSub)
          .letterSpacing(0.02)
          .fontColor(C.faint)
          .maxLines(2)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .padding({ left: 12 })

      if (this.isCurrentRow(row)) {
        Row({ space: 5 }) {
          Row()
            .width(6)
            .height(6)
            .borderRadius(3)
            .backgroundColor(C.flame)
          Text('当前')
            .fontSize(C.fsMicro)
            .fontWeight(700)
            .fontColor(Light.flameTintInk)
            .maxLines(2)
        }
        .alignItems(VerticalAlign.Center)
        .padding({ left: 9, right: 10, top: 4, bottom: 4 })
        .backgroundColor(Light.flameTintBg)
        .border({ width: 1, color: Light.glassLineStrong })
        .borderRadius(C.pill)
      } else {
        Text('切换')
          .fontSize(C.fsSub)
          .fontWeight(600)
          .fontColor(C.paper)
          .constraintSize({ minHeight: 48, minWidth: 48 })
          .padding({ left: 8, top: 15, bottom: 15 })
          .accessibilityText('切换到 ' + row.url.replace('https://', ''))
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .onClick(() => {
            this.switchLine(row.url);
          })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 64 })
    .padding({ left: 18, right: 18 })
    .border({ width: { top: 1 }, color: { top: SETTINGS_ROW_DIVIDER } })
  }

  /** 自定义线路：点「填写」展开输入框，保留输入 / 保存 / 清除逻辑 */
  @Builder
  customLineRow() {
    Column() {
      Row({ space: 12 }) {
        Column({ space: 3 }) {
          Text('自定义线路')
            .fontSize(C.fsBodySm)
            .fontWeight(600)
            .letterSpacing(-0.1)
            .fontColor(C.paper)
            .maxLines(2)
          Text(this.customExpanded ? '浏览器能直接打开的域名' : '手动填写站点域名')
            .fontSize(C.fsSub)
            .letterSpacing(0.02)
            .fontColor(C.faint)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.customExpanded ? '收起' : '填写')
          .fontSize(C.fsSub)
          .fontWeight(600)
          .fontColor(C.paper)
      }
      .width('100%')
      .constraintSize({ minHeight: 64 })
      .padding({ left: 18, right: 18 })
      .accessibilityText('自定义线路，手动填写站点域名')
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityChecked(this.customExpanded)
      .onClick(() => {
        this.customExpanded = !this.customExpanded;
      })

      if (this.customExpanded) {
        Column({ space: 8 }) {
          TextInput({ text: this.customLine, placeholder: 'https://example.com' })
            .width('100%')
            .height(48)
            .fontSize(C.fsSub)
            .fontColor(C.paper)
            .placeholderColor(C.faint)
            .backgroundColor(Light.glassInput)
            .borderRadius(14)
            .border({ width: 1, color: Light.glassLineStrong })
            .padding({ left: 12, right: 12 })
            .onChange((v: string) => {
              this.customLine = v;
            })

          Row({ space: 8 }) {
            Blank()
            Text('清除')
              .fontSize(C.fsSub)
              .fontWeight(600)
              .fontColor(Light.warnInk)
              .constraintSize({ minHeight: 48, minWidth: 48 })
              .padding({ left: 10, right: 10, top: 12, bottom: 12 })
              .accessibilityText('清除自定义线路')
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .onClick(() => {
                this.customLine = '';
                Store.setCustomLine('').then(() => {
                  SiteService.resetActive();
                  this.refreshRouteStatus();
                  this.getUIContext().getPromptAction().showToast({
                    message: '已清除自定义线路',
                    duration: 1600
                  });
                }).catch((e: Error) => {
                  this.customLine = Store.customLine();
                  this.toast('清除自定义线路失败：' + e.message, 2000);
                });
              })
            Text('保存')
              .fontSize(C.fsSub)
              .fontWeight(600)
              .fontColor(C.paper)
              .constraintSize({ minHeight: 48, minWidth: 48 })
              .padding({ left: 10, right: 2, top: 12, bottom: 12 })
              .accessibilityText('保存自定义线路')
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .onClick(() => {
                let v: string = this.customLine.trim();
                if (v.length > 0 && !new RegExp('^https?://', 'i').test(v)) {
                  v = 'https://' + v;
                }
                const origin: string = v.length > 0 ? HttpClient.originOf(v) : '';
                if (v.length > 0 && origin.length === 0) {
                  this.getUIContext().getPromptAction().showToast({
                    message: '线路地址无效，请填写完整域名',
                    duration: 1800
                  });
                  return;
                }
                v = origin;
                this.customLine = v;
                Store.setCustomLine(v).then(() => {
                  SiteService.resetActive();
                  this.refreshRouteStatus();
                  this.getUIContext().getPromptAction().showToast({
                    message: v.length > 0 ? '已优先使用自定义线路' : '已清除自定义线路',
                    duration: 1800
                  });
                }).catch((e: Error) => {
                  this.customLine = Store.customLine();
                  this.refreshRouteStatus();
                  this.toast('保存自定义线路失败：' + e.message, 2000);
                });
              })
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 18, right: 18, bottom: 14 })
        .border({ width: { top: 1 }, color: { top: SETTINGS_ROW_DIVIDER } })
      }
    }
    .width('100%')
    .border({ width: { top: 1 }, color: { top: SETTINGS_ROW_DIVIDER } })
  }

  /** 线路缓存：条数 / 缓存年龄 / 探测结果，动作是「重解析」与「清除」 */
  @Builder
  routeCacheRow() {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Text('线路缓存')
          .fontSize(C.fsBodySm)
          .fontWeight(600)
          .letterSpacing(-0.1)
          .fontColor(C.paper)
          .maxLines(2)
        Text(this.routeSub())
          .fontSize(C.fsSub)
          .letterSpacing(0.02)
          .fontColor(C.faint)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Row({ space: 8 }) {
        Text('重解析')
          .fontSize(C.fsSub)
          .fontWeight(600)
          .fontColor(C.paper)
          .constraintSize({ minHeight: 48, minWidth: 48 })
          .padding({ top: 15, bottom: 15 })
          .accessibilityText('重新解析线路')
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .onClick(() => {
            this.reprobeRoute();
          })
        Text('清除')
          .fontSize(C.fsSub)
          .fontWeight(600)
          .fontColor(Light.warnInk)
          .constraintSize({ minHeight: 48, minWidth: 48 })
          .padding({ left: 2, top: 15, bottom: 15 })
          .accessibilityText('清除线路缓存')
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .onClick(() => {
            this.clearRouteCache();
          })
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .constraintSize({ minHeight: 64 })
    .padding({ left: 18, right: 18 })
    .border({ width: { top: 1 }, color: { top: SETTINGS_ROW_DIVIDER } })
  }

  // ======================= 网络 =======================

  /** HTTP 代理展开区：host / port 与「保存」，校验逻辑与原实现一致 */
  @Builder
  proxyPanel() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        TextInput({ text: this.proxyHost, placeholder: '127.0.0.1' })
          .layoutWeight(2)
          .height(48)
          .fontSize(C.fsSub)
          .fontColor(C.paper)
          .placeholderColor(C.faint)
          .backgroundColor(Light.glassInput)
          .borderRadius(14)
            .border({ width: 1, color: Light.glassLineStrong })
          .padding({ left: 12, right: 12 })
          .onChange((v: string) => {
            this.proxyHost = v;
          })
        TextInput({ text: this.proxyPort.toString(), placeholder: '7890' })
          .layoutWeight(1)
          .height(48)
          .fontSize(C.fsSub)
          .fontColor(C.paper)
          .placeholderColor(C.faint)
          .backgroundColor(Light.glassInput)
          .borderRadius(14)
            .border({ width: 1, color: Light.glassLineStrong })
          .padding({ left: 12, right: 12 })
          .type(InputType.Number)
          .onChange((v: string) => {
            const port: number = parseInt(v, 10);
            if (!isNaN(port)) {
              this.proxyPort = port;
            }
          })
      }
      .width('100%')

      Row({ space: 8 }) {
        Blank()
        Text('保存')
          .fontSize(C.fsSub)
          .fontWeight(600)
          .fontColor(C.paper)
          .constraintSize({ minHeight: 48, minWidth: 48 })
          .padding({ left: 10, right: 2, top: 12, bottom: 12 })
          .accessibilityText('保存代理设置')
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .onClick(() => {
            const host: string = this.proxyHost.trim();
            if (host.length === 0 || this.proxyPort < 1 || this.proxyPort > 65535) {
              this.getUIContext().getPromptAction().showToast({
                message: '代理地址或端口不合法',
                duration: 1600
              });
              return;
            }
            Store.setProxy(this.proxyOn, host, this.proxyPort).then(() => {
              this.getUIContext().getPromptAction().showToast({ message: '代理设置已保存', duration: 1500 });
            });
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 2, bottom: 14 })
  }

}

/** routerMap 入口 */
@Builder
export function SettingsBuilder(name: string, param: Object) {
  SettingsPage()
}
