import { C, Light, T } from '../common/Theme';
import { Layout } from '../common/Layout';
import { PageResult, PostItem, ShortVideoItem } from '../model/Models';
import { FeedService } from '../service/FeedService';
import { SiteService } from '../service/SiteService';
import { ShortVideoCard } from './ShortVideoCard';
import { SymIcon } from './SymIcon';

/** 当前项之后至少再备好的可播放条数：驱动"当前 + 相邻预加载"的缓存池 */
const SHORT_VIDEO_AHEAD: number = 3;
/** 候选队列低于该值提前拉起下一页列表 */
const SHORT_VIDEO_CANDIDATE_LOW: number = 4;
/** 连续扫描到非视频内容的容忍上限，避免无视频站点无限请求详情页 */
const SHORT_VIDEO_SCAN_CAP: number = 24;
/** 重试按钮最小高度（vp）：保证触控热区 */
const RETRY_BUTTON_HEIGHT: number = 48;

/**
 * 把网络层的原始异常文案（含英文系统错误，如 Operation timeout）转换为面向用户的中文提示。
 * 无法识别时保留原文，避免吞掉诊断信息。
 */
function friendlyLoadError(raw: string): string {
  const lower: string = raw.toLowerCase();
  if (lower.length === 0) {
    return '内容加载失败，请稍后重试';
  }
  if (lower.indexOf('timeout') >= 0 || lower.indexOf('超时') >= 0 || lower.indexOf('2300028') >= 0) {
    return '网络连接超时，请检查网络后重试';
  }
  if (lower.indexOf('resolve') >= 0 || lower.indexOf('2300006') >= 0) {
    return '无法解析站点地址，请检查网络或切换线路';
  }
  if (lower.indexOf('connect') >= 0 || lower.indexOf('refused') >= 0 || lower.indexOf('2300007') >= 0) {
    return '站点连接失败，请检查网络或切换线路';
  }
  if (lower.indexOf('ssl') >= 0 || lower.indexOf('tls') >= 0 || lower.indexOf('certificate') >= 0) {
    return '安全连接失败，请检查网络或切换线路';
  }
  if (raw.indexOf('HTTP ') === 0) {
    return '站点服务暂时不可用（' + raw + '），请稍后重试';
  }
  return raw;
}

/** 短视频流 LazyForEach 数据源：只存已确认带视频的条目，按业务 ID 增删。 */
class ShortVideoSource implements IDataSource {
  private rows: ShortVideoItem[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.rows.length;
  }

  getData(index: number): ShortVideoItem {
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

  length(): number {
    return this.rows.length;
  }

  clear(): void {
    if (this.rows.length === 0) {
      return;
    }
    this.rows = [];
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }

  /** 逐条 onDataAdd，避免整表重建导致 Swiper 跳回首页 */
  appendItem(item: ShortVideoItem): void {
    const index: number = this.rows.length;
    this.rows.push(item);
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataAdd(index);
    }
  }
}

/**
 * 短视频流页签（竖向全屏短视频流）：
 * - Swiper 竖向滑动 + LazyForEach 懒加载 + cachedCount(1) 预创建相邻卡片；
 * - onAnimationStart 在动效开始即更新 curIndex（动效与起播并行），仅当前项播放；
 * - 卡片池中的相邻视频各自持有 XComponent + AVPlayer，进入缓存即静默 prepare；
 * - 数据源先取列表页候选，再逐条解析详情 m3u8，跳过图集/无视频内容后追加，接近末尾自动续页。
 */
@Component
export struct ShortVideoTab {
  /** 当前主 Tab 索引（Index 写入 AppStorage）：短视频流在中间，索引为 2 */
  @StorageProp('mainTabIndex') @Watch('onActiveChanged') mainTabIndex: number = 0;
  /** HdsNavigation 根内容是否可见：进入详情等上层路由时暂停播放 */
  @StorageProp('mainNavBarVisible') @Watch('onActiveChanged') mainNavBarVisible: boolean = true;
  @StorageProp('topAvoid') topAvoid: number = 0;
  @StorageProp('bottomAvoid') bottomAvoid: number = 0;
  /** 窗口级宽屏标志：侧栏模式已无底部悬浮栏，操作栏只留底部避让 + 呼吸间距 */
  @StorageProp('wideLayout') wideLayout: boolean = false;
  @State curIndex: number = 0;
  @State feedCount: number = 0;
  @State muted: boolean = false;
  @State firstLoading: boolean = false;
  @State loadError: string = '';
  /** 原始错误文案（与友好提示不同时展示，便于排查） */
  @State loadErrorDetail: string = '';
  @State emptyHint: boolean = false;
  @State moreError: string = '';
  /** 平板（≥720vp）：竖屏视频收进居中竖列，横屏时不再把 9:16 内容裁成满屏 */
  @State tabletColumn: boolean = false;

