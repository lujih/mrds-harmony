import { pasteboard } from '@kit.BasicServicesKit';
import { display } from '@kit.ArkUI';
import { vibrator } from '@kit.SensorServiceKit';
import { C, Light, T } from '../common/Theme';
import { Layout } from '../common/Layout';
import { CommentItem, PostItem } from '../model/Models';
import { DetailParams } from '../model/Nav';
import { CommentService } from '../service/CommentService';
import { Feedback } from '../service/Feedback';
import { Nav } from '../service/Nav';
import { Store } from '../service/Store';
import { SiteService } from '../service/SiteService';
import { PlayerEngine, PlayerPhase } from '../player/PlayerEngine';
import { NetImage } from './NetImage';
import { SymIcon } from './SymIcon';
import { CommentRow } from './CommentRow';

const FEED_BG: string = Light.videoGround;
const GLASS_DARK: string = Light.videoGlass;
const GLASS_BORDER: string = Light.videoGlassLine;
// 短视频画面亮度不可控（白墙、路面、灯牌），文字投影用 90% 黑 + 较紧半径，保证亮画面上仍可读
const TEXT_SHADOW: ShadowOptions = { radius: 8, color: Light.videoTextShadowColor, offsetX: 0, offsetY: 1 };
/** 评论弹层打开时横屏片源底边与弹层顶沿保留的间距（vp），避免画面贴边或被弹层压住 */
const SHEET_VIDEO_GAP: number = 12;
/** 非弹层横屏片源底边与底部信息/操作栏顶沿保留的间距（vp），保证操作栏不压到视频帧 */
const STAGE_OVERLAY_GAP: number = 12;
/** 顶部标题区高度估算（vp）：标题 + 副标题 + 间距，用于保证横屏视频上移后不顶到标题 */
const TOP_BAR_BLOCK: number = 40;
/** 底部信息/操作栏高度兜底（vp）：首帧尚未量到实际高度时使用，约等于默认字号下的右侧操作栏 */
const BOTTOM_ROW_FALLBACK_H: number = 258;
/** 「查看详情」触控热区高度（vp）：保证 ≥48vp，便于单手点按 */
const DETAIL_TOUCH_HEIGHT: number = 48;

/** 仅接收 XComponent 的 surface 生命周期，再交给本卡片的播放引擎。 */
class ShortVideoSurfaceController extends XComponentController {
  surfaceCreated: (surfaceId: string) => void = (surfaceId: string): void => {
  };
  surfaceDestroyed: (surfaceId: string) => void = (surfaceId: string): void => {
  };

  onSurfaceCreated(surfaceId: string): void {
    this.surfaceCreated(surfaceId);
  }

  onSurfaceDestroyed(surfaceId: string): void {
    this.surfaceDestroyed(surfaceId);
  }
}

/** 评论区数据源：弹层内 List + LazyForEach，加载/发布后整体刷新 */
class ShortVideoCommentSource implements IDataSource {
  private items: CommentItem[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): CommentItem {
    return this.items[index];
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

  setItems(items: CommentItem[]): void {
    this.items = items;
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }
}

/**
 * 短视频流单条视频卡片：
 * - 独立 XComponent surface + 独立 PlayerEngine（AVPlayer），进入缓存池即异步 prepare（autoPlay=false），
 *   只有 curIndex === index 且页签可见/前台时才 play()，其余卡片保持静默预加载；
 * - 上下滑由父级 Swiper 处理，卡片自身只接单击（暂停/继续）与双击（收藏 + 爱心爆闪）；
 * - 封面图在首帧起播前盖住视频层，避免切换黑屏；加载/缓冲/错误都给出明确反馈。
 */
@Component
export struct ShortVideoCard {
  /** 当前正在播放的索引（父级 Swiper 在 onAnimationStart 时更新） */
  @Prop @Watch('onCurIndexChanged') curIndex: number = -1;
  /** 页签是否处于前台（HdsTabs 切走或上层路由覆盖时为 false） */
  @Prop @Watch('onActiveChanged') active: boolean = false;
  /** 全局静音：跨卡片保持 */
  @Prop @Watch('onMutedChanged') muted: boolean = false;
  @Prop index: number = 0;
  @Prop total: number = 0;
  @Prop itemId: string = '';
  @Prop itemUrl: string = '';
  @Prop videoUrl: string = '';
  @Prop coverUrl: string = '';
  @Prop title: string = '';
  @Prop author: string = '';
  @Prop dateText: string = '';
  @Prop categories: string = '';
  @Prop videoCount: number = 1;
  @Prop bottomClearance: number = 84;

  onToggleMute: () => void = (): void => {
  };

  @StorageProp('topAvoid') topAvoid: number = 0;
  @StorageProp('showPrivacyMask') @Watch('onVisibilityChanged') privacyMask: boolean = false;
  @StorageProp('appForeground') @Watch('onVisibilityChanged') appForeground: boolean = true;
  @StorageProp('windowVisible') @Watch('onVisibilityChanged') windowVisible: boolean = true;
  @StorageProp('storeRev') @Watch('onStoreChanged') storeRev: number = 0;

  @State phase: string = PlayerPhase.LOADING;
  @State buffering: boolean = false;
  @State positionMs: number = 0;
  @State durationMs: number = 0;
  /** 已收到过 playing：首帧后隐藏封面，后续暂停也保留画面 */
  @State started: boolean = false;
  @State userPaused: boolean = false;
  @State errorMessage: string = '';
  @State isFav: boolean = false;
  @State sheetOpen: boolean = false;
  @State comments: CommentItem[] = [];
  @State commentsLoading: boolean = false;
  @State commentError: string = '';
  @State commentDraft: string = '';
  @State commentSending: boolean = false;
  @State heartVisible: boolean = false;
  @State heartX: number = 0;
  @State heartY: number = 0;
  @State heartScale: number = 0.4;
  @State heartOpacity: number = 1;
  /** 卡片实测尺寸（vp）：XComponent 按确定尺寸创建 surface，避免 Swiper 懒创建时按初始约束建出错误比例 */
  @State cardW: number = 0;
  @State cardH: number = 0;
  /** 片源宽高（AVPlayer 上报）：用于按视频真实比例计算播放面尺寸 */
  @State videoAspectW: number = 0;
  @State videoAspectH: number = 0;
  /** 底部信息/操作栏实测高度（vp）：横屏片源据此上移，避免操作栏压住画面 */
  @State bottomRowH: number = 0;

