import { HdsNavDestination } from '@kit.UIDesignKit';
import { SymIcon } from '../view/SymIcon';
import { AmbientGlow, GlassPanel, RoundBackButton } from '../view/LightChrome';
import { C, Light } from '../common/Theme';
import { HttpClient } from '../net/HttpClient';
import { Diag } from '../service/Diag';
import { HttpCache } from '../service/HttpCache';
import { OfflineEntry, OfflineService } from '../service/OfflineService';
import { DomainResolver, RouteStatus } from '../service/DomainResolver';
import { ParserConfig } from '../service/ParserConfig';
import { SiteHealth } from '../service/SiteHealth';
import { SiteService } from '../service/SiteService';
import { Nav } from '../service/Nav';
import { Store } from '../service/Store';
import { SiteConfig } from '../common/SiteConfig';

/**
 * 设置页视觉补充值：光感令牌（Light）之外的本地档位，集中定义避免散落。
 */
const SETTINGS_SWITCH_TRACK_OFF: string = '#3A3A42';
const SETTINGS_SWITCH_KNOB_OFF: string = '#B9B2A6';
const SETTINGS_ROW_DIVIDER: string = Light.hairline;

/**
 * 设置页开关（沉浸光感）：48×28 胶囊 + 22 圆点，系统设置同款尺寸。
 * 开态朱砂底 + 白色圆点（品牌唯一色只落在开态与当前线路状态），
 * 关态深灰底 + 暖灰圆点；圆点位移动画 120ms 由所在行点击统一触发。
 */
@Component
struct SettingsSwitchPill {
  @Prop isOn: boolean = false;

  build() {
    Row() {
      Row()
        .width(22)
        .height(22)
        .borderRadius(11)
        .backgroundColor(this.isOn ? '#FFFFFF' : SETTINGS_SWITCH_KNOB_OFF)
    }
    .width(48)
    .height(28)
    .padding(3)
    .borderRadius(C.pill)
    .backgroundColor(this.isOn ? C.flame : SETTINGS_SWITCH_TRACK_OFF)
    .justifyContent(this.isOn ? FlexAlign.End : FlexAlign.Start)
    .animation({ duration: C.durPress, curve: Curve.EaseOut })
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no')
  }
}

/**
 * 设置页（沉浸光感版）：四组面板（线路 / 网络 / 播放 / 数据）+ 关于入口组，对应后端设置项。
 * 视觉按鸿蒙7 光感语言：环境光晕背景（AmbientGlow）、透至状态栏的玻璃顶栏、
 * 玻璃浮卡分组（GlassPanel）、分节标题+一句口径说明、60 高「主文案 + 副文案 + 右侧值区」行；
 * 危险动作只保留文字层级。检查更新与版本详情已迁到关于页（AboutPage），本页只留入口行。
 * 业务逻辑（保存 / 校验 / Toast / 二次确认）与原实现一致。
 */
@Component
export struct SettingsPage {
  @StorageProp('baseUrl') baseUrl: string = Store.DEFAULT_BASE;
  @StorageProp('blurCover') blurCover: boolean = false;
  @StorageProp('topAvoid') topAvoid: number = 0;
  @State proxyOn: boolean = Store.proxyEnabled();
  @State proxyHost: string = Store.proxyHost();
  @State proxyPort: number = Store.proxyPort();
  @State latency: string[] = [];
  @State probing: boolean = false;
  @State discovering: boolean = false;
  @StorageProp('offlineQueued') offlineQueued: number = 0;
  @StorageProp('offlineRunning') offlineRunning: boolean = false;
  @StorageProp('offlineDone') offlineDone: number = 0;
  @StorageProp('offlineTotal') offlineTotal: number = 0;
  @State mirrorExpanded: boolean = false;
  @State customExpanded: boolean = false;
  @State offlineList: OfflineEntry[] = [];
  /** 离线明细默认收起：设计稿数据组只有一行「离线缓存 + 管理」，展开后才逐条删除 */
  @State offlineExpanded: boolean = false;
  @State customLine: string = '';
  @State routeActive: string = '';
  @State routeCache: string[] = [];
  @State routeAge: string = '';
  @State routeLatency: string = '';
  /** 当前按下的设置项 key；显式触摸状态机清零，杜绝 pressed 覆膜滞留泛白。 */
  @State pressedRow: string = '';