  private source: ShortVideoSource = new ShortVideoSource();
  private swiper: SwiperController = new SwiperController();
  private candidates: PostItem[] = [];
  private candidateIds: Set<string> = new Set<string>();
  private nextCandidate: number = 0;
  private listPage: number = 0;
  private listHasMore: boolean = true;
  private listPromise: Promise<boolean> | null = null;
  private pumping: boolean = false;
  private scanCount: number = 0;
  /** 数据代次：重新开始/销毁后让在途请求的回调全部失效 */
  private gen: number = 0;
  private loadingStarted: boolean = false;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    if (this.isActive()) {
      this.beginFeed();
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.gen++;
  }

  private beginFeed(): void {
    if (this.loadingStarted) {
      return;
    }
    this.loadingStarted = true;
    this.resetFeed();
    this.pump();
  }

  onActiveChanged(): void {
    if (this.disposed || !this.isActive()) {
      return;
    }
    if (!this.loadingStarted) {
      this.loadingStarted = true;
      this.resetFeed();
    }
    this.pump();
  }

  private resetFeed(): void {
    this.gen++;
    this.source.clear();
    this.candidates = [];
    this.candidateIds = new Set<string>();
    this.nextCandidate = 0;
    this.listPage = 0;
    this.listHasMore = true;
    this.listPromise = null;
    this.pumping = false;
    this.scanCount = 0;
    this.curIndex = 0;
    this.feedCount = 0;
    this.firstLoading = true;
    this.loadError = '';
    this.loadErrorDetail = '';
    this.emptyHint = false;
    this.moreError = '';
    try {
      this.swiper.changeIndex(0, false);
    } catch (e) {
    }
  }

  // ---------------------------------------------------------------------------
  // 数据：列表候选 → 详情视频地址 → 可播条目
  // ---------------------------------------------------------------------------

  private loadNextListPage(gen: number): Promise<boolean> {
    if (this.listPromise !== null) {
      return this.listPromise;
    }
    if (!this.listHasMore) {
      return Promise.resolve(true);
    }
    const task: Promise<boolean> = this.fetchListPage(gen);
    this.listPromise = task;
    task.then((): void => {
      if (this.listPromise === task) {
        this.listPromise = null;
      }
    }, (): void => {
      if (this.listPromise === task) {
        this.listPromise = null;
      }
    });
    return task;
  }

  private async fetchListPage(gen: number): Promise<boolean> {
    const page: number = this.listPage + 1;
    try {
      const res: PageResult = await FeedService.loadHome(page);
      if (gen !== this.gen) {
        return false;
      }
      this.listPage = page;
      this.listHasMore = res.hasMore;
      for (let i = 0; i < res.items.length; i++) {
        const it: PostItem = res.items[i];
        if (!this.candidateIds.has(it.id)) {
          this.candidateIds.add(it.id);
          this.candidates.push(it);
        }
      }
      if (res.items.length === 0) {
        this.listHasMore = false;
      }
      return true;
    } catch (e) {
      if (gen !== this.gen) {
        return false;
      }
      const msg: string = (e as Error).message;
      this.reportLoadError(msg.length > 0 ? msg : '内容加载失败，请重试');
      return false;
    }
  }

  private reportLoadError(msg: string): void {
    const friendly: string = friendlyLoadError(msg);
    if (this.feedCount === 0) {
      this.firstLoading = false;
      this.loadError = friendly;
      this.loadErrorDetail = msg.length > 0 && msg !== friendly ? msg : '';
    } else {
      this.moreError = '下一条加载失败 · 点击重试';
    }
  }

