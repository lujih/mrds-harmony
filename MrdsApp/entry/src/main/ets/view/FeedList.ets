import { display } from '@kit.ArkUI';
import { C, Fmt, T, clockNow } from '../common/Theme';
import { Layout } from '../common/Layout';
import { PageResult, PostItem } from '../model/Models';
import { Nav } from '../service/Nav';
import { SiteService } from '../service/SiteService';
import { FeedService } from '../service/FeedService';
import { DomainResolver } from '../service/DomainResolver';
import { Diag } from '../service/Diag';
import { PostHero, PostRow, SectionHead } from './PostCard';

/**
 * 通用信息流：首页 / 分类 / 搜索复用同一套分页、下拉刷新与加载更多逻辑。
 * 首条走头条卡（4:5），其余走行卡；每屏信息密度 5–6 条。
 */
/** 信息流行的 LazyForEach 数据源：只保留“最新”以下的行，头条单独渲染 */
class FeedRowsSource implements IDataSource {
  private rows: PostItem[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.rows.length;
  }

  getData(index: number): PostItem {
    return this.rows[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const i: number = this.listeners.indexOf(listener);
    if (i >= 0) {
      this.listeners.splice(i, 1);
    }
  }

  setRows(rows: PostItem[]): void {
    this.rows = rows;
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }

  /** 只追加新行：逐条 onDataAdd，避免整表重建与滚动跳动 */
  appendRows(rows: PostItem[]): void {
    if (rows.length === 0) {
      return;
    }
    const start: number = this.rows.length;
    for (let i = 0; i < rows.length; i++) {
      this.rows.push(rows[i]);
    }
    for (let l = 0; l < this.listeners.length; l++) {
      for (let i = start; i < this.rows.length; i++) {
        this.listeners[l].onDataAdd(i);
      }
    }
  }
}

@Component
export struct FeedList {
  @Prop @Watch('onQueryChanged') mode: string = 'home';
  @Prop @Watch('onQueryChanged') slug: string = '';
  @Prop @Watch('onQueryChanged') keyword: string = '';
  @Prop authorFilter: string = '';
  /**
   * 列表末尾附加净空（vp）：悬浮底栏场景下传入 Light.tabFloatClearance，
   * 让最后一行/加载尾巴能滚到玻璃栏上方停住；无底栏页面（列表页）保持 0。
   */
  @Prop bottomInset: number = 0;
  /**
   * 滚动绑定出口：父页拿到本组件的 List scroller 后传给 HdsNavDestination.bindToScrollable，
   * 标题栏滚动模糊（COMMON_BLUR）需要它感知列表滚动量。不传则不绑定。
   */
  bindScroller: (s: Scroller) => void = () => {
  };
  /** 穿透开关：true 时 List 不裁剪（clip false），内容可画到 MINI 标题栏下方（沉浸页开） */
  @Prop penetrateBar: boolean = false;
  /** 滚动偏移回调（vp）：父页据此驱动自绘顶栏的毛玻璃浮现；不传则不驱动 */
  onScrollY: (y: number) => void = () => {
  };
  @State items: PostItem[] = [];
  @State loading: boolean = false;
  @State refreshing: boolean = false;
  @State error: string = '';
  @State hasMore: boolean = true;
  @State inited: boolean = false;
  /** 宽屏（≥720vp，平板/折叠展开）时给内容加侧边留白，控制阅读宽度 */
  @State sidePad: number = 0;
  /**
   * 窗口级宽屏标志（Index 根列按窗口宽度 ≥1080vp 写入 AppStorage）：
   * 头条卡改横向、缩略图放大、骨架同步变形。不能按本组件宽度自判——
   * 侧栏出现后本组件宽度 = 窗口宽 − 96vp，1080–1175vp 窗口会误落入 medium。
   */
  @StorageProp('wideLayout') @Watch('onWideLayoutChanged') wide: boolean = false;
  /** 头条封面高度：手机 208；竖屏平板按 16:9 增高；宽屏横向卡固定 340 */
  @State heroH: number = 208;
  /** 最近一次成功刷新的时刻（HH:mm），不把渲染时刻冒充内容更新时间 */
  @State updatedAt: string = '';