  aboutToAppear(): void {
    this.offlineList = OfflineService.entries();
    this.customLine = Store.customLine();
    this.refreshRouteStatus();
  }

  /** 展示当前实际生效线路：优先 activeBase，其次用户保存的 baseUrl */
  private displayBase(): string {
    const active: string = SiteService.activeBaseUrl();
    return active.length > 0 ? active : this.baseUrl;
  }

  /** 状态栏避让高度（沉浸式布局由 EntryAbility 下发 px，这里换算成 vp） */
  private topInset(): number {
    return this.getUIContext().px2vp(this.topAvoid);
  }

  /** 离线缓存副文案：进度 / 排队 / 落盘统计三态 */
  private offlineSub(): string {
    if (this.offlineRunning) {
      return '缓存中 ' + this.offlineDone.toString() + ' / ' + this.offlineTotal.toString();
    }
    if (this.offlineQueued > 0) {
      return '排队 ' + this.offlineQueued.toString() + ' 条';
    }
    return OfflineService.count().toString() + ' 条 · ' + (OfflineService.size() / 1048576).toFixed(1) + ' MB';
  }

  /** 线路缓存副文案：条数 + 缓存年龄（+ 最近一次内容探测结果） */
  private routeSub(): string {
    const base: string = '缓存 ' + this.routeCache.length.toString() + ' 条 · ' + this.routeAge;
    return this.routeLatency.length > 0 ? base + ' · 探测 ' + this.routeLatency : base;
  }

  private async autoDiscover(): Promise<void> {
    if (this.discovering) {
      return;
    }
    this.discovering = true;
    this.getUIContext().getPromptAction().showToast({ message: '正在从官方公告页同步最新地址…', duration: 1500 });
    try {
      let hosts: string[] = await SiteService.fetchRouteLines();
      if (hosts.length === 0) {
        hosts = await SiteService.discoverLatest();
      }
      let switched: boolean = false;
      for (let i = 0; i < hosts.length; i++) {
        if (await HttpClient.probe(hosts[i] + '/')) {
          await Store.setBase(hosts[i]);
          SiteService.resetSession();
          this.getUIContext().getPromptAction().showToast({ message: '已切换到 ' + hosts[i].replace('https://', ''), duration: 1800 });
          switched = true;
          break;
        }
      }
      if (!switched) {
        this.getUIContext().getPromptAction().showToast({ message: '官方地址暂不可用，已保留当前线路', duration: 1800 });
      }
    } catch (e) {
      const err = e as Error;
      this.getUIContext().getPromptAction().showToast({ message: '获取失败：' + err.message, duration: 1800 });
    }
    this.discovering = false;
  }

  private async switchLine(url: string): Promise<void> {
    await Store.setBase(url);
    SiteService.resetSession();
    this.getUIContext().getPromptAction().showToast({ message: '已切换线路，返回首页下拉刷新', duration: 1800 });
  }

  private async probeAll(): Promise<void> {
    if (this.probing) {
      return;
    }
    this.probing = true;
    const next: string[] = [];
    for (let i = 0; i < Store.MIRRORS.length; i++) {
      next.push('');
    }
    this.latency = next;
    // 并发探测：回调只写局部数组，全部完成后再一次性更新状态
    const results: string[] = this.latency.slice(0);
    const tasks: Promise<void>[] = [];
    for (let i = 0; i < Store.MIRRORS.length; i++) {
      const idx: number = i;
      const task: Promise<void> = HttpClient.probe(Store.MIRRORS[idx] + '/')
        .then((ok: boolean) => {
          results[idx] = ok ? '可用' : '超时';
        })
        .catch(() => {
          results[idx] = '超时';
        });
      tasks.push(task);
    }
    await Promise.all(tasks);
    this.latency = results;
    this.probing = false;
  }