  /**
   * 补货泵：保持当前项之后至少 SHORT_VIDEO_AHEAD 条可播视频。
   * 候选不足先拉下一页；每条候选实时解析详情视频地址，无视频则跳过继续，
   * 解析失败停在当前候选（下次重试同一条）；连续无视频达到上限则停下给出提示。
   */
  private async pump(): Promise<void> {
    if (this.pumping || this.disposed || !this.loadingStarted || !this.isActive()) {
      return;
    }
    this.pumping = true;
    const gen: number = this.gen;
    try {
      while (gen === this.gen && this.isActive() && this.feedCount - 1 - this.curIndex < SHORT_VIDEO_AHEAD) {
        if (this.nextCandidate >= this.candidates.length) {
          if (!this.listHasMore) {
            break;
          }
          const ok: boolean = await this.loadNextListPage(gen);
          if (gen !== this.gen || !ok) {
            return;
          }
          if (this.nextCandidate >= this.candidates.length) {
            if (!this.listHasMore) {
              break;
            }
            // 该页全是已见条目：继续拉下一页，绝不空转
            if (!this.isActive()) {
              return;
            }
            continue;
          }
        }
        // 候选偏低：提前预取下一页列表（失败由 pump 自己的重试路径兜底）
        if (this.listHasMore && this.listPromise === null &&
          this.candidates.length - this.nextCandidate <= SHORT_VIDEO_CANDIDATE_LOW) {
          this.loadNextListPage(gen);
        }
        const candidate: PostItem = this.candidates[this.nextCandidate];
        let urls: string[] = [];
        try {
          urls = await SiteService.loadVideoUrls(candidate.url);
        } catch (e) {
          if (gen !== this.gen) {
            return;
          }
          const msg: string = (e as Error).message;
          this.reportLoadError(msg.length > 0 ? msg : '视频加载失败');
          return;
        }
        if (gen !== this.gen) {
          return;
        }
        this.nextCandidate++;
        this.moreError = '';
        if (urls.length > 0) {
          this.scanCount = 0;
          this.source.appendItem(ShortVideoItem.fromPost(candidate, urls[0], urls.length));
          this.feedCount = this.source.length();
          this.firstLoading = false;
          this.emptyHint = false;
          this.loadError = '';
          this.loadErrorDetail = '';
        } else {
          this.scanCount++;
          if (this.scanCount >= SHORT_VIDEO_SCAN_CAP) {
            if (this.feedCount === 0) {
              this.firstLoading = false;
              this.emptyHint = true;
            } else {
              this.moreError = '暂未找到更多视频 · 点击重试';
            }
            return;
          }
        }
      }
      if (gen === this.gen && this.feedCount === 0 && !this.listHasMore &&
        this.nextCandidate >= this.candidates.length) {
        this.firstLoading = false;
        this.emptyHint = true;
      }
    } catch (e) {
      if (gen === this.gen) {
        const msg: string = (e as Error).message;
        this.reportLoadError(msg.length > 0 ? msg : '加载失败，请重试');
      }
    } finally {
      if (gen === this.gen) {
        this.pumping = false;
      }
    }
  }

  /** 重试：保留已解析进度，从停下的候选/下一页继续（不清空已可播条目） */
  private retryFeed(): void {
    if (this.feedCount === 0) {
      this.firstLoading = true;
    }
    this.loadError = '';
    this.loadErrorDetail = '';
    this.emptyHint = false;
    this.moreError = '';
    this.scanCount = 0;
    this.pump();
  }

  // ---------------------------------------------------------------------------
  // Swiper 索引
  // ---------------------------------------------------------------------------

  private applySwiperIndex(index: number): void {
    if (index < 0 || (this.feedCount > 0 && index >= this.feedCount)) {
      return;
    }
    if (this.curIndex !== index) {
      this.curIndex = index;
    }
    this.pump();
  }

  /** 短视频流处于前台：当前主 Tab 为视频页签，且没有详情等上层路由覆盖 */
  private isActive(): boolean {
    return this.mainTabIndex === 2 && this.mainNavBarVisible;
  }

  private bottomClearance(): number {
    // 窄屏：悬浮页签栏高 56vp + 底部避让（导航指示条/三键导航）+ 呼吸间距；
    // 宽屏侧栏模式：没有底部悬浮栏，只留底部避让 + Layout.railBottomClearance。
    const chrome: number = this.wideLayout ? Layout.railBottomClearance : 56 + 14;
    return this.getUIContext().px2vp(this.bottomAvoid) + chrome;
  }

  private topInset(): number {
    return this.getUIContext().px2vp(this.topAvoid);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.feedCount > 0) {
        Swiper(this.swiper) {
          LazyForEach(this.source, (item: ShortVideoItem, index: number) => {
            ShortVideoCard({
              itemId: item.id,
              itemUrl: item.url,
              videoUrl: item.videoUrl,
              coverUrl: item.cover,
              title: item.title,
              author: item.author,
              dateText: item.dateText,
              categories: item.categories,
              videoCount: item.videoCount,
              index: index,
              total: this.feedCount,
              curIndex: this.curIndex,
              active: this.mainTabIndex === 2 && this.mainNavBarVisible,
              muted: this.muted,
              bottomClearance: this.bottomClearance(),
              onToggleMute: (): void => {
                this.muted = !this.muted;
              }
            })
          }, (item: ShortVideoItem) => item.id)
        }
        .vertical(true)
        .indicator(false)
        .loop(false)
        .cachedCount(1)
        .duration(300)
        .curve(Curve.Ease)
        .width(this.tabletColumn ? Layout.shortVideoWidth : '100%')
        .height('100%')
        .backgroundColor(Color.Black)
        .onAnimationStart((_index: number, targetIndex: number, _extraInfo: SwiperAnimationEvent): void => {
          // 动效开始即更新当前索引：新视频起播与转场动画并行
          this.applySwiperIndex(targetIndex);
        })
        .onChange((index: number): void => {
          this.applySwiperIndex(index);
        })
      } else if (this.firstLoading) {
        this.loadingView()
      } else {
        this.emptyView()
      }