  private page: number = 0;
  private rows: FeedRowsSource = new FeedRowsSource();
  private seq: number = 0;
  private pageActive: boolean = true;
  /** 当前一轮列表已接纳的帖子 ID；跨页及页内重复都在合并前过滤，保证列表 key 唯一 */
  private seenIds: Set<string> = new Set<string>();
  /** 上一次生效的 mode|slug|keyword，用来把「首页频道胶囊」的连续切换去重（同一个组合只拉一次） */
  private lastKey: string = '';
  /** 最近一次 onAreaChange 上报的内容区宽度：宽屏标志变化时用它重算留白与头条高度 */
  private lastAreaWidth: number = 0;
  scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.pageActive = true;
    this.bindScroller(this.scroller);
    this.applyWideLayout();
    this.lastKey = this.mode + '|' + this.slug + '|' + this.keyword;
    this.reload();
  }

  aboutToDisappear(): void {
    this.pageActive = false;
  }

  private applyWideLayout(): void {
    try {
      // 初始种子按「窗口口径」估计内容区宽度：宽屏带 96vp 侧栏，窄屏/手机为整窗。
      // 真实宽度仍以 onAreaChange 为准；这里避免侧栏模式下首帧把 96vp 误算进居中留白。
      const storedWin: number | undefined = AppStorage.get<number>('windowWidthVp');
      const winW: number = storedWin !== undefined && storedWin > 0
        ? storedWin
        : this.getUIContext().px2vp(display.getDefaultDisplaySync().width);
      const contentW: number = this.wide ? Math.max(0, winW - Layout.navRailWidth) : winW;
      this.applyLayoutFor(contentW);
    } catch (e) {
      this.sidePad = 0;
      this.heroH = 208;
    }
  }

  private applyLayoutFor(width: number): void {
    this.lastAreaWidth = width;
    this.sidePad = Layout.browseSidePad(width, this.wide);
    this.heroH = Layout.heroHeightFor(width, this.wide);
  }

  /** 窗口跨过 1080vp 断点时（Index 更新 wideLayout）即使内容区宽度未变也要重算排版。 */
  private onWideLayoutChanged(): void {
    if (this.lastAreaWidth > 0) {
      this.applyLayoutFor(this.lastAreaWidth);
    }
  }

  /**
   * mode / slug / keyword 任一变化都会触发；用组合键去重，
   * 避免首页「全部 ↔ 某频道」切换时同一次刷新被触发两次。
   */
  onQueryChanged(): void {
    const key: string = this.mode + '|' + this.slug + '|' + this.keyword;
    if (key === this.lastKey) {
      return;
    }
    this.lastKey = key;
    this.reload();
  }

  /** 外部（切换分类）调用 */
  refreshAll(): void {
    this.reload();
  }

  private clearResults(): void {
    this.seenIds.clear();
    this.rows.setRows([]);
    this.items = [];
  }

  private async reload(): Promise<void> {
    // 换频道 / 换关键词后回到列表顶部，避免停在上一组的滚动位置
    try {
      this.scroller.scrollToIndex(0);
    } catch (e) {
    }
    this.page = 0;
    this.hasMore = true;
    this.seq++;
    // 旧请求可能仍在途：先失效旧 token 并清空旧行/旧去重集，旧响应回来也不会再写数据。
    this.loading = false;
    this.error = '';
    this.clearResults();
    if (this.mode === 'search' && this.keyword.trim().length === 0) {
      this.inited = true;
      this.hasMore = false;
      this.refreshing = false;
      return;
    }
    await this.fetchNext(this.seq, true);
  }

  private async loadMore(): Promise<void> {
    if (this.loading || !this.hasMore) {
      return;
    }
    await this.fetchNext(this.seq, false);
  }