  build() {
    HdsNavDestination() {
      Stack() {
        AmbientGlow()

        Column() {
          this.topBar()

        Scroll() {
          Column() {
            // ——— 线路
            this.groupLabel('线路', '当前入口与备用镜像，切换后立即生效', true)
            Column() {
              GlassPanel({ radius: 24 }) {
                Column() {
                  this.currentLineRow()
              this.plainRow('自动获取最新地址',
                () => '从官方公告页同步可用入口',
                () => (this.discovering ? '同步中' : '同步'),
                false,
                true,
                () => {
                  this.autoDiscover();
                })
              this.plainRow('备用线路',
                () => (Store.MIRRORS.length - 1).toString() + ' 条 · 展开后单条切换',
                () => (this.mirrorExpanded ? '收起' : '展开'),
                false,
                true,
                () => {
                  this.mirrorExpanded = !this.mirrorExpanded;
                })
              if (this.mirrorExpanded) {
                ForEach(Store.MIRRORS.slice(1), (url: string) => {
                  this.mirrorRow(url)
                }, (url: string) => url)
              }
              this.customLineRow()
                  this.routeCacheRow()
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding({ left: C.pageH, right: C.pageH })

            // ——— 网络
            this.groupLabel('网络', '代理只作用于本机请求', false)
            Column() {
              GlassPanel({ radius: 24 }) {
                Column() {
                  this.switchRow('HTTP 代理',
                () => '开启后填写 host / port 再保存',
                () => this.proxyOn,
                false,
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
            .padding({ left: C.pageH, right: C.pageH })

            // ——— 播放
            this.groupLabel('播放', '封面隐私偏好', false)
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
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding({ left: C.pageH, right: C.pageH })

            // ——— 数据
            this.groupLabel('数据', '缓存与本机记录，随时可清', false)
            Column() {
              GlassPanel({ radius: 24 }) {
                Column() {
                  this.plainRow('离线缓存',
                () => this.offlineSub(),
                () => this.offlineExpanded ? '收起' : '管理',
                false,
                false,
                () => {
                  this.offlineExpanded = !this.offlineExpanded;
                })
              if (this.offlineExpanded) {
                ForEach(this.offlineList, (entry: OfflineEntry) => {
                  this.offlineItemRow(entry)
                }, (entry: OfflineEntry) => entry.id)
                if (this.offlineList.length > 0) {
                  this.plainRow('清空全部离线缓存',
                    () => '清除后需重新缓存',
                    () => '清空',
                    true,
                    true,
                    () => {
                      this.manageOffline();
                    })
                }
              }
              this.plainRow('清除浏览历史',
                () => '不可恢复',
                () => '清除',
                true,
                true,
                () => {
                  this.confirmClear('浏览历史', true);
                })
              this.plainRow('清除页面缓存',
                () => '封面与页面临时文件',
                () => '清除',
                true,
                true,
                () => {
                  this.confirmClearCache();
                })
              this.plainRow('清除搜索记录',
                () => '搜索历史与联想词',
                () => '清除',
                true,
                true,
                () => {
                  this.confirmClear('搜索记录', false);
                })
              this.plainRow('缓存全部收藏',
                () => '把收藏批量加入离线队列',
                () => '缓存',
                false,
                true,
                () => {
                  this.cacheAllFavorites();
                })
              this.plainRow('站点健康检查',
                () => '检测当前线路并自动修复',
                () => '检测',
                false,
                true,
                () => {
                  this.healthCheck();
                })
              this.plainRow('更新解析规则',
                () => '规则 v' + ParserConfig.version().toString() + ' · ' + ParserConfig.updatedAt(),
                () => '同步',
                false,
                true,
                () => {
                  this.refreshParser();
                })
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
            .padding({ left: C.pageH, right: C.pageH })

            // ——— 关于（入口：版本详情、检查更新与隐私合规都在关于页）
            this.groupLabel('关于', '版本、更新与合规说明', false)
            Column() {
              GlassPanel({ radius: 24 }) {
                Column() {
                  this.aboutEntryRow()
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding({ left: C.pageH, right: C.pageH })

            // 版权声明：只做页脚说明，不占分组行
            Column({ space: 6 }) {
              Text('每日大赛 HarmonyOS 原生客户端：ArkTS + ArkUI 构建界面，AVPlayer 原生解码站点 HLS 视频流，列表与详情由站点页面实时解析，无 WebView 容器。')
                .fontSize(12)
                .lineHeight(19)
                .fontColor(C.muted)
                .maxFontScale(1.2)
                .width('100%')
              Text('内容版权归「每日大赛」站点及原作者所有；本客户端仅提供浏览能力。')
                .fontSize(12)
                .lineHeight(19)
                .fontColor(C.faint)
                .maxFontScale(1.2)
                .width('100%')
            }
            .width('100%')
            .padding({ left: 20, right: 20, top: 14 })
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
    }
    .hideTitleBar(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
  }

  private async cacheAllFavorites(): Promise<void> {
    const favs = Store.favorites();
    let queued: number = 0;
    for (let i = 0; i < favs.length; i++) {
      const item = favs[i].item;
      if (OfflineService.has(item.id)) {
        continue;
      }
      try {
        const detail = await SiteService.loadDetail(item.url);
        if (OfflineService.enqueue(item, detail)) {
          queued++;
        }
      } catch (e) {
      }
    }
    this.offlineList = OfflineService.entries();
    this.getUIContext().getPromptAction().showToast({
      message: queued > 0 ? '已加入 ' + queued.toString() + ' 条离线缓存' : '收藏已全部缓存或队列中',
      duration: 1800
    });
  }

  private async healthCheck(): Promise<void> {
    this.getUIContext().getPromptAction().showToast({ message: '正在检测线路…', duration: 1200 });
    const report = await SiteHealth.checkAndHeal();
    this.refreshRouteStatus();
    this.getUIContext().getPromptAction().showToast({ message: report.message, duration: 2200 });
  }

  private async refreshParser(): Promise<void> {
    const ok: boolean = await ParserConfig.refresh();
    this.getUIContext().getPromptAction().showToast({
      message: ok ? '解析规则已更新到 v' + ParserConfig.version().toString() +
        ' · ' + ParserConfig.updatedAt() : '规则更新失败，继续使用本地规则',
      duration: 2000
    });
  }

  private async showDiag(): Promise<void> {
    await Diag.flush();
    await this.getUIContext().getPromptAction().showDialog({
      title: '诊断信息（仅本机）',
      message: Diag.summary(),
      buttons: [{ text: '知道了', color: C.flame }]
    });
  }

  /** 清空全部离线缓存（与 confirmClearCache 同一套对话框风格） */
  private async manageOffline(): Promise<void> {
    const count: number = OfflineService.count();
    const res = await this.getUIContext().getPromptAction().showDialog({
      title: '清空全部离线缓存',
      message: '将删除 ' + count.toString() + ' 条已缓存内容，操作不可恢复。',
      buttons: [
        { text: '取消', color: C.muted },
        { text: '清空', color: C.flame }
      ]
    });
    if (res.index === 1) {
      const removed: number = OfflineService.clear();
      this.offlineList = OfflineService.entries();
      this.getUIContext().getPromptAction().showToast({
        message: '已清除 ' + removed.toString() + ' 条离线缓存',
        duration: 1600
      });
    }
  }
  private async confirmClearCache(): Promise<void> {
    const size: number = HttpCache.size();
    const res = await this.getUIContext().getPromptAction().showDialog({
      title: '清除页面缓存',
      message: '将清理 ' + Math.round(size / 1024).toString() + ' KB 图片缓存，操作不可恢复。',
      buttons: [
        { text: '取消', color: C.muted },
        { text: '清除', color: C.flame }
      ]
    });
    if (res.index === 1) {
      const count: number = HttpCache.clear();
      this.getUIContext().getPromptAction().showToast({
        message: '已清理 ' + count.toString() + ' 个缓存文件',
        duration: 1600
      });
    }
  }

  private async confirmClear(name: string, history: boolean): Promise<void> {
    const res = await this.getUIContext().getPromptAction().showDialog({
      title: '清除' + name,
      message: '此操作不可恢复，确认继续？',
      buttons: [
        { text: '取消', color: C.muted },
        { text: '清除', color: C.flame }
      ]
    });
    if (res.index === 1) {
      if (history) {
        await Store.clearHistory();
      } else {
        await Store.clearSearch();
      }
      this.getUIContext().getPromptAction().showToast({ message: name + '已清除', duration: 1500 });
    }
  }

  /** 重新解析线路并顺带做一次内容探测（原「重新解析 + 探测」两个动作合一） */
  private reprobeRoute(): void {
    SiteService.resetSession();
    DomainResolver.force().then(() => {
      this.refreshRouteStatus();
      const target: string = this.routeActive.length > 0 ? this.routeActive :
        (this.routeCache.length > 0 ? this.routeCache[0] : '');
      if (target.length === 0) {
        this.routeLatency = '无可用线路';
        return;
      }
      const start: number = Date.now();
      DomainResolver.probeContent(target).then((ok: string) => {
        const cost: number = Date.now() - start;
        this.routeLatency = ok.length > 0 ? cost.toString() + ' ms' : '失败 / 超时';
      });
    });
  }

  private clearRouteCache(): void {
    DomainResolver.clearCache();
    SiteService.resetSession();
    this.refreshRouteStatus();
    this.getUIContext().getPromptAction().showToast({ message: '已清除线路缓存', duration: 1500 });
  }

  private refreshRouteStatus(): void {
    const st: RouteStatus = DomainResolver.status();
    this.routeActive = SiteService.activeBaseUrl();
    this.routeCache = st.routes;
    if (st.savedAt <= 0) {
      this.routeAge = '未缓存';
    } else {
      const mins: number = Math.max(0, Math.round((Date.now() - st.savedAt) / 60000));
      this.routeAge = mins.toString() + ' 分钟前';
    }
  }

  private latencyOf(url: string): string {
    const idx: number = Store.MIRRORS.indexOf(url);
    if (idx < 0 || idx >= this.latency.length) {
      return '—';
    }
    return this.latency[idx];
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
   * 底部压一条白 17% 高光线与内容层分开；返回是玻璃浮钮，
   * 右侧「检测」胶囊是本页主任务（并发探测全部镜像）的入口。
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
        .fontSize(22)
        .fontWeight(800)
        .letterSpacing(-0.5)
        .fontColor(C.paper)
        .maxLines(1)
        .layoutWeight(1)

      Row() {
        Text(this.probing ? '检测中' : '检测线路')
          .fontSize(13)
          .fontWeight(700)
          .fontColor(Light.flameTintInk)
          .maxFontScale(1.2)
          .maxLines(1)
      }
      .height(36)
      .padding({ left: 14, right: 14 })
      .backgroundColor(Light.flameTintBg)
      .borderRadius(C.pill)
      .border({ width: 1, color: '#59F4502F' })
      .opacity(this.probing ? 0.55 : 1)
      .accessibilityText('检测全部线路')
      .onClick(() => {
        this.probeAll();
      })
    }
    .width('100%')
    .height(60 + this.topInset())
    .padding({ left: 16, right: C.pageH, top: this.topInset() })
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
        .fontSize(16)
        .fontWeight(700)
        .fontColor(C.paper)
        .maxLines(1)
        .maxFontScale(1.2)
      Text(desc)
        .fontSize(12.5)
        .fontColor(C.muted)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .maxFontScale(1.2)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: C.pageH, right: C.pageH, top: first ? 14 : 28, bottom: 10 })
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
            .fontSize(15)
            .fontWeight(600)
            .letterSpacing(-0.1)
            .fontColor(C.paper)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .maxFontScale(1.2)
          Text(subOf())
            .fontSize(12.5)
            .fontColor(C.muted)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .maxFontScale(1.2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(actionOf())
          .fontSize(13)
          .fontWeight(600)
          .fontColor(danger ? Light.warnInk : C.paper)
          .maxLines(1)
          .maxFontScale(1.2)
      }
      .width('100%')
      .height(60)
      .padding({ left: 18, right: 18 })
      .backgroundColor(this.pressedRow === 'plain:' + title ? Light.pressed : 0x00000000)
      .onTouch((event: TouchEvent) => {
        this.trackRowPress('plain:' + title, event);
      })
      .accessibilityText(title + '，' + actionOf())
      .onClick(() => {
        this.releaseRowPress();
        onTap();
      })
    }
    .width('100%')
  }

  /** 开关行：整行可点，开关只作视觉呈现（状态从闭包实时读），版式与 plainRow 一致 */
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
            .fontSize(15)
            .fontWeight(600)
            .letterSpacing(-0.1)
            .fontColor(C.paper)
            .maxLines(1)
            .maxFontScale(1.2)
          Text(subOf())
            .fontSize(12.5)
            .fontColor(C.muted)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .maxFontScale(1.2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        SettingsSwitchPill({ isOn: isOnOf() })
      }
      .width('100%')
      .height(60)
      .padding({ left: 18, right: 18 })
      .backgroundColor(this.pressedRow === 'switch:' + title ? Light.pressed : 0x00000000)
      .onTouch((event: TouchEvent) => {
        this.trackRowPress('switch:' + title, event);
      })
      .accessibilityText(title + '，' + (isOnOf() ? '已开启' : '已关闭'))
      .onClick(() => {
        this.releaseRowPress();
        onTap();
      })
    }
    .width('100%')
  }

  /**
   * 关于入口行：版本读数（朱砂等宽）+ chevron，进关于页看更新与合规。
   * 版本是这行最有用的信息，因此与标题同排在右侧读数区，而不是埋在副标里。
   */
  @Builder
  aboutEntryRow() {
    Row({ space: 12 }) {
      Column({ space: 4 }) {
        Text('关于')
          .fontSize(15)
          .fontWeight(600)
          .letterSpacing(-0.1)
          .fontColor(C.paper)
          .maxLines(1)
          .maxFontScale(1.2)
        Text('每日大赛 for HarmonyOS')
          .fontSize(12.5)
          .fontColor(C.muted)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .maxFontScale(1.2)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text('v' + SiteConfig.APP_VERSION)
        .fontSize(13)
        .fontWeight(700)
        .fontFeature('"tnum" 1')
        .fontColor(Light.flameTintInk)
        .maxLines(1)
        .maxFontScale(1.2)

      SymIcon({ glyph: $r('sys.symbol.chevron_right'), glyphSize: 16, glyphColor: '#5B5B63', glyphWeight: 500 })
    }
    .width('100%')
    .height(64)
    .padding({ left: 18, right: 16 })
    .backgroundColor(this.pressedRow === 'about' ? Light.pressed : 0x00000000)
    .onTouch((event: TouchEvent) => {
      this.trackRowPress('about', event);
    })
    .accessibilityText('关于，当前版本 v' + SiteConfig.APP_VERSION)
    .onClick(() => {
      this.releaseRowPress();
      Nav.push('about', new Object());
    })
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
        Text('当前线路')
          .fontSize(12.5)
          .fontColor(C.muted)
          .maxLines(1)
          .maxFontScale(1.2)
        Text(this.displayBase().replace('https://', ''))
          .fontSize(17)
          .fontWeight(700)
          .fontFeature('"tnum" 1')
          .fontColor(C.paper)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .maxFontScale(1.2)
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
            .fontSize(12)
            .fontWeight(700)
            .fontColor(Light.flameTintInk)
            .maxFontScale(1.2)
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)
        .padding({ left: 9, right: 10, top: 4, bottom: 4 })
        .backgroundColor(Light.flameTintBg)
        .border({ width: 1, color: Light.glassLine })
        .borderRadius(C.pill)

        Text(this.probing ? '检测中' : '检测')
          .fontSize(13)
          .fontWeight(600)
          .fontColor(C.paper)
          .maxFontScale(1.2)
          .padding({ left: 8, top: 16, bottom: 16 })
          .accessibilityText('检测全部线路')
          .onClick(() => {
            this.probeAll();
          })
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(74)
    .padding({ left: 18, right: 18 })
    .accessibilityText('当前线路，' + this.displayBase().replace('https://', ''))
  }

  /** 备用线路单条：副文案是上一轮探测结果，非当前项可「切换」 */
  @Builder
  mirrorRow(url: string) {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Text(url.replace('https://', ''))
          .fontSize(15)
          .fontWeight(600)
          .letterSpacing(-0.1)
          .fontColor(this.displayBase() === url ? C.paper : C.paperSoft)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .maxFontScale(1.2)
        Text(this.latencyOf(url))
          .fontSize(12.5)
          .letterSpacing(0.02)
          .fontColor(C.faint)
          .maxLines(1)
          .maxFontScale(1.2)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .padding({ left: 12 })

      if (this.displayBase() === url) {
        Row({ space: 5 }) {
          Row()
            .width(6)
            .height(6)
            .borderRadius(3)
            .backgroundColor(C.flame)
          Text('当前')
            .fontSize(12)
            .fontWeight(700)
            .fontColor(Light.flameTintInk)
            .maxFontScale(1.2)
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)
        .padding({ left: 9, right: 10, top: 4, bottom: 4 })
        .backgroundColor(Light.flameTintBg)
        .border({ width: 1, color: Light.glassLine })
        .borderRadius(C.pill)
      } else {
        Text('切换')
          .fontSize(13)
          .fontWeight(600)
          .fontColor(C.paper)
          .maxFontScale(1.2)
          .padding({ left: 8, top: 15, bottom: 15 })
          .accessibilityText('切换到 ' + url.replace('https://', ''))
          .onClick(() => {
            this.switchLine(url);
          })
      }
    }
    .width('100%')
    .height(60)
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
            .fontSize(15)
            .fontWeight(600)
            .letterSpacing(-0.1)
            .fontColor(C.paper)
            .maxLines(1)
            .maxFontScale(1.2)
          Text(this.customExpanded ? '浏览器能直接打开的域名' : '手动填写站点域名')
            .fontSize(12.5)
            .letterSpacing(0.02)
            .fontColor(C.faint)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .maxFontScale(1.2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.customExpanded ? '收起' : '填写')
          .fontSize(13)
          .fontWeight(600)
          .fontColor(C.paper)
          .maxFontScale(1.2)
      }
      .width('100%')
      .height(60)
      .padding({ left: 18, right: 18 })
      .accessibilityText('自定义线路，手动填写站点域名')
      .onClick(() => {
        this.customExpanded = !this.customExpanded;
      })

      if (this.customExpanded) {
        Column({ space: 8 }) {
          TextInput({ text: this.customLine, placeholder: 'https://example.com' })
            .width('100%')
            .height(48)
            .fontSize(13)
            .fontColor(C.paper)
            .placeholderColor(C.faint)
            .backgroundColor(Light.glassInput)
            .borderRadius(14)
            .border({ width: 1, color: Light.glassLine })
            .padding({ left: 12, right: 12 })
            .onChange((v: string) => {
              this.customLine = v;
            })

          Row({ space: 8 }) {
            Blank()
            Text('清除')
              .fontSize(13)
              .fontWeight(600)
              .fontColor(Light.warnInk)
              .maxFontScale(1.2)
              .padding({ left: 10, right: 10, top: 12, bottom: 12 })
              .accessibilityText('清除自定义线路')
              .onClick(() => {
                this.customLine = '';
                Store.setCustomLine('').then(() => {
                  SiteService.resetSession();
                  this.getUIContext().getPromptAction().showToast({
                    message: '已清除自定义线路',
                    duration: 1600
                  });
                });
              })
            Text('保存')
              .fontSize(13)
              .fontWeight(600)
              .fontColor(C.paper)
              .maxFontScale(1.2)
              .padding({ left: 10, right: 2, top: 12, bottom: 12 })
              .accessibilityText('保存自定义线路')
              .onClick(() => {
                let v: string = this.customLine.trim();
                if (v.length > 0 && !v.startsWith('http')) {
                  v = 'https://' + v;
                }
                Store.setCustomLine(v).then(() => {
                  SiteService.resetSession();
                  this.getUIContext().getPromptAction().showToast({
                    message: v.length > 0 ? '已优先使用自定义线路' : '已清除自定义线路',
                    duration: 1800
                  });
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
          .fontSize(15)
          .fontWeight(600)
          .letterSpacing(-0.1)
          .fontColor(C.paper)
          .maxLines(1)
          .maxFontScale(1.2)
        Text(this.routeSub())
          .fontSize(12.5)
          .letterSpacing(0.02)
          .fontColor(C.faint)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .maxFontScale(1.2)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Row({ space: 8 }) {
        Text('重解析')
          .fontSize(13)
          .fontWeight(600)
          .fontColor(C.paper)
          .maxFontScale(1.2)
          .padding({ top: 15, bottom: 15 })
          .accessibilityText('重新解析线路')
          .onClick(() => {
            this.reprobeRoute();
          })
        Text('清除')
          .fontSize(13)
          .fontWeight(600)
          .fontColor(Light.warnInk)
          .maxFontScale(1.2)
          .padding({ left: 2, top: 15, bottom: 15 })
          .accessibilityText('清除线路缓存')
          .onClick(() => {
            this.clearRouteCache();
          })
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(60)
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
          .fontSize(13)
          .fontColor(C.paper)
          .placeholderColor(C.faint)
          .backgroundColor(Light.glassInput)
          .borderRadius(14)
            .border({ width: 1, color: Light.glassLine })
          .padding({ left: 12, right: 12 })
          .onChange((v: string) => {
            this.proxyHost = v;
          })
        TextInput({ text: this.proxyPort.toString(), placeholder: '7890' })
          .layoutWeight(1)
          .height(48)
          .fontSize(13)
          .fontColor(C.paper)
          .placeholderColor(C.faint)
          .backgroundColor(Light.glassInput)
          .borderRadius(14)
            .border({ width: 1, color: Light.glassLine })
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
          .fontSize(13)
          .fontWeight(600)
          .fontColor(C.paper)
          .maxFontScale(1.2)
          .padding({ left: 10, right: 2, top: 12, bottom: 12 })
          .accessibilityText('保存代理设置')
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

  // ======================= 数据 =======================

  /** 离线缓存单条：标题 + 体积 + 「删除」（危险动作只做文字层级） */
  @Builder
  offlineItemRow(entry: OfflineEntry) {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Text(entry.title.length > 0 ? entry.title : '未命名内容')
          .fontSize(15)
          .fontWeight(600)
          .letterSpacing(-0.1)
          .fontColor(C.paperSoft)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .maxFontScale(1.2)
        Text((entry.size / 1048576).toFixed(1) + ' MB')
          .fontSize(12.5)
          .letterSpacing(0.02)
          .fontColor(C.faint)
          .maxLines(1)
          .maxFontScale(1.2)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .padding({ left: 12 })

      Text('删除')
        .fontSize(13)
        .fontWeight(600)
        .fontColor(Light.warnInk)
        .maxFontScale(1.2)
        .padding({ left: 8, top: 15, bottom: 15 })
        .accessibilityText('删除离线缓存：' + (entry.title.length > 0 ? entry.title : '未命名内容'))
        .onClick(() => {
          OfflineService.remove(entry.id);
          this.offlineList = OfflineService.entries();
        })
    }
    .width('100%')
    .height(60)
    .padding({ left: 18, right: 18 })
    .border({ width: { top: 1 }, color: { top: SETTINGS_ROW_DIVIDER } })
  }
}


/** routerMap 入口 */
@Builder
export function SettingsBuilder(name: string, param: Object) {
  SettingsPage()
}