  private engine: PlayerEngine | null = null;
  private surfaceController: ShortVideoSurfaceController = new ShortVideoSurfaceController();
  private disposed: boolean = false;
  private autoRetried: boolean = false;
  /** 在线地址失效（常见为时效签名过期）后重新解析最新地址并重试一次的状态。 */
  private urlRefreshing: boolean = false;
  private urlRefreshed: boolean = false;
  private activeVideoUrl: string = '';
  private heartTimer: number = -1;
  private heartSeq: number = 0;
  private commentSeq: number = 0;
  private lastToggleAt: number = 0;
  private commentSource: ShortVideoCommentSource = new ShortVideoCommentSource();

  aboutToAppear(): void {
    this.disposed = false;
    this.isFav = this.itemId.length > 0 && Store.isFavorite(this.itemId);
    // XComponent 必须从首帧就渲染：Swiper 缓存区里的相邻卡片也要建立 surface 并提前 prepare；
    // 先给「当前窗口口径下的舞台尺寸」作为初始值，真实卡片尺寸仍由 onAreaChange 校正：
    // 侧栏宽屏下内容区 = 窗口 − 96vp，且舞台被 ShortVideoTab 收进 600vp 居中列，
    // 不能再用整屏宽播种，否则首帧会按错误宽度建立 XComponent surface（旋转/首次进入跳动）。
    if (this.cardW <= 0 || this.cardH <= 0) {
      try {
        const d = display.getDefaultDisplaySync();
        const winW: number | undefined = AppStorage.get<number>('windowWidthVp');
        const wideMode: boolean | undefined = AppStorage.get<boolean>('wideLayout');
        const displayW: number = this.getUIContext().px2vp(d.width);
        const effectiveWin: number = winW !== undefined && winW > 0 ? winW : displayW;
        const contentW: number = wideMode === true ? Math.max(0, effectiveWin - Layout.navRailWidth) : effectiveWin;
        const stageW: number = contentW >= Layout.compactMax ? Layout.shortVideoWidth : contentW;
        this.cardW = stageW > 0 ? stageW : effectiveWin;
        this.cardH = this.getUIContext().px2vp(d.height);
      } catch (e) {
      }
    }
    this.surfaceController.surfaceCreated = (surfaceId: string): void => {
      this.engine?.attachSurface(surfaceId);
    };
    this.surfaceController.surfaceDestroyed = (surfaceId: string): void => {
      this.engine?.detachSurface(surfaceId);
    };
    if (this.videoUrl.length === 0) {
      this.phase = PlayerPhase.ERROR;
      this.errorMessage = '视频地址不可用';
      return;
    }
    this.engine = new PlayerEngine((): void => {
      this.syncFromEngine();
    });
    this.engine.setLoop(true);
    // 自适应：surface 尺寸由 stageWidth()/stageHeight() 按片源比例计算，
    // 这里用"完整显示"保证画面按比例落入已匹配好比例的 surface。
    // 注：HarmonyOS 7 上 FIT_CROP 对竖屏 surface 的横屏片源会裁成方形，不采用。
    this.engine.setScaleByIndex(0);
    this.engine.setVolume(this.muted ? 0 : 1);
    this.activeVideoUrl = this.videoUrl;
    // 预加载：仅创建 AVPlayer 并进入 prepared，等待成为当前项后再起播
    this.engine.start(this.activeVideoUrl, 0, '', false);
  }

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.heartTimer >= 0) {
      clearTimeout(this.heartTimer);
      this.heartTimer = -1;
    }
    const e: PlayerEngine | null = this.engine;
    this.engine = null;
    if (e !== null) {
      e.release();
    }
  }

  // ---------------------------------------------------------------------------
  // 索引驱动播控
  // ---------------------------------------------------------------------------

  private shouldPlay(): boolean {
    return !this.disposed && this.engine !== null && this.index === this.curIndex && this.active &&
      !this.privacyMask && this.appForeground && this.windowVisible &&
      !this.userPaused && this.phase !== PlayerPhase.ERROR;
  }

  private syncFromEngine(): void {
    const e: PlayerEngine | null = this.engine;
    if (this.disposed || e === null) {
      return;
    }
    const nextPhase: string = e.getPhase();
    const phaseChanged: boolean = this.phase !== nextPhase;
    if (phaseChanged) {
      this.phase = nextPhase;
      if (nextPhase === PlayerPhase.PLAYING) {
        this.started = true;
        this.autoRetried = false;
        this.urlRefreshed = false;
      }
    }
    const pos: number = e.getPositionMs();
    if (this.positionMs !== pos) {
      this.positionMs = pos;
    }
    const dur: number = e.getDurationMs();
    if (this.durationMs !== dur) {
      this.durationMs = dur;
    }
    const buf: boolean = e.isBuffering();
    if (this.buffering !== buf) {
      this.buffering = buf;
    }
    const err: string = e.getErrorMessage();
    if (this.errorMessage !== err) {
      this.errorMessage = err;
    }
    const vw: number = e.getVideoWidth();
    const vh: number = e.getVideoHeight();
    if (vw > 0 && vh > 0 && (this.videoAspectW !== vw || this.videoAspectH !== vh)) {
      this.videoAspectW = vw;
      this.videoAspectH = vh;
    }
    if (phaseChanged) {
      if (nextPhase === PlayerPhase.ERROR) {
        this.refreshExpiredUrl();
      }
      this.applyPlaybackState();
    }
  }

  /** 只有“当前索引 + 页签可见 + 前台 + 用户未暂停”才播放；其余情况一律暂停。 */
  private applyPlaybackState(): void {
    const e: PlayerEngine | null = this.engine;
    if (this.disposed || e === null) {
      return;
    }
    if (this.shouldPlay()) {
      if (this.phase === PlayerPhase.PAUSED || this.phase === PlayerPhase.PREPARED ||
        this.phase === PlayerPhase.ENDED) {
        e.play();
      }
    } else if (this.phase === PlayerPhase.PLAYING || this.phase === PlayerPhase.LOADING ||
      this.phase === PlayerPhase.PREPARED) {
      e.pause();
    }
  }

  onCurIndexChanged(): void {
    if (this.index === this.curIndex) {
      // 重新进入当前项：默认起播（用户暂停态不跨条目保留）
      this.userPaused = false;
      if (this.phase === PlayerPhase.ERROR && !this.autoRetried) {
        this.autoRetried = true;
        this.retryPlayback();
        return;
      }
    } else {
      this.userPaused = false;
    }
    this.applyPlaybackState();
  }

  onActiveChanged(): void {
    if (this.active) {
      this.userPaused = false;
    }
    this.applyPlaybackState();
  }

  onVisibilityChanged(): void {
    this.applyPlaybackState();
  }

  onMutedChanged(): void {
    this.engine?.setVolume(this.muted ? 0 : 1);
  }

  private onGestureTap(): void {
    if (this.disposed || this.phase === PlayerPhase.ERROR || this.sheetOpen) {
      return;
    }
    const now: number = Date.now();
    if (now - this.lastToggleAt < 300) {
      return;
    }
    this.lastToggleAt = now;
    if (this.phase === PlayerPhase.PLAYING || this.phase === PlayerPhase.LOADING) {
      this.userPaused = true;
      this.engine?.pause();
    } else {
      this.userPaused = false;
      this.applyPlaybackState();
    }
  }

  private retryPlayback(): void {
    const e: PlayerEngine | null = this.engine;
    if (e === null) {
      return;
    }
    this.errorMessage = '';
    e.retry();
  }

  /**
   * 在线视频地址带时效签名，长时间预加载/停留后可能过期导致播放失败。
   * 失败时重新从详情页解析一次最新地址：拿到不同地址则用新地址重试；最多自动尝试一次，避免死循环。
   */
  private refreshExpiredUrl(): void {
    if (this.disposed || this.urlRefreshing || this.urlRefreshed || this.itemUrl.length === 0) {
      return;
    }
    this.urlRefreshing = true;
    this.urlRefreshed = true;
    SiteService.loadVideoUrls(this.itemUrl).then((urls: string[]): void => {
      this.urlRefreshing = false;
      if (this.disposed || urls.length === 0) {
        return;
      }
      const next: string = urls[0];
      const e: PlayerEngine | null = this.engine;
      if (next.length === 0 || e === null || next === this.activeVideoUrl) {
        return;
      }
      this.activeVideoUrl = next;
      this.errorMessage = '';
      e.retryWithUrl(next);
    }).catch((): void => {
      this.urlRefreshing = false;
    });
  }

  // ---------------------------------------------------------------------------
  // 交互：收藏 / 双击爱心 / 评论 / 复制链接 / 详情
  // ---------------------------------------------------------------------------

  private postItem(): PostItem {
    const out: PostItem = {
      id: this.itemId,
      url: this.itemUrl,
      title: this.title,
      cover: this.coverUrl,
      author: this.author,
      dateText: this.dateText,
      dateIso: '',
      categories: this.categories,
      badge: ''
    };
    return out;
  }

  private haptic(): void {
    try {
      const effect: vibrator.VibrateEffect = { type: 'time', duration: 12 };
      const attr: vibrator.VibrateAttribute = { id: 0, usage: 'unknown' };
      vibrator.startVibration(effect, attr).catch(() => {
      });
    } catch (e) {
      // 无马达或权限未授予时静默
    }
  }

  private toggleFav(): void {
    if (this.itemId.length === 0) {
      return;
    }
    const wasFav: boolean = this.isFav;
    Store.toggleFavorite(this.postItem()).then((added: boolean): void => {
      if (this.disposed) {
        return;
      }
      this.isFav = added;
      this.haptic();
      Feedback.toast(this.getUIContext(), added ? '已收藏' : '已取消收藏');
    }).catch((): void => {
      if (!this.disposed) {
        this.isFav = wasFav;
      }
    });
  }

  private onDoubleTap(event?: GestureEvent): void {
    if (this.disposed || this.phase === PlayerPhase.ERROR) {
      return;
    }
    let tapX: number = 0;
    let tapY: number = 0;
    if (event !== undefined && event.fingerList !== undefined && event.fingerList.length > 0) {
      tapX = event.fingerList[0].localX;
      tapY = event.fingerList[0].localY;
    }
    this.showHeartAt(tapX, tapY);
    if (!this.isFav && this.itemId.length > 0) {
      this.toggleFav();
    } else {
      this.haptic();
    }
  }

  private showHeartAt(x: number, y: number): void {
    if (this.heartTimer >= 0) {
      clearTimeout(this.heartTimer);
      this.heartTimer = -1;
    }
    const seq: number = ++this.heartSeq;
    this.heartX = x;
    this.heartY = y;
    this.heartOpacity = 1;
    this.heartScale = 0.4;
    this.heartVisible = true;
    try {
      this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
        this.heartScale = 1.15;
      });
      this.getUIContext().animateTo({ duration: 120, curve: Curve.EaseInOut, delay: 200 }, () => {
        this.heartScale = 1.0;
      });
      this.getUIContext().animateTo({ duration: 260, curve: Curve.EaseIn, delay: 480 }, () => {
        this.heartOpacity = 0;
      });
    } catch (e) {
    }
    this.heartTimer = setTimeout((): void => {
      this.heartTimer = -1;
      if (!this.disposed && seq === this.heartSeq) {
        this.heartVisible = false;
      }
    }, 820);
  }

  private onStoreChanged(): void {
    if (this.itemId.length > 0) {
      this.isFav = Store.isFavorite(this.itemId);
    }
  }

  private openComments(): void {
    if (this.sheetOpen || this.itemId.length === 0) {
      return;
    }
    this.sheetOpen = true;
    this.loadComments();
  }

  private loadComments(): void {
    if (this.itemId.length === 0) {
      return;
    }
    const seq: number = ++this.commentSeq;
    this.commentsLoading = true;
    this.commentError = '';
    CommentService.load(this.itemId).then((list: CommentItem[]): void => {
      if (this.disposed || seq !== this.commentSeq) {
        return;
      }
      this.commentsLoading = false;
      if (CommentService.lastError.length > 0) {
        this.commentError = CommentService.lastError;
        return;
      }
      this.comments = list;
      this.commentSource.setItems(list);
    }).catch((e: Error): void => {
      if (this.disposed || seq !== this.commentSeq) {
        return;
      }
      this.commentsLoading = false;
      this.commentError = e.message.length > 0 ? e.message : '评论加载失败';
    });
  }

  private async sendComment(text: string): Promise<boolean> {
    const body: string = text.trim();
    if (body.length === 0 || this.itemId.length === 0) {
      return false;
    }
    const ok: boolean = await CommentService.post(this.itemId, 'App用户', body);
    if (!this.disposed) {
      Feedback.toast(this.getUIContext(), ok ? '评论已提交，等待审核' : '评论提交失败');
      if (ok) {
        this.loadComments();
      }
    }
    return ok;
  }

  /** 评论弹层底部输入栏：提交成功后清空草稿，失败保留 */
  private submitCommentDraft(): void {
    if (this.disposed || this.commentSending) {
      return;
    }
    const body: string = this.commentDraft.trim();
    if (body.length === 0 || this.itemId.length === 0) {
      return;
    }
    this.commentSending = true;
    this.sendComment(body).then((ok: boolean): void => {
      if (this.disposed) {
        return;
      }
      this.commentSending = false;
      if (ok && this.commentDraft.trim() === body) {
        this.commentDraft = '';
      }
    }).catch((): void => {
      if (!this.disposed) {
        this.commentSending = false;
      }
    });
  }

  private copyLink(): void {
    if (this.itemUrl.length === 0) {
      return;
    }
    this.haptic();
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.itemUrl);
    pasteboard.getSystemPasteboard().setData(data).then(() => {
      if (!this.disposed) {
        Feedback.toast(this.getUIContext(), '链接已复制');
      }
    }).catch(() => {
      if (!this.disposed) {
        Feedback.toast(this.getUIContext(), '复制失败');
      }
    });
  }

  private openDetail(): void {
    if (this.itemUrl.length === 0) {
      return;
    }
    const params: DetailParams = new DetailParams();
    params.id = this.itemId;
    params.url = this.itemUrl;
    params.title = this.title;
    params.cover = this.coverUrl;
    params.author = this.author;
    params.dateIso = this.dateText;
    params.categories = this.categories;
    Nav.push('detail', params);
  }

  // ---------------------------------------------------------------------------
  // 展示辅助
  // ---------------------------------------------------------------------------

  private topInset(): number {
    return this.getUIContext().px2vp(this.topAvoid) + 10;
  }

  private progressPercent(): number {
    if (this.durationMs <= 0 || !Number.isFinite(this.positionMs)) {
      return 0;
    }
    const p: number = this.positionMs / this.durationMs * 100;
    if (!Number.isFinite(p)) {
      return 0;
    }
    return Math.max(0, Math.min(100, p));
  }

  private indexLabel(): string {
    const cur: number = this.index + 1;
    const all: number = this.total > this.index ? this.total : cur;
    const curText: string = cur < 10 ? '0' + cur.toString() : cur.toString();
    const allText: string = all < 10 ? '0' + all.toString() : all.toString();
    return 'FLOW ' + curText + ' / ' + allText;
  }

  private metaLine(): string {
    const cat: string = this.categories.length > 0 ? this.categories : '短视频';
    return this.dateText.length > 0 ? cat + ' · ' + this.dateText : cat;
  }

  /** 底部手势提示：与当前播放状态保持一致，暂停后提示改为「轻点继续」 */
  private gestureHint(): string {
    return this.userPaused ? '轻点继续 · 双击收藏' : '轻点暂停 · 双击收藏';
  }

  private isLandscapeVideo(): boolean {
    return this.videoAspectW > 0 && this.videoAspectH > 0 && this.videoAspectW > this.videoAspectH;
  }

  /**
   * 播放面尺寸（vp）：
   * - 横屏片源：完整显示，宽度撑满卡片；非弹层时底边对齐到「底部操作栏顶沿上方 STAGE_OVERLAY_GAP」，
   *   使整帧落在标题栏与操作栏之间（接近方形的片源再等比缩小以避让标题栏）；
   *   评论弹层打开时改为按「状态栏下方到弹层顶沿」的可用高度等比缩小，保证整帧画面可见；
   * - 竖屏/方形片源：按 cover 放大到铺满卡片高度或宽度，超出部分由卡片 clip 裁剪。
   * 比例未知（尚未 prepared）时退回整张卡片，保证 surface 先建立以完成 prepare。
   */
  private stageWidth(): number {
    if (this.cardW <= 0 || this.cardH <= 0) {
      return 0;
    }
    if (this.videoAspectW <= 0 || this.videoAspectH <= 0) {
      return this.cardW;
    }
    if (this.videoAspectW > this.videoAspectH) {
      const naturalW: number = Math.min(this.cardW, this.cardH * this.videoAspectW / this.videoAspectH);
      if (this.sheetOpen) {
        return Math.max(1, Math.min(naturalW, Math.floor(this.sheetStageMaxHeight() * this.videoAspectW / this.videoAspectH)));
      }
      return Math.max(1, Math.min(naturalW, Math.floor(this.landscapeStageMaxHeight() * this.videoAspectW / this.videoAspectH)));
    }
    const scale: number = Math.max(this.cardW / this.videoAspectW, this.cardH / this.videoAspectH);
    return Math.ceil(this.videoAspectW * scale);
  }

  private stageHeight(): number {
    if (this.cardW <= 0 || this.cardH <= 0) {
      return 0;
    }
    if (this.videoAspectW <= 0 || this.videoAspectH <= 0) {
      return this.cardH;
    }
    if (this.videoAspectW > this.videoAspectH) {
      const sw: number = this.stageWidth();
      return Math.max(1, Math.floor(sw * this.videoAspectH / this.videoAspectW));
    }
    const scale: number = Math.max(this.cardW / this.videoAspectW, this.cardH / this.videoAspectH);
    return Math.ceil(this.videoAspectH * scale);
  }

  /** 视频层在卡片内的纵向对齐：横屏片源一律从顶部安全区起排，由 stageTopInset 给出精确的顶边偏移 */
  private stageJustify(): FlexAlign {
    if (this.isLandscapeVideo()) {
      return FlexAlign.Start;
    }
    return FlexAlign.Center;
  }

  /**
   * 横屏片源在卡片内的顶边偏移（vp）：
   * - 评论弹层打开：留出状态栏安全区，由 sheetStageMaxHeight 等比缩小到弹层上方；
   * - 非弹层：底边对齐到底部操作栏上方，整帧不被头像/收藏/评论等操作栏控件遮挡，也不顶到顶部标题。
   * 竖屏/方形片源与比例未知时返回 0，保持 cover 铺满。
   */
  private stageTopInset(): number {
    if (!this.isLandscapeVideo() || this.cardW <= 0 || this.cardH <= 0) {
      return 0;
    }
    if (this.sheetOpen) {
      return this.topInset();
    }
    const limitBottom: number = this.bottomOverlayTop() - STAGE_OVERLAY_GAP;
    return Math.max(this.topBarBottom(), limitBottom - this.stageHeight());
  }

  /** 底部信息/操作栏顶沿的纵坐标（vp）：卡片总高减去底部净空与实测行高，未量到前用默认字号下的兜底高度 */
  private bottomOverlayTop(): number {
    const rowH: number = this.bottomRowH > 0 ? this.bottomRowH : BOTTOM_ROW_FALLBACK_H;
    return this.cardH - this.bottomClearance - rowH;
  }

  /** 顶部标题区底沿（vp）：状态栏安全区 + 标题块高度 */
  private topBarBottom(): number {
    return this.topInset() + TOP_BAR_BLOCK;
  }

  /** 非弹层横屏片源可用的最大高度（vp）：顶部标题区底沿到底部操作栏顶沿之间 */
  private landscapeStageMaxHeight(): number {
    const limitBottom: number = this.bottomOverlayTop() - STAGE_OVERLAY_GAP;
    return Math.max(1, limitBottom - this.topBarBottom());
  }

  /** 弹层打开时横屏片源可用的最大高度（vp）：状态栏下方到弹层顶沿之间，保留 SHEET_VIDEO_GAP 间距 */
  private sheetStageMaxHeight(): number {
    const sheetTop: number = this.cardH - this.commentsSheetHeight();
    return Math.max(1, sheetTop - this.stageTopInset() - SHEET_VIDEO_GAP);
  }

  /** 暂停/加载/缓冲提示相对卡片中心的纵向偏移：横屏片源上移后提示跟随画面中心，不落在虚化底上 */
  private stateOffsetY(): number {
    if (this.sheetOpen || !this.isLandscapeVideo() || this.cardH <= 0) {
      return 0;
    }
    return this.stageTopInset() + this.stageHeight() / 2 - this.cardH / 2;
  }

  private displayTitle(): string {
    return this.title.length > 0 ? this.title : '视频内容';
  }

  private displayAuthor(): string {
    return this.author.length > 0 ? this.author : '每日大赛';
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @Builder
  topOverlay() {
    Column() {
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text('短视频')
            .fontSize(C.fsTitle)
            .fontWeight(800)
            .fontColor(C.paper)
            .textShadow(TEXT_SHADOW)
            .maxLines(1)
          Text('SHORT VIDEO · 沉浸播放')
            .fontSize(C.fsMicro)
            .fontWeight(700)
            .letterSpacing(T.trackKicker)
            .fontColor(C.paperSoft)
            .textShadow(TEXT_SHADOW)
            .maxLines(1)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Stack() {
          SymIcon({
            glyph: this.muted ? $r('sys.symbol.speaker_wave_3_slash') : $r('sys.symbol.speaker_wave_3'),
            glyphSize: 18,
            glyphColor: C.paper,
            glyphWeight: 600
          })
        }
        .width(40)
        .height(40)
        .borderRadius(C.pill)
        .backgroundColor(GLASS_DARK)
        .border({ width: 1, color: GLASS_BORDER })
        // Block：控件自己消费点击，避免同一点击穿透到底层手势层触发暂停
        .hitTestBehavior(HitTestMode.Block)
        .accessibilityText(this.muted ? '取消静音' : '静音')
        .onClick(() => {
          this.onToggleMute();
        })
      }
      .width('100%')
      .padding({ left: C.pageH, right: C.pageH, top: this.topInset() })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Start)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  bottomOverlay() {
    Column() {
      Row({ space: 8 }) {
        // 左侧：作者 / 标题 / 序号 / 细进度条
        Column({ space: 6 }) {
          Row({ space: 6 }) {
            Text('@' + this.displayAuthor())
              .fontSize(C.fsBodySm)
              .fontWeight(700)
              .fontColor(C.paper)
              .textShadow(TEXT_SHADOW)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.videoCount > 1) {
              Text(this.videoCount.toString() + ' 段视频')
                .fontSize(C.fsMicro)
                .fontWeight(700)
                .fontColor(C.paper)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .backgroundColor(GLASS_DARK)
                .borderRadius(C.radiusS)
                .maxLines(1)
            }
          }
          .width('100%')

          Text(this.displayTitle())
            .fontSize(C.fsBody)
            .fontWeight(600)
            .lineHeight(21)
            .fontColor(C.paper)
            .textShadow(TEXT_SHADOW)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          Text(this.metaLine())
            .fontSize(C.fsKicker)
            .fontWeight(600)
            .letterSpacing(T.trackMeta)
            .fontColor(C.paperSoft)
            .textShadow(TEXT_SHADOW)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          Row() {
            Text(this.indexLabel())
              .fontSize(C.fsKicker)
              .fontWeight(700)
              .letterSpacing(T.trackKicker)
              .fontColor(C.paperSoft)
              .textShadow(TEXT_SHADOW)
              .maxLines(1)
            Blank()
            Text(this.gestureHint())
              .fontSize(C.fsKicker)
              .fontWeight(500)
              .fontColor(C.paperSoft)
              .textShadow(TEXT_SHADOW)
              .maxLines(1)
          }
          .width('100%')

          // 细进度条：轨道 + 已播朱砂段
          Stack({ alignContent: Alignment.Start }) {
            Row()
              .width('100%')
              .height(2)
              .backgroundColor(Light.videoProgressTrack)
            Row()
              .width(this.progressPercent().toFixed(2) + '%')
              .height(2)
              .backgroundColor(C.flame)
          }
          .width('100%')
          .height(2)
          .borderRadius(C.pill)
          .margin({ top: 2 })

          Row() {
            Text('查看详情')
              .fontSize(C.fsMicro)
              .fontWeight(600)
              .fontColor(C.paperSoft)
              .textShadow(TEXT_SHADOW)
              .maxLines(1)
          }
          .height(DETAIL_TOUCH_HEIGHT)
          .alignItems(VerticalAlign.Center)
          .hitTestBehavior(HitTestMode.Block)
          .accessibilityText('查看详情')
          .onClick(() => {
            this.openDetail();
          })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        // 右侧操作栏
        Column({ space: 12 }) {
          Stack() {
            Text(this.displayAuthor().charAt(0))
              .fontSize(C.fsTitle)
              .fontWeight(800)
              .fontColor(C.onFlame)
          }
          .width(42)
          .height(42)
          .borderRadius(C.pill)
          .backgroundColor(C.flame)
          .border({ width: 1, color: C.flameSoft })
          .hitTestBehavior(HitTestMode.Block)
          .accessibilityText('查看详情')
          .onClick(() => {
            this.openDetail();
          })

          this.favButton()
          this.commentButton()
          this.copyButton()
        }
        .width(56)
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
      .padding({ left: C.pageH, right: 10 })
      // 实测信息/操作栏高度：横屏片源据此把底边停在操作栏上方，字号放大导致栏高变化时也能正确避让
      .onAreaChange((_oldArea: Area, newArea: Area): void => {
        const h: number = Number(newArea.height);
        if (h > 0 && Math.abs(h - this.bottomRowH) > 0.5) {
          this.bottomRowH = h;
        }
      })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.End)
    .padding({ bottom: this.bottomClearance })
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  railIconBox(glyph: Resource, color: string) {
    Stack() {
      SymIcon({ glyph: glyph, glyphSize: 22, glyphColor: color, glyphWeight: 600 })
    }
    .width(44)
    .height(44)
    .borderRadius(C.pill)
    .backgroundColor(GLASS_DARK)
    .border({ width: 1, color: GLASS_BORDER })
  }

  @Builder
  railLabel(text: string) {
    Text(text)
      .fontSize(C.fsMicro)
      .fontWeight(600)
      .fontColor(C.paper)
      .textShadow(TEXT_SHADOW)
      .maxLines(1)
  }

  @Builder
  favButton() {
    Column({ space: 2 }) {
      // 直接读取 @State isFav：带值参的 @Builder 不会随状态刷新，这里内联保证收藏/取消即时变色
      Stack() {
        if (this.isFav) {
          SymIcon({ glyph: $r('sys.symbol.heart_fill'), glyphSize: 22, glyphColor: C.flame, glyphWeight: 600 })
        } else {
          SymIcon({ glyph: $r('sys.symbol.heart'), glyphSize: 22, glyphColor: C.paper, glyphWeight: 600 })
        }
      }
      .width(44)
      .height(44)
      .borderRadius(C.pill)
      .backgroundColor(GLASS_DARK)
      .border({ width: 1, color: GLASS_BORDER })
      Text(this.isFav ? '已收藏' : '收藏')
        .fontSize(C.fsMicro)
        .fontWeight(600)
        .fontColor(C.paper)
        .textShadow(TEXT_SHADOW)
        .maxLines(1)
    }
    .hitTestBehavior(HitTestMode.Block)
    .accessibilityText(this.isFav ? '取消收藏' : '收藏')
    .onClick(() => {
      this.toggleFav();
    })
  }

  @Builder
  commentButton() {
    Column({ space: 2 }) {
      this.railIconBox($r('sys.symbol.ellipsis_message'), C.paper)
      this.railLabel('评论')
    }
    .hitTestBehavior(HitTestMode.Block)
    .accessibilityText('查看评论')
    .onClick(() => {
      this.openComments();
    })
  }

  @Builder
  copyButton() {
    Column({ space: 2 }) {
      this.railIconBox($r('sys.symbol.arrowshape_turn_up_right'), C.paper)
      this.railLabel('复制链接')
    }
    .hitTestBehavior(HitTestMode.Block)
    .accessibilityText('复制链接')
    .onClick(() => {
      this.copyLink();
    })
  }

  @Builder
  stateOverlay() {
    if (this.phase === PlayerPhase.ERROR) {
      Column({ space: 10 }) {
        Stack() {
          SymIcon({ glyph: $r('sys.symbol.xmark_circle_fill'), glyphSize: 34, glyphColor: C.flameSoft, glyphWeight: 600 })
        }
        .width(60)
        .height(60)
        .borderRadius(C.pill)
        .backgroundColor(GLASS_DARK)
        .border({ width: 1, color: GLASS_BORDER })

        Text('播放遇到问题')
          .fontSize(C.fsTitle)
          .fontWeight(700)
          .fontColor(C.paper)
        Text(this.errorMessage.length > 0 ? this.errorMessage : '视频加载或播放出错，请稍后重试')
          .fontSize(C.fsSub)
          .fontColor(C.muted)
          .textAlign(TextAlign.Center)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 40, right: 40 })
        Row({ space: 6 }) {
          SymIcon({ glyph: $r('sys.symbol.arrow_clockwise'), glyphSize: 15, glyphColor: C.onFlame, glyphWeight: 700 })
          Text('重试')
            .fontSize(C.fsSub)
            .fontWeight(700)
            .fontColor(C.onFlame)
        }
        .height(42)
        .padding({ left: 22, right: 22 })
        .borderRadius(C.pill)
        .backgroundColor(C.flame)
        .margin({ top: 4 })
        .accessibilityText('重试播放')
        .onClick(() => {
          this.retryPlayback();
        })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .backgroundColor(0x73000000)
    } else if (this.userPaused && this.phase !== PlayerPhase.LOADING) {
      Stack() {
        SymIcon({ glyph: $r('sys.symbol.play_fill'), glyphSize: 26, glyphColor: C.onFlame, glyphWeight: 700 })
      }
      .width(58)
      .height(58)
      .borderRadius(C.pill)
      .backgroundColor(C.flame)
      .shadow({ radius: 12, color: 0x59000000, offsetX: 0, offsetY: 4 })
      .accessibilityText('继续播放')
      .hitTestBehavior(HitTestMode.None)
      .offset({ y: this.stateOffsetY() })
    } else if (this.phase === PlayerPhase.LOADING || (this.buffering && !this.started)) {
      Column({ space: 10 }) {
        LoadingProgress()
          .width(38)
          .height(38)
          .color(C.paper)
        Text(this.phase === PlayerPhase.LOADING ? '正在准备视频…' : '缓冲中…')
          .fontSize(C.fsSub)
          .fontWeight(500)
          .fontColor(C.paperSoft)
          .textShadow(TEXT_SHADOW)
      }
      // 加载态压一层深色玻璃底衬：亮画面（白墙/路面）上「正在准备视频…」不再淹没
      .padding({ left: 20, right: 20, top: 14, bottom: 14 })
      .backgroundColor(Light.videoTextScrim)
      .borderRadius(C.radiusXL)
      .hitTestBehavior(HitTestMode.None)
      .offset({ y: this.stateOffsetY() })
    } else if (this.buffering) {
      Stack() {
        LoadingProgress()
          .width(30)
          .height(30)
          .color(C.paper)
      }
      .width(52)
      .height(52)
      .borderRadius(C.pill)
      .backgroundColor(Light.videoTextScrim)
        .hitTestBehavior(HitTestMode.None)
        .offset({ y: this.stateOffsetY() })
    }
  }

  @Builder
  commentsSheet() {
    Column() {
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text(this.commentsLoading ? '评论' : this.comments.length.toString() + ' 条评论')
            .fontSize(C.fsTitle)
            .fontWeight(800)
            .fontColor(C.paper)
          Text(this.displayTitle())
            .fontSize(C.fsMicro)
            .fontWeight(600)
            .fontColor(C.faint)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Stack() {
          SymIcon({ glyph: $r('sys.symbol.xmark'), glyphSize: 15, glyphColor: C.muted, glyphWeight: 600 })
        }
        .width(36)
        .height(36)
        .borderRadius(C.pill)
        .backgroundColor(C.raised)
        .accessibilityText('关闭评论')
        .onClick(() => {
          this.sheetOpen = false;
        })
      }
      .width('100%')
      .padding({ left: C.pageH, right: C.pageH, top: 16, bottom: 10 })

      if (this.commentsLoading) {
        Column({ space: 10 }) {
          LoadingProgress()
            .width(28)
            .height(28)
            .color(C.flame)
          Text('正在加载评论…')
            .fontSize(C.fsSub)
            .fontColor(C.faint)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.commentError.length > 0) {
        Column({ space: 10 }) {
          Text('评论加载失败')
            .fontSize(C.fsBody)
            .fontWeight(600)
            .fontColor(C.paper)
          Text(this.commentError)
            .fontSize(C.fsSub)
            .fontColor(C.faint)
            .maxLines(2)
            .textAlign(TextAlign.Center)
            .padding({ left: C.pageH, right: C.pageH })
          Text('重试')
            .fontSize(C.fsSub)
            .fontWeight(700)
            .fontColor(C.onFlame)
            .height(38)
            .padding({ left: 20, right: 20 })
            .backgroundColor(C.flame)
            .borderRadius(C.pill)
            .onClick(() => {
              this.loadComments();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.comments.length === 0) {
        Column() {
          Text('还没有评论，来说两句')
            .fontSize(C.fsSub)
            .fontColor(C.faint)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 14 }) {
          LazyForEach(this.commentSource, (c: CommentItem) => {
            ListItem() {
              CommentRow({ comment: c })
            }
          }, (c: CommentItem) => c.id)
        }
        .width('100%')
        .layoutWeight(1)
        .cachedCount(4)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .padding({ left: C.pageH, right: C.pageH, bottom: 8 })
      }

      // 固定在弹层底部的输入栏（评论列表滚动，输入栏常驻）
      Row({ space: 8 }) {
        TextInput({ text: this.commentDraft, placeholder: '说点什么…' })
          .layoutWeight(1)
          .height(42)
          .borderRadius(C.pill)
          .backgroundColor(C.raised)
          .border({ width: 1, color: C.line })
          .padding({ left: 16, right: 16 })
          .fontSize(C.fsSub)
          .fontColor(C.paper)
          .placeholderColor(C.faint)
          .caretColor(C.flame)
          .onChange((value: string): void => {
            this.commentDraft = value;
          })
          .onSubmit(() => {
            this.submitCommentDraft();
          })

        Text(this.commentSending ? '发送中' : '发送')
          .fontSize(C.fsSub)
          .fontWeight(800)
          .fontColor(C.onFlame)
          .height(42)
          .padding({ left: 18, right: 18 })
          .borderRadius(C.pill)
          .backgroundColor(C.flame)
          .opacity(this.commentSending || this.commentDraft.trim().length === 0 ? 0.5 : 1)
          .onClick(() => {
            this.submitCommentDraft();
          })
      }
      .width('100%')
      .padding({
        left: C.pageH,
        right: C.pageH,
        top: 10,
        // bottomClearance = px2vp(bottomAvoid) + 56 + 14；输入栏只需避开系统底部手势区再留 10vp
        bottom: Math.max(10, this.bottomClearance - 60)
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.ground)
  }

  /** 评论弹层高度（vp）：约占屏幕 70%，上方保留约 30% 的视频画面 */
  private commentsSheetHeight(): number {
    const base: number = this.cardH > 0 ? this.cardH : 836;
    return Math.round(base * 0.70);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 虚化封面背景：起播前兜底；横屏片源起播后继续作为上下留白的沉浸底色
      if (this.coverUrl.length > 0 && (!this.started || this.isLandscapeVideo())) {
        NetImage({
          src: this.coverUrl,
          cover: true,
          blurAmount: 28,
          dim: 0.7,
          targetWidth: 1080
        })
          .width('100%')
          .height('100%')
          .hitTestBehavior(HitTestMode.None)
      }

      Column() {
        if (this.cardW > 0 && this.cardH > 0 && this.stageWidth() > 0 && this.stageHeight() > 0) {
          XComponent({
            id: 'short-video-surface-' + this.index.toString(),
            type: XComponentType.SURFACE,
            controller: this.surfaceController
          })
            .width(this.stageWidth())
            .height(this.stageHeight())
            .backgroundColor(FEED_BG)
        } else {
          // 极端情况下取不到屏幕尺寸：退回 100% 占位，保证 surface 可建立
          XComponent({
            id: 'short-video-surface-' + this.index.toString(),
            type: XComponentType.SURFACE,
            controller: this.surfaceController
          })
            .width('100%')
            .height('100%')
            .backgroundColor(FEED_BG)
        }
      }
      .width('100%')
      .height('100%')
      // 弹层打开横屏片源上移时，先让出状态栏高度，避免视频顶到屏幕最上沿被时钟/通知图标遮挡
      .padding({ top: this.stageTopInset() })
      .justifyContent(this.stageJustify())
      .alignItems(HorizontalAlign.Center)
      .hitTestBehavior(HitTestMode.None)

      // 起播前用清晰封面盖住黑色视频层，首帧出来后移除；横屏片源保留下层虚化背景
      if (!this.started && this.coverUrl.length > 0) {
        NetImage({
          src: this.coverUrl,
          cover: true,
          targetWidth: 1080
        })
          .width('100%')
          .height('100%')
          .hitTestBehavior(HitTestMode.None)
      }

      // 手势捕获层：位于画面之上、具体控件之下；控件区域由上层节点优先消费。
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Color.Transparent)
        .enabled(this.phase !== PlayerPhase.ERROR && !this.sheetOpen)
        .gesture(
          GestureGroup(GestureMode.Exclusive,
            TapGesture({ count: 2 })
              .onAction((event?: GestureEvent): void => {
                this.onDoubleTap(event);
              }),
            TapGesture({ count: 1 })
              .onAction((): void => {
                this.onGestureTap();
              })
          )
        )

      // 评论弹层打开时隐藏顶部标题/静音与底部信息，避免压在上方可见画面上
      if (!this.sheetOpen) {
        this.stateOverlay()
        this.topOverlay()
        this.bottomOverlay()
      }

      if (this.heartVisible) {
        SymIcon({ glyph: $r('sys.symbol.heart_fill'), glyphSize: 76, glyphColor: C.flame, glyphWeight: 700 })
          .position({ x: this.heartX - 44, y: this.heartY - 44 })
          .scale({ x: this.heartScale, y: this.heartScale })
          .opacity(this.heartOpacity)
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(FEED_BG)
    .clip(true)
    .onAreaChange((_oldArea: Area, newArea: Area): void => {
      const w: number = Number(newArea.width);
      const h: number = Number(newArea.height);
      if (w > 0 && h > 0 && (this.cardW !== w || this.cardH !== h)) {
        this.cardW = w;
        this.cardH = h;
      }
    })
    .bindSheet($$this.sheetOpen, this.commentsSheet(), {
      height: this.commentsSheetHeight(),
      dragBar: true,
      showClose: false,
      backgroundColor: 0xFF0A0A0C,
      maskColor: Color.Transparent
    })
  }
}