  private async fetchNext(token: number, reset: boolean): Promise<void> {
    // 分页加载需要去重；reload 走 reset 分支，允许打断旧请求
    if (!reset && this.loading) {
      return;
    }
    this.loading = true;
    const nextPage: number = this.page + 1;
    try {
      let res: PageResult;
      if (this.mode === 'category') {
        res = await FeedService.loadCategory(this.slug, nextPage);
      } else if (this.mode === 'search') {
        res = await FeedService.loadSearch(this.keyword, nextPage);
      } else {
        res = await FeedService.loadHome(nextPage);
      }
      if (token !== this.seq) {
        return;
      }
      this.page = nextPage;
      this.updatedAt = clockNow();
      if (reset) {
        // 新一轮覆盖结果前再次清空，避免旧行或旧 seen 残留影响首批合并。
        this.clearResults();
      }
      const filtered: PostItem[] = [];
      const filter: string = this.authorFilter;
      for (let i = 0; i < res.items.length; i++) {
        const item: PostItem = res.items[i];
        if ((filter.length === 0 || item.author === filter) && !this.seenIds.has(item.id)) {
          this.seenIds.add(item.id);
          filtered.push(item);
        }
      }
      const added: PostItem[] = filtered;
      const wasEmpty: boolean = this.items.length === 0;
      if (reset || this.items.length === 0) {
        this.items = filtered;
      } else {
        const merged: PostItem[] = this.items.slice(0);
        for (let i = 0; i < filtered.length; i++) {
          merged.push(filtered[i]);
        }
        this.items = merged;
      }
      this.hasMore = res.hasMore;
      this.error = '';
      this.syncRows(reset || wasEmpty, added);
      if (this.mode === 'home' && nextPage === 1 && this.items.length > 0) {
        Diag.firstContentReady();
      }
    } catch (e) {
      const err = e as Error;
      if (token === this.seq) {
        this.error = err.message.length > 0 ? err.message : '加载失败，请重试';
      }
    } finally {
      if (token === this.seq) {
        this.loading = false;
        this.refreshing = false;
        this.inited = true;
      }
    }
  }

  /** 列表行与 this.items 保持同步：reset=整表重建，追加=逐条 onDataAdd */
  private syncRows(reset: boolean, added: PostItem[]): void {
    if (reset) {
      this.rows.setRows(this.mode === 'search' ? this.items.slice(0) : this.rest());
      return;
    }
    if (this.mode === 'search') {
      this.rows.appendRows(added);
    } else {
      // 非搜索模式：首页第一条是头条，不进懒加载行
      const rows: PostItem[] = [];
      for (let i = 0; i < added.length; i++) {
        rows.push(added[i]);
      }
      this.rows.appendRows(this.items.length === added.length ? rows.slice(1) : rows);
    }
  }

  private rest(): PostItem[] {
    return this.items.length > 1 ? this.items.slice(1) : [];
  }