      if (this.feedCount > 0 && this.moreError.length > 0) {
        this.moreErrorPill()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Black)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const width: number = Number(newArea.width);
      if (width > 0) {
        this.tabletColumn = Layout.isMedium(width);
      }
    })
  }

  @Builder
  loadingView() {
    Column({ space: 14 }) {
      LoadingProgress()
        .width(40)
        .height(40)
        .color(C.flame)
      Text('短视频')
        .fontSize(C.fsTitle)
        .fontWeight(800)
        .fontColor(C.paper)
      Text('正在准备短视频…')
        .fontSize(C.fsSub)
        .fontColor(C.muted)
      Text('正在选择可用线路并解析视频，网络较慢时请稍候')
        .fontSize(C.fsKicker)
        .fontColor(C.faint)
        .textAlign(TextAlign.Center)
        .padding({ left: 40, right: 40 })
      Text('SHORT VIDEO')
        .fontSize(C.fsKicker)
        .fontWeight(700)
        .letterSpacing(T.trackKicker)
        .fontColor(C.faint)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding({ bottom: Light.tabFloatClearance })
  }

  @Builder
  emptyView() {
    Column({ space: 14 }) {
      // 状态徽标：失败用警示色信息图标，空态用兜底片源图标
      Stack() {
        SymIcon({
          glyph: this.emptyHint ? $r('sys.symbol.rectangle_portrait') : $r('sys.symbol.info_circle'),
          glyphSize: 30,
          glyphColor: this.emptyHint ? C.muted : C.warn,
          glyphWeight: 600
        })
      }
      .width(68)
      .height(68)
      .borderRadius(C.pill)
      .backgroundColor(Light.videoGlass)
      .border({ width: 1, color: Light.videoGlassLine })
      .margin({ bottom: 4 })

      Text(this.emptyHint ? '暂时没有可播放的视频' : '视频流加载失败')
        .fontSize(C.fsBody)
        .fontWeight(700)
        .fontColor(C.paper)
        .textAlign(TextAlign.Center)
      if (this.loadError.length > 0) {
        Text(this.loadError)
          .fontSize(C.fsSub)
          .fontColor(C.paperSoft)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(TextAlign.Center)
          .padding({ left: 36, right: 36 })
      }
      if (this.loadErrorDetail.length > 0) {
        Text('错误详情：' + this.loadErrorDetail)
          .fontSize(C.fsKicker)
          .fontColor(C.faint)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(TextAlign.Center)
          .padding({ left: 36, right: 36 })
      }
      if (this.loadError.length > 0) {
        Text('若网络被拦截，可到「设置 → 线路」重新解析或配置代理')
          .fontSize(C.fsKicker)
          .fontColor(C.warn)
          .textAlign(TextAlign.Center)
          .padding({ left: 30, right: 30 })
      }
      Text('重新加载')
        .fontSize(C.fsSub)
        .fontWeight(700)
        .fontColor(C.onFlame)
        .height(RETRY_BUTTON_HEIGHT)
        .padding({ left: 28, right: 28 })
        .backgroundColor(C.flame)
        .borderRadius(C.pill)
        .margin({ top: 8 })
        .textAlign(TextAlign.Center)
        .accessibilityText('重新加载视频流')
        .onClick(() => {
          this.retryFeed();
        })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding({ bottom: Light.tabFloatClearance })
  }

  @Builder
  moreErrorPill() {
    Column() {
      Row({ space: 6 }) {
        SymIcon({ glyph: $r('sys.symbol.arrow_clockwise'), glyphSize: 13, glyphColor: C.paper, glyphWeight: 600 })
        Text(this.moreError)
          .fontSize(C.fsSub)
          .fontWeight(600)
          .fontColor(C.paper)
          .maxLines(1)
      }
      .height(36)
      .padding({ left: 14, right: 14 })
      .backgroundColor(0xCC1C1C21)
      .border({ width: 1, color: C.line })
      .borderRadius(C.pill)
      .accessibilityText('下一条加载失败，点击重试')
      .onClick(() => {
        this.retryFeed();
      })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Start)
    .alignItems(HorizontalAlign.Center)
    .padding({ top: this.topInset() + 64 })
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