  build() {
    Column() {
      if (this.items.length === 0 && this.loading) {
        this.skeleton()
      } else if (this.items.length === 0 && !this.loading && this.inited) {
        this.emptyView()
      } else {
        Refresh({ refreshing: $$this.refreshing }) {
          List({ space: 0, scroller: this.scroller }) {
            if (this.mode !== 'search') {
              if (this.items.length > 0) {
                ListItem() {
                  PostHero({ item: this.items[0], wide: this.wide, heroHeight: this.heroH })
                }
                .padding({ top: 2 })
              }

              if (this.items.length > 1) {
                ListItem() {
                  SectionHead({
                    label: '最新',
                    sub: '已加载 ' + (this.items.length - 1).toString() + ' 条',
                    trailing: this.updatedAt.length > 0 ? '刷新于 ' + this.updatedAt : '',
                    wide: this.wide
                  })
                }
              }
            } else {
              ListItem() {
                SectionHead({
                  label: '搜索结果',
                  sub: '已加载 ' + this.items.length.toString() + ' 条',
                  trailing: '',
                  wide: this.wide
                })
              }
            }

            LazyForEach(this.rows, (item: PostItem) => {
              ListItem() {
                PostRow({ item: item }).reuseId('post-row')
              }
            }, (item: PostItem) => item.id)

            ListItem() {
              this.footerView()
            }

            // 底部留白做成列表项：List 的 padding 会把内容裁在 padding 边内，
            // 用尾项占位才能让最后一条内容完整滚出视口。
            ListItem() {
              Row()
                .width('100%')
                .height(32)
            }
          }
          .width('100%')
          .height('100%')
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
          .clip(!this.penetrateBar)
        .onDidScroll((_scrollOffsetX: number, scrollOffsetY: number) => {
            this.onScrollY(scrollOffsetY);
          })
          .onReachEnd(() => {
            this.loadMore();
          })
        }
        .onRefreshing(() => {
          this.reload();
        })
        .width('100%')
        .layoutWeight(1)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }
    }
    .width('100%')
    .layoutWeight(1)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const width: number = Number(newArea.width);
      if (width > 0) {
        this.applyLayoutFor(width);
      }
    })
  }

  @Builder
  errorActions() {
    // 三枚恢复动作在 320vp + 大字号下允许换行，命中区随字号增长且不低于 48vp。
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center }) {
      Text('设置网络代理')
        .fontSize(C.fsSub)
        .fontWeight(FontWeight.Medium)
        .fontColor(C.onFlame)
        .constraintSize({ minHeight: 48 })
        .textAlign(TextAlign.Center)
        .padding({ left: 18, right: 18, top: 12, bottom: 12 })
        .backgroundColor(C.flame)
        .borderRadius(C.pill)
        .margin({ right: 8, bottom: 8 })
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .onClick(() => {
          Nav.push('settings', new Object());
        })
      Text('重新解析线路')
        .fontSize(C.fsSub)
        .fontWeight(FontWeight.Medium)
        .fontColor(C.paper)
        .constraintSize({ minHeight: 48 })
        .textAlign(TextAlign.Center)
        .padding({ left: 18, right: 18, top: 12, bottom: 12 })
        .backgroundColor(C.surface)
        .border({ width: 1, color: C.lineStrong })
        .borderRadius(C.pill)
        .margin({ right: 8, bottom: 8 })
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .onClick(() => {
          SiteService.resetSession();
          DomainResolver.force((): boolean => this.pageActive).then((status: string): void => {
            if (!this.pageActive || status !== 'applied') {
              return;
            }
            this.fetchNext(this.seq, this.items.length === 0);
          }).catch((): void => {
          });
        })
      Text('重试')
        .fontSize(C.fsSub)
        .fontWeight(FontWeight.Medium)
        .fontColor(C.paper)
        .constraintSize({ minHeight: 48 })
        .textAlign(TextAlign.Center)
        .padding({ left: 18, right: 18, top: 12, bottom: 12 })
        .backgroundColor(C.surface)
        .border({ width: 1, color: C.lineStrong })
        .borderRadius(C.pill)
        .margin({ bottom: 8 })
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .onClick(() => {
          this.fetchNext(this.seq, this.items.length === 0);
        })
    }
    .width('100%')
    .margin({ top: 4 })
  }

  @Builder
  footerView() {
    Column() {
      if (this.loading) {
        Column({ space: 10 }) {
          LoadingProgress()
            .width(16)
            .height(16)
            .color(C.ember)
          Text('加载中')
            .fontSize(C.fsKicker)
            .letterSpacing(T.trackKicker)
            .fontColor(C.dim)
        }
        .width('100%')
        .padding({ top: 22, bottom: 22 })
      } else if (this.error.length > 0) {
        Column({ space: 10 }) {
          Row()
            .width('100%')
            .height(1)
            .backgroundColor(C.line)
            .margin({ bottom: 6 })
          Text('加载失败')
            .fontSize(C.fsMicro)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(T.trackKicker)
            .fontColor(C.flame)
          Text(this.error)
            .fontSize(C.fsSub)
            .fontColor(C.paper)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .textAlign(TextAlign.Center)
          Text('若网络被拦截，可到「设置 → 线路」重新解析或配置代理')
            .fontSize(C.fsKicker)
            .fontColor(C.dim)
            .textAlign(TextAlign.Center)
          this.errorActions()
        }
        .width('100%')
        .padding({ top: 18, bottom: 18 })
      } else if (!this.hasMore && this.items.length > 0) {
        Row({ space: 10 }) {
          Divider().color(C.rule).layoutWeight(1)
          Text('已全部加载')
            .fontSize(C.fsKicker)
            .letterSpacing(T.trackKicker)
            .fontColor(C.dim)
          Divider().color(C.rule).layoutWeight(1)
        }
        .width('100%')
        .padding({ top: 24, bottom: 28 })
      } else {
        Row()
          .height(12)
      }

      // 悬浮底栏净空垫在整个尾巴之后：状态行本身不动，只给滚动多留一截
      Row()
        .height(this.bottomInset)
    }
    .width('100%')
  }

  @Builder
  skeleton() {
    Column({ space: 16 }) {
      // 骨架形状与头条卡一致（208 封面 + 三行文字），加载完成时不跳版
      Column() {
        if (this.wide) {
          // 宽屏骨架对齐横向头条卡：左 6/11 封面块 + 右 5/11 三行文字
          Row() {
            Row()
              .layoutWeight(6)
              .height(this.heroH)
              .backgroundColor(C.raised)
            Column({ space: 10 }) {
              Row().width('92%').height(20).backgroundColor(C.raised)
              Row().width('72%').height(20).backgroundColor(C.raised)
              Row().width('46%').height(12).backgroundColor(C.raised)
            }
            .layoutWeight(5)
            .alignItems(HorizontalAlign.Start)
            .justifyContent(FlexAlign.Center)
            .padding({ left: 24, right: 24, top: 20, bottom: 20 })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        } else {
          Row()
            .width('100%')
            .height(this.heroH)
            .backgroundColor(C.raised)
          Column({ space: 8 }) {
            Row().width('34%').height(10).backgroundColor(C.raised)
            Row().width('86%').height(17).backgroundColor(C.raised)
            Row().width('52%').height(10).backgroundColor(C.raised)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 15, right: 15, top: 14, bottom: 15 })
        }
      }
      .width('100%')
      .backgroundColor(C.surface)
      .border({ width: 1, color: C.line })
      .borderRadius(C.radiusL)
      .clip(true)
      .margin({ top: 2 })

      // 骨架行数按大屏视口补齐到 5 行：加载态下半屏不再露出整片纯黑地面
      ForEach([1, 2, 3, 4, 5], (i: number) => {
        Row({ space: this.wide ? 16 : 12 }) {
          Row()
            .width(this.wide ? 84 : 64)
            .height(this.wide ? 84 : 64)
            .backgroundColor(C.raised)
            .borderRadius(C.radiusM)
          Column({ space: 8 }) {
            Row()
              .width('100%')
              .height(12)
              .backgroundColor(C.raised)
            Row()
              .width('62%')
              .height(12)
              .backgroundColor(C.raised)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding({ top: 8, bottom: 8 })
      }, (i: number) => 'skeleton-' + i.toString())
    }
    .width('100%')
    .layoutWeight(1)
    // 骨架屏与真实列表共用宽屏侧边留白，平板首屏不会一个贴边一个居中
    .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: 12 })
  }

  @Builder
  emptyView() {
    Column({ space: 12 }) {
      Text(this.error.length > 0 ? '内容加载失败' :
        (this.mode === 'search' ? '没有找到相关内容' :
          (this.mode === 'category' ? '这个频道还没有内容' : '本期还没有内容')))
        .fontSize(C.fsBody)
        .fontColor(C.paper)
        .textAlign(TextAlign.Center)
      if (this.error.length > 0) {
        Text(this.error)
          .fontSize(C.fsSub)
          .fontColor(C.faint)
          .maxLines(3)
          .padding({ left: 36, right: 36 })
          .textAlign(TextAlign.Center)
        Text('若网络被拦截，可到「设置 → 线路」重新解析或配置代理')
          .fontSize(C.fsKicker)
          .fontColor(C.warn)
          .padding({ left: 30, right: 30 })
          .textAlign(TextAlign.Center)
      }
      if (this.error.length > 0) {
        this.errorActions()
      } else {
        Text('重新加载')
          .fontSize(C.fsSub)
          .fontWeight(FontWeight.Medium)
          .fontColor(C.paper)
          .constraintSize({ minHeight: 48 })
          .textAlign(TextAlign.Center)
          .padding({ left: 20, right: 20, top: 12, bottom: 12 })
          .backgroundColor(C.surface)
          .border({ width: 1, color: C.lineStrong })
          .borderRadius(C.pill)
          .margin({ top: 8 })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .onClick(() => {
            this.reload();
          })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }
}
