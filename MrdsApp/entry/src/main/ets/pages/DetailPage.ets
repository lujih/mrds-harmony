import { Nav } from '../service/Nav';
import { OfflineService } from '../service/OfflineService';
import { VideoDownload, VideoDownloadService } from '../service/VideoDownloadService';
import { common, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { vibrator } from '@kit.SensorServiceKit';
import { HdsNavDestination, HdsNavDestinationTitleMode } from '@kit.UIDesignKit';
import { C, Fmt, Light, T } from '../common/Theme';
import { Layout } from '../common/Layout';
import { Motion } from '../common/Motion';
import { CommentItem, PageResult, PostDetail, PostItem, emptyDetail } from '../model/Models';
import { DetailParams, PlayerParams } from '../model/Nav';
import { Feedback } from '../service/Feedback';
import { SiteService } from '../service/SiteService';
import { FeedService } from '../service/FeedService';
import { CommentService } from '../service/CommentService';
import { SiteConfig } from '../common/SiteConfig';
import { Store } from '../service/Store';
import { NetImage } from '../view/NetImage';
import { SymIcon } from '../view/SymIcon';
import { DetailRelated } from '../view/DetailRelated';
import { DetailComments } from '../view/DetailComments';
import { DetailBody } from '../view/DetailBody';
import { DetailGalleryStrip } from '../view/DetailGalleryStrip';
import { StringSource } from '../view/StringSource';

/**
 * 详情 / 播放页（设计稿 02 屏）
 *
 * 结构：HdsNavDestination 仍是根容器（返回手势、onBackPressed、onReady 全部保留），
 * 官方标题栏常驻隐藏，页面自绘 56 高顶栏（返回 / 频道名 / 更多），下面是单列滚动内容：
 * 16:9 视频画框 → 元信息 + 标题 → 行动条 → 正文 → 图集 → 继续阅读 → 评论。
 * 业务层（SiteService / FeedService / Store / CommentService）一律未改，
 * 只重排视觉与交互外壳。
 */
@Component
export struct DetailPage {
  /** 由 routerMap 的 builder 注入 */
  incoming: Object = new Object();

  @State detail: PostDetail = emptyDetail();
  @State loading: boolean = true;
  @State error: string = '';
  @State isFav: boolean = false;
  @State isLater: boolean = false;
  @State showGallery: boolean = false;
  @State galleryIndex: number = 0;
  /** 下一次卸载内联播放器时把引擎交给全屏页（只在这一跳生效） */
  /** 画框内联播放是否在播（只用于页面自身判断，不回灌给播放器） */
  @State inlinePlaying: boolean = false;
  /** 内联播放位置：全屏接力用 */
  @State resumeMs: number = 0;
  @State miniDismissed: boolean = false;
  @State pageW: number = 390;
  @State pageH: number = 844;
  /** 放大态用的窗口句柄与沉浸标记 */
  @StorageProp('playerClosed') @Watch('onPlayerClosed') playerClosed: number = 0;
  /** 图集是全模态页，chrome 需要自己避让状态栏 */
  @StorageProp('topAvoid') topAvoid: number = 0;
  @StorageProp('bottomAvoid') bottomAvoid: number = 0;
  /** 顶栏滚动模糊开关：滚动偏移超过 20vp 后浮现毛玻璃底（等效标题栏 COMMON_BLUR） */
  @State topScrolled: boolean = false;
  /** 详情滚动/惯性滑动进行中：临时收起底部续播迷你条，滚动停止后重新显示。 */
  @State detailScrolling: boolean = false;
  /** 正文图片分批渲染，避免一次性创建上百个 NetImage 与并发下载 */
  @State imageBudget: number = 8;
  @State activeVideo: number = 0;
  @State related: PostItem[] = [];
  @State comments: CommentItem[] = [];
  @State commentText: string = '';
  @State commentLimit: number = 20;
  @State offline: boolean = false;
  @State sidePad: number = 0;
  @StorageProp('downloadRev') dlRev: number = 0;
  private disposed: boolean = false;
  /** 评论列表请求代际：只有最新一轮且页面仍存活时才允许写入列表/提示错误 */
  private commentSeq: number = 0;

  private url: string = '';
  private fallbackTitle: string = '';
  private fallbackCover: string = '';
  private fallbackAuthor: string = '';
  private fallbackDate: string = '';
  private fallbackCats: string = '';
  private itemId: string = '';
  private scroller: Scroller = new Scroller();
  /** 续播胶囊转场：出现自下而上淡入，滚动收起/手动关闭时短促下滑淡出 */
  private miniBarTransition: TransitionEffect = TransitionEffect.asymmetric(
    TransitionEffect.OPACITY.animation({ duration: Motion.duration(C.durEnter), curve: Curve.EaseOut })
      .combine(TransitionEffect.translate({ y: 24 })),
    TransitionEffect.OPACITY.animation({ duration: Motion.duration(C.durExit), curve: Curve.EaseIn })
      .combine(TransitionEffect.translate({ y: 18 }))
  );
  /** 图集数据源：全屏 Swiper 用 LazyForEach，只创建当前页与相邻页 */
  private gallerySource: StringSource = new StringSource();
  /** 正文图片地址缓存：images() 在构建期被多处调用，避免反复遍历 blocks */
  private imageList: string[] = [];

  aboutToAppear(): void {
    this.disposed = false;
    const params: DetailParams = this.incoming as DetailParams;
    if (params !== undefined && params !== null) {
      this.url = params.url ?? '';
      this.itemId = params.id ?? '';
      this.fallbackTitle = params.title ?? '';
      this.fallbackCover = params.cover ?? '';
      this.fallbackAuthor = params.author ?? '';
      this.fallbackDate = params.dateIso ?? '';
      this.fallbackCats = params.categories ?? '';
    }
    this.isFav = Store.isFavorite(this.itemId);
    this.isLater = Store.isLater(this.itemId);
    this.load();
  }

  private dlLabel(): string {
    // 读取响应式 revision，确保服务状态变化时重新计算按钮文案。
    if (this.dlRev < 0) {
      return '';
    }
    if (!VideoDownloadService.isSupported()) {
      return '离线视频需 HarmonyOS 7';
    }
    const task: VideoDownload | null = VideoDownloadService.taskOf(this.itemId, this.activeVideo);
    if (task !== null && task.status === 'completed' &&
      !VideoDownloadService.keyReadyOf(this.itemId, this.activeVideo)) {
      return '离线密钥缺失 · 点击在线播放';
    }
    return task === null ? '缓存到本机' : VideoDownloadService.statusLabel(task);
  }

  private downloadVideo(): void {
    if (!VideoDownloadService.isSupported()) {
      this.toast('离线视频需要 HarmonyOS 7；当前系统仍可缓存图文');
      return;
    }
    const url: string = this.detail.videoUrls.length > this.activeVideo ?
      this.detail.videoUrls[this.activeVideo] : this.detail.videoUrl;
    if (url.length === 0) {
      this.toast('没有可下载的视频');
      return;
    }
    const existing: VideoDownload | null = VideoDownloadService.taskOf(this.itemId, this.activeVideo);
    if (existing !== null) {
      if (existing.status === 'completed') {
        this.toast('正在播放离线视频');
        this.openPlayer();
      } else if (existing.status === 'running') {
        VideoDownloadService.pause(this.itemId, this.activeVideo);
        this.toast(VideoDownloadService.getLastMessage());
      } else if (existing.status === 'paused') {
        VideoDownloadService.resume(this.itemId, this.activeVideo);
        this.toast(VideoDownloadService.getLastMessage());
      } else if (existing.status === 'failed') {
        VideoDownloadService.retry(this.itemId, url, this.activeVideo);
        this.toast(VideoDownloadService.getLastMessage());
      } else {
        this.toast(existing.taskId.length === 0 ? '排队等待中，可在设置管理下载' : '等待 Wi-Fi 网络继续下载');
      }
      return;
    }
    VideoDownloadService.enqueue(this.itemId, url, this.detail.title.length > 0 ? this.detail.title : this.fallbackTitle,
      this.activeVideo, this.detail.videoUrls.length > 0 ? this.detail.videoUrls.length : 1)
    .then((ok: boolean) => {
      this.toast(ok ? '已加入离线队列' : VideoDownloadService.getLastMessage());
    });
  }

  private loadComments(): void {
    if (this.itemId.length === 0) {
      return;
    }
    const seq: number = ++this.commentSeq;
    CommentService.load(this.itemId).then((list: CommentItem[]) => {
      if (this.disposed || seq !== this.commentSeq) {
        return;
      }
      if (CommentService.lastError.length > 0) {
        this.getUIContext().getPromptAction().showToast({
          message: '评论加载失败：' + CommentService.lastError,
          duration: 1800
        });
        return;
      }
      this.comments = list;
      this.commentLimit = 20;
    });
  }

  private async postComment(text: string): Promise<boolean> {
    if (text.length === 0) {
      return false;
    }
    const ok: boolean = await CommentService.post(this.itemId, 'App用户', text);
    if (!this.disposed) {
      this.toast(ok ? '评论已提交，等待审核' : '评论提交失败');
      if (ok) {
        this.loadComments();
      }
    }
    return ok;
  }

  private async loadRelated(): Promise<void> {
    const kw: string = this.detail.tags.length > 0 ? this.detail.tags[0] :
      (this.fallbackCats.length > 0 ? this.fallbackCats.split(',')[0].trim() : '');
    let out: PostItem[] = [];
    if (kw.length > 0) {
      try {
        const res: PageResult = await FeedService.loadSearch(kw, 1);
        for (let i = 0; i < res.items.length && out.length < 4; i++) {
          if (res.items[i].id !== this.itemId) {
            out.push(res.items[i]);
          }
        }
      } catch (e) {
        out = [];
      }
    }
    if (out.length === 0) {
      // 标签搜索无结果时回退首页同频道/同作者
      try {
        const home: PageResult = await FeedService.loadHome(1);
        for (let i = 0; i < home.items.length && out.length < 4; i++) {
          const it: PostItem = home.items[i];
          if (it.id === this.itemId) {
            continue;
          }
          if (it.categories.indexOf(this.fallbackCats) >= 0 || it.author === this.fallbackAuthor) {
            out.push(it);
          }
        }
        for (let i = 0; i < home.items.length && out.length < 4; i++) {
          if (home.items[i].id !== this.itemId && out.indexOf(home.items[i]) < 0) {
            out.push(home.items[i]);
          }
        }
      } catch (e) {
      }
    }
    if (this.disposed) {
      return;
    }
    this.related = out;
  }

  /**
   * 进全屏播放页：位置以内联播放器回报的当前进度为准（没有就退回断点），
   * 播放页从这儿接着播，不再每次从头开始。
   */
  /** 内联起播位置：从全屏页返回时优先用同步记录的断点，其次用持久化断点 */
  private resumeKeyOf(index: number): string {
    return index > 0 ? this.itemId + '#v' + (index + 1).toString() : this.itemId;
  }

  private inlineStartMs(): number {
    const resumeKey: string = this.resumeKeyOf(this.activeVideo);
    const lastId: string = AppStorage.get<string>('playerLastId') ?? '';
    if (lastId === resumeKey) {
      const lastPos: number = AppStorage.get<number>('playerLastPos') ?? 0;
      if (lastPos > 3000) {
        return lastPos;
      }
    }
    return Store.resumeOf(resumeKey);
  }
  onPageHide(): void {
  }

  onPageShow(): void {
  }

  /**
   * 进入全屏页：全屏按钮只留控制条内一个（原浮层按钮与控制条按钮重复，且其一未接线）。
   * landscape 按内联画面比例预判，播放器页据此在画面创建前定好方向，避免旋转后缓冲拉伸变形。
   */
  private async openPlayer(): Promise<void> {
    const playlist: string = await VideoDownloadService.playlistOfAsync(this.itemId, this.activeVideo);
    const online: string = this.detail.videoUrls.length > this.activeVideo ?
      this.detail.videoUrls[this.activeVideo] : this.detail.videoUrl;
    let videoDir: string = playlist;
    if (videoDir.length > 0 && !(await VideoDownloadService.keyReadyOfAsync(this.itemId, this.activeVideo))) {
      const ready: boolean = await VideoDownloadService.ensureKey(this.itemId, online, this.activeVideo);
      if (!ready) {
        videoDir = '';
        if (online.length === 0) {
          this.toast('离线缓存缺少密钥，请联网后重新下载');
          return;
        }
        this.toast('离线密钥缺失，已切换在线播放');
      }
    }
    const params: PlayerParams = new PlayerParams();
    params.videoDir = videoDir;
    params.url = videoDir.length > 0 ? '' : online;
    params.title = this.detail.title.length > 0 ? this.detail.title : this.fallbackTitle;
    params.id = this.itemId;
    params.pageUrl = this.url;
    params.videoIndex = this.activeVideo;
    params.resumeId = this.resumeKeyOf(this.activeVideo);
    params.startMs = this.inlineStartMs();
    Nav.push('player', params);
  }
  onPlayerClosed(): void {
    // 无内联播放器后无需交接时序：全屏页已把进度写回断点，直接刷新「继续播放」标签
    this.miniDismissed = false;
    this.resumeMs = Store.resumeOf(this.resumeKeyOf(this.activeVideo));
  }

  /** 打开全屏图集：正文图与缩略条共用一个入口，保持索引同步 */
  private openGallery(index: number): void {
    this.galleryIndex = index;
    this.showGallery = true;
  }

  /**
   * 正文内链：站内 /archives/ 继续用详情页压栈，其余 http(s) 交给系统浏览器。
   * 不支持的 scheme（mailto、javascript 等）只提示，不静默失败。
   */
  private openContentLink(href: string): void {
    if (href.indexOf('/archives/') >= 0) {
      const match: RegExpExecArray | null = new RegExp('/archives/(\\d+)').exec(href);
      const params: DetailParams = new DetailParams();
      params.url = href;
      params.id = match !== null ? match[1] : '';
      Nav.push('detail', params);
      return;
    }
    if (href.startsWith('http://') || href.startsWith('https://')) {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const want: Want = {
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: href
      };
      ctx.startAbility(want).catch(() => {
        this.toast('没有可用的浏览器');
      });
      return;
    }
    this.toast('暂不支持打开该链接');
  }

  aboutToDisappear(): void {
    this.disposed = true;
  }

  private async load(): Promise<void> {
    if (this.url.length === 0) {
      this.loading = false;
      this.error = '缺少内容地址';
      return;
    }
    this.loading = true;
    this.error = '';
    try {
      const d: PostDetail = await SiteService.loadDetail(this.url);
      if (this.disposed) {
        return;
      }
      this.detail = d;
      this.refreshImages();
      this.offline = false;
      this.imageBudget = 8;
      this.activeVideo = 0;
      this.resumeMs = Store.resumeOf(this.resumeKeyOf(this.activeVideo));
      this.recordHistory();
      // 正文加载完再异步取相关推荐，不阻塞首屏
      this.loadRelated();
      this.loadComments();
    } catch (e) {
      if (this.disposed) {
        return;
      }
      const cached: PostDetail | null = OfflineService.load(this.itemId);
      if (cached !== null) {
        this.detail = cached;
        this.refreshImages();
        this.offline = true;
        this.imageBudget = 8;
        this.activeVideo = 0;
        this.loading = false;
        this.error = '';
        return;
      }
      const err = e as Error;
      this.error = err.message.length > 0 ? err.message : '内容加载失败';
    }
    if (!this.disposed) {
      this.loading = false;
    }
  }

  private recordHistory(): void {
    const item: PostItem = {
      id: this.itemId,
      url: this.url,
      title: this.detail.title.length > 0 ? this.detail.title : this.fallbackTitle,
      cover: this.detail.cover.length > 0 ? this.detail.cover : this.fallbackCover,
      author: this.detail.author,
      dateText: this.detail.dateText,
      dateIso: this.fallbackDate,
      categories: this.detail.section.length > 0 ? this.detail.section : this.fallbackCats,
      badge: ''
    };
    Store.addHistory(item);
  }

  private copyLink(): void {
    this.haptic();
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.url);
    pasteboard.getSystemPasteboard().setData(data).then(() => {
      this.toast('链接已复制');
    }).catch(() => {
      this.toast('复制失败');
    });
  }

  private openBrowser(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const want: Want = {
      action: 'ohos.want.action.viewData',
      entities: ['entity.system.browsable'],
      uri: this.url
    };
    ctx.startAbility(want).catch(() => {
      this.toast('没有可用的浏览器');
    });
  }

  /** 轻触感：收藏 / 复制等确认动作 */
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

  private toast(msg: string): void {
    Feedback.toast(this.getUIContext(), msg);
  }

  /** 详情变化时重建图片地址缓存并同步给全屏图集的数据源 */
  private refreshImages(): void {
    const list: string[] = [];
    for (let i = 0; i < this.detail.blocks.length; i++) {
      if (this.detail.blocks[i].kind === 'image') {
        list.push(this.detail.blocks[i].src);
      }
    }
    this.imageList = list;
    this.gallerySource.setItems(list);
  }

  private images(): string[] {
    return this.imageList;
  }

  /** 详情时间：优先用详情里的日期文本（站点可能给 ISO，也可能给人读串），再回退列表带来的 ISO */
  private dateLabel(): string {
    if (this.detail.dateText.length > 0) {
      const normalized: string = Fmt.shortDate(this.detail.dateText, '');
      return normalized.length > 0 ? normalized : this.detail.dateText;
    }
    return Fmt.shortDate(this.fallbackDate, '');
  }

  /** 元信息：作者与日期合成一段，缺一不补分隔点 */
  private metaLine(): string {
    const a: string = this.detail.author.length > 0 ? this.detail.author : this.fallbackAuthor;
    const d: string = this.dateLabel();
    if (a.length > 0 && d.length > 0) {
      return a + ' · ' + d;
    }
    return a.length > 0 ? a : d;
  }

  /** Hero 行收藏钮：收藏/离线入队逻辑与旧行动条一致 */
  private toggleFavFromHero(): void {
    this.haptic();
    Store.toggleFavorite(this.currentItem()).then((added: boolean) => {
      this.isFav = added;
      if (added) {
        if (this.offline || OfflineService.has(this.itemId)) {
          this.getUIContext().getPromptAction().showToast({
            message: '已是离线内容，无需重复缓存',
            duration: 1600
          });
          return;
        }
        const queued: boolean = OfflineService.enqueue(this.currentItem(), this.detail);
        this.getUIContext().getPromptAction().showToast({
          message: queued ? '已加入离线缓存队列' : '已在离线队列中',
          duration: 1600
        });
      }
      // 取消收藏只改本机收藏关系，保留离线文件与下载队列，交由「设置 → 离线缓存」统一管理。
    });
  }

  /** 稍后再看：从行动条移到顶栏「更多」，业务调用与文案完全照旧 */
  private toggleLater(): void {
    Store.toggleLater(this.currentItem()).then((added: boolean) => {
      this.isLater = added;
      this.getUIContext().getPromptAction().showToast({
        message: added ? '已加入稍后再看' : '已移出稍后再看',
        duration: 1400
      });
    });
  }

  /** 顶栏「更多」：系统菜单承载复制 / 浏览器 / 稍后，行动条保持三个元素 */
  private moreMenu(): MenuElement[] {
    const items: MenuElement[] = [
      {
        value: '复制链接',
        action: () => {
          this.copyLink();
        }
      },
      {
        value: '用浏览器打开',
        action: () => {
          this.openBrowser();
        }
      },
      {
        value: this.isLater ? '移出稍后再看' : '稍后再看',
        action: () => {
          this.toggleLater();
        }
      }
    ];
    return items;
  }

  private channelTitle(): string {
    if (this.detail.section.length > 0) {
      return this.detail.section;
    }
    return '每日大赛';
  }

  private tagLine(): string {
    let s: string = '';
    for (let i = 0; i < this.detail.tags.length; i++) {
      s = i === 0 ? this.detail.tags[i] : s + '  /  ' + this.detail.tags[i];
    }
    return s;
  }

  private currentItem(): PostItem {
    const item: PostItem = {
      id: this.itemId,
      url: this.url,
      title: this.detail.title,
      cover: this.detail.cover,
      author: this.detail.author,
      dateText: this.detail.dateText,
      dateIso: this.fallbackDate,
      categories: this.detail.section,
      badge: ''
    };
    return item;
  }

  private indexOfImage(src: string): number {
    const list: string[] = this.images();
    for (let i = 0; i < list.length; i++) {
      if (list[i] === src) {
        return i;
      }
    }
    return 0;
  }

  /**
   * 顶栏（设计稿 .topbar 409–417）
   *
   * 排版理由：
   * - 官方 HdsNavDestination 标题栏居中且字号固定，做不出设计稿「返回 + 左对齐 15/700 标题
   *   + 更多」的三段式，所以沿用 PlayerPage 已跑通的写法：hideTitleBar(true) + 自绘顶栏，
   *   返回走 Nav.pop()，系统返回手势与 onBackPressed 逻辑不变。
   * - 返回/更多都是 40×40 点击区，图标 22 / 20；用 offset 让它们各自向页面外沿借 8，
   *   等价设计稿的 margin-left:-8 / margin-right:-8，图标的光学边仍贴住 20 页边距。
   * - 「更多」用系统菜单承载复制链接 / 用浏览器打开 / 稍后再看，行动条才能只留三个元素。
   */
  private resumeText(): string {
    const total: number = Math.floor(this.resumeMs / 1000);
    const mm: number = Math.floor(total / 60);
    const ss: number = total % 60;
    return '看到 ' + mm.toString() + ':' + (ss < 10 ? '0' : '') + ss.toString();
  }

  /** 底部续播迷你条：全屏退出/重进详情且有断点时浮现，点按回全屏页从断点续播 */
  @Builder
  miniPlayerBar() {
    if (this.resumeMs > 3000 && !this.miniDismissed && !this.detailScrolling &&
      this.detail.videoUrl.length > 0 && !this.offline) {
      Column() {
        Row({ space: 10 }) {
          Stack() {
            NetImage({
              src: this.detail.cover.length > 0 ? this.detail.cover : this.fallbackCover,
              cover: true,
              alignTop: true,
              targetWidth: 120
            })
          }
          .width(40)
          .height(40)
          .borderRadius(10)
          .clip(true)
          .backgroundColor(C.surfaceHigh)

          Column({ space: 2 }) {
            Text(this.detail.title.length > 0 ? this.detail.title : this.fallbackTitle)
              .fontSize(C.fsCaption)
              .fontWeight(600)
              .fontColor(C.paper)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.resumeText())
              .fontSize(C.fsKicker)
              .fontColor(C.faint)
              .maxLines(1)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Stack({ alignContent: Alignment.Center }) {
            SymIcon({ glyph: $r('sys.symbol.xmark'), glyphSize: 16, glyphColor: C.muted, glyphWeight: 600 })
              .hitTestBehavior(HitTestMode.None)
          }
          .width(48)
          .height(48)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('关闭续播条')
          .onClick(() => {
            this.miniDismissed = true;
          })

          Stack({ alignContent: Alignment.Center }) {
            SymIcon({ glyph: $r('sys.symbol.play_fill'), glyphSize: 17, glyphColor: C.onFlame, glyphWeight: 700 })
              .hitTestBehavior(HitTestMode.None)
          }
          .width(48)
          .height(48)
          .backgroundColor(C.flame)
          .borderRadius(C.pill)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('继续播放')
          .onClick(() => {
            this.haptic();
            this.openPlayer();
          })
        }
        .width('100%')
        .constraintSize({ minHeight: 64 })
        .padding({ left: 10, right: 12 })
        .backgroundColor(0xE6141418)
        .border({ width: 1, color: C.line })
        .borderRadius(C.pill)
        .accessibilityText('继续播放：' + (this.detail.title.length > 0 ? this.detail.title : this.fallbackTitle))
        .onClick(() => {
          this.openPlayer();
        })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.End)
      .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, bottom: this.getUIContext().px2vp(this.bottomAvoid) + 72 })
      .hitTestBehavior(HitTestMode.Transparent)
      .transition(this.miniBarTransition)
    }
  }

  @Builder
  detailTopBar() {
    Row({ space: 12 }) {
      Stack() {
        SymIcon({
          glyph: $r('sys.symbol.chevron_left'),
          glyphSize: 22,
          glyphColor: C.paper,
          glyphWeight: 600
        })
      }
      .width(40)
      .height(40)
      .offset({ x: -8 })
      .accessibilityRole(AccessibilityRoleType.BACK_BUTTON)
      .accessibilityText('返回')
      .responseRegion({ x: -4, y: -4, width: 48, height: 48 })
      .onClick(() => {
        Nav.pop();
      })

      Text(this.channelTitle())
        .fontSize(C.fsBodySm)
        .fontWeight(700)
        .letterSpacing(-0.15)
        .fontColor(C.paper)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      // 「更多」：三个 4 圆点自绘（4×3 + 3.5×2 ≈ 19，贴近设计稿 20 的图标尺寸）
      Stack() {
        Row({ space: 3.5 }) {
          Column()
            .width(4)
            .height(4)
            .borderRadius(2)
            .backgroundColor(C.muted)
          Column()
            .width(4)
            .height(4)
            .borderRadius(2)
            .backgroundColor(C.muted)
          Column()
            .width(4)
            .height(4)
            .borderRadius(2)
            .backgroundColor(C.muted)
        }
      }
      .width(40)
      .height(40)
      .offset({ x: 8 })
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText('更多')
      .responseRegion({ x: -4, y: -4, width: 48, height: 48 })
      .bindMenu(this.moreMenu())
    }
    .width('100%')
    .height(this.getUIContext().px2vp(this.topAvoid) + 56)
    // 标题栏常驻隐藏后内容从窗口顶开始，这里把状态栏高度补回来，
    // 否则「返回 / 标题 / 更多」会压到状态栏图标上。
    .padding({ top: this.getUIContext().px2vp(this.topAvoid), left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
    .alignItems(VerticalAlign.Center)
    // 滚动模糊：静止透明（露出下方地面色），滚过 20vp 后玻璃强面浮现，200ms 过渡
    .backgroundColor(this.topScrolled ? Light.glassStrong : Color.Transparent)
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
    .border({ width: { bottom: 1 }, color: { bottom: this.topScrolled ? Light.glassLine : Color.Transparent } })
    .animation({ duration: Motion.duration(C.durFast), curve: Curve.EaseOut })
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.TopStart }) {
        Column() {
          if (this.loading) {
            Column() {
              this.loadingView()
            }
            .padding({
              left: C.pageH + this.sidePad,
              right: C.pageH + this.sidePad,
              top: 56 + this.getUIContext().px2vp(this.topAvoid)
            })
            .width('100%')
            .layoutWeight(1)
          } else if (this.error.length > 0) {
            Column() {
              this.errorView()
            }
            .padding({
              left: C.pageH + this.sidePad,
              right: C.pageH + this.sidePad,
              top: 56 + this.getUIContext().px2vp(this.topAvoid)
            })
            .width('100%')
            .layoutWeight(1)
          } else {
            Scroll(this.scroller) {
              Column() {
                if (this.offline) {
                  Row() {
                    Text('离线内容 · 图片来自本地缓存，视频不可播放')
                      .fontSize(C.fsMicro)
                      .fontWeight(600)
                      .fontColor(C.warn)
                  }
                  .width('100%')
                  .height(30)
                  .justifyContent(FlexAlign.Center)
                  .borderRadius(C.radiusS)
                  .backgroundColor(0x14E0A23F)
                  .margin({ bottom: 12 })
                }
                // 封面版画（2026-12-30 重设计）：旧版全幅出血 400 高封面 + 压图标题，
                // 在手机上顶部 88vp（状态栏 + 顶栏）被标题栏盖住，封面只剩一条窄带可见。
                // 现在封面整张落在顶栏之下的 4:3 圆角版画里（左右各 20 页边距、1vp 描边），
                // 标题移到图下的地面色上——封面完整可见，标题也不再被图片自带文案/亮度干扰。
                Column() {
                  Stack({ alignContent: Alignment.TopStart }) {
                    NetImage({
                      src: this.detail.cover.length > 0 ? this.detail.cover : this.fallbackCover,
                      cover: true,
                      alignTop: true,
                      targetWidth: 1080
                    })
                      .width('100%')
                      .height('100%')
                  }
                  .width('100%')
                  .aspectRatio(4 / 3)
                  .backgroundColor(C.raised)
                  .border({ width: 1, color: C.line })
                  .borderRadius(C.radiusL)
                  .clip(true)
                }
                .width('100%')
                .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })

                Column({ space: 0 }) {
                  // 标题：图下地面色，24/800、行高 32、最多 3 行；长标题不再被压图截成 2 行
                  Text(this.detail.title.length > 0 ? this.detail.title : this.fallbackTitle)
                    .width('100%')
                    .fontSize(C.fsDisplay)
                    .fontWeight(800)
                    .letterSpacing(T.trackTitle)
                    .lineHeight(T.displayLine)
                    .fontColor(C.paper)
                    .maxLines(3)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .margin({ top: 18 })
                  // 元信息紧跟标题：频道 · 作者 · 日期 · 图数
                  Text((this.detail.section.length > 0 ? this.detail.section : '每日大赛') + ' · ' +
                    this.metaLine() +
                    (this.detail.imageCount > 0 ? ' · ' + this.detail.imageCount.toString() + ' 图' : ''))
                    .fontSize(C.fsCaption)
                    .letterSpacing(T.trackMeta)
                    .fontColor(C.muted)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                    .margin({ top: 10 })
                  // 主行动：大播放钮（进全屏页续播）+ 收藏 + 复制
                  if (this.detail.videoUrl.length > 0 && !this.offline) {
                    Row({ space: 10 }) {
                      Row({ space: 8 }) {
                        SymIcon({ glyph: $r('sys.symbol.play_fill'), glyphSize: 17, glyphColor: C.onFlame, glyphWeight: 700 })
                          .hitTestBehavior(HitTestMode.None)
                        Text(this.resumeMs > 3000 ? '继续播放' : '播放')
                          .fontSize(C.fsBodySm)
                          .fontWeight(700)
                          .fontColor(C.onFlame)
                      }
                      .layoutWeight(1)
                      .height(52)
                      .justifyContent(FlexAlign.Center)
                      .backgroundColor(C.flame)
                      .borderRadius(C.pill)
                      .accessibilityRole(AccessibilityRoleType.BUTTON)
                      .accessibilityText('播放视频')
                      .onClick(() => {
                        this.haptic();
                        this.openPlayer();
                      })

                      Stack({ alignContent: Alignment.Center }) {
                        SymIcon({
                          glyph: this.isFav ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'),
                          glyphSize: 20,
                          glyphColor: this.isFav ? C.flame : C.paper,
                          glyphWeight: 600
                        })
                          .hitTestBehavior(HitTestMode.None)
                      }
                      .width(52)
                      .height(52)
                      .backgroundColor(C.surfaceHigh)
                      .border({ width: 1, color: C.lineStrong })
                      .borderRadius(C.pill)
                      .accessibilityRole(AccessibilityRoleType.BUTTON)
                      .accessibilityText(this.isFav ? '取消收藏' : '收藏')
                      .accessibilitySelected(this.isFav)
                      .onClick(() => {
                        this.toggleFavFromHero();
                      })

                      Stack({ alignContent: Alignment.Center }) {
                        SymIcon({ glyph: $r('sys.symbol.arrowshape_turn_up_right'), glyphSize: 19, glyphColor: C.paper, glyphWeight: 500 })
                          .hitTestBehavior(HitTestMode.None)
                      }
                      .width(52)
                      .height(52)
                      .backgroundColor(C.surfaceHigh)
                      .border({ width: 1, color: C.lineStrong })
                      .borderRadius(C.pill)
                      .accessibilityRole(AccessibilityRoleType.BUTTON)
                      .accessibilityText('复制链接')
                      .onClick(() => {
                        this.copyLink();
                      })
                    }
                    .width('100%')
                    .margin({ top: 16 })
                  }

                  if (!this.offline && this.detail.videoUrls.length > 1) {
                    Flex({ wrap: FlexWrap.Wrap }) {
                      ForEach(this.detail.videoUrls, (url: string, index: number) => {
                        Text('视频 ' + (index + 1).toString())
                          .fontSize(C.fsSub)
                          .fontWeight(700)
                          .fontColor(index === this.activeVideo ? C.onFlame : C.muted)
                          .height(48)
                          .textAlign(TextAlign.Center)
                          .padding({ left: 16, right: 16, top: 12, bottom: 12 })
                          .backgroundColor(index === this.activeVideo ? C.flame : C.surface)
                          .border({ width: 1, color: index === this.activeVideo ? C.flame : C.lineStrong })
                          .borderRadius(C.pill)
                          .margin({ right: 8, bottom: 8 })
                          .accessibilityRole(AccessibilityRoleType.BUTTON)
                          .accessibilityText('切换到视频 ' + (index + 1).toString())
                          .accessibilitySelected(index === this.activeVideo)
                          .onClick(() => {
                            this.activeVideo = index;
                            this.resumeMs = Store.resumeOf(this.resumeKeyOf(index));
                          })
                      }, (url: string) => url)
                    }
                    .width('100%')
                    .margin({ top: 12 })
                  }

                }
                .width('100%')
                .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })

                Column() {
                  if (SiteConfig.DOWNLOAD_ENABLED && this.detail.videoUrl.length > 0 && !this.offline) {
                    Column({ space: 8 }) {
                      Row() {
                        Text(this.dlLabel())
                          .fontSize(C.fsSub)
                          .fontWeight(600)
                          .fontColor(C.paper)
                          .maxLines(2)
                          .textAlign(TextAlign.Center)
                      }
                      .width('100%')
                      .constraintSize({ minHeight: 48 })
                      .padding({ left: 16, right: 16, top: 12, bottom: 12 })
                      .justifyContent(FlexAlign.Center)
                      .borderRadius(C.radiusM)
                      .backgroundColor(C.surface)
                      .border({ width: 1, color: C.lineStrong })
                      .accessibilityRole(AccessibilityRoleType.BUTTON)
                      .accessibilityText(this.dlLabel())
                      .onClick(() => {
                        this.downloadVideo();
                      })
                    }
                    .width('100%')
                    .margin({ top: 10 })
                  }

                  DetailBody({
                    blocks: this.detail.blocks,
                    imageBudget: this.imageBudget,
                    imageCount: this.detail.imageCount,
                    onLink: (href: string) => {
                      this.openContentLink(href);
                    },
                    onImage: (idx: number) => {
                      this.openGallery(idx);
                    },
                    onLoadMore: () => {
                      this.imageBudget += 8;
                    }
                  })

                  DetailGalleryStrip({
                    images: this.images(),
                    current: this.galleryIndex,
                    tags: this.tagLine(),
                    onSelect: (idx: number) => {
                      this.openGallery(idx);
                    }
                  })

                  if (this.related.length > 0) {
                    DetailRelated({
                      related: this.related,
                      onOpen: (it: PostItem) => {
                        const params: DetailParams = new DetailParams();
                        params.url = it.url;
                        params.id = it.id;
                        params.title = it.title;
                        params.cover = it.cover;
                        params.author = it.author;
                        params.dateIso = it.dateIso;
                        params.categories = it.categories;
                        Nav.push('detail', params);
                      }
                    })
                    .margin({ top: 10 })
                  }

                  DetailComments({
                    comments: this.comments,
                    onSend: (text: string): Promise<boolean> => {
                      return this.postComment(text);
                    }
                  })
                  .margin({ top: 24 })

                  Row({ space: 10 }) {
                    Divider().color(C.line).width(20)
                    Text('内容由站点提供 · 客户端原生渲染')
                      .fontSize(C.fsMicro)
                      .letterSpacing(T.trackMeta)
                      .fontColor(C.faint)
                    Divider().color(C.line).layoutWeight(1)
                  }
                  .width('100%')
                  .margin({ top: 24, bottom: 8 })
                }
                .width('100%')
                .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
              }
              .width('100%')
              // 顶部留白 = 浮层顶栏高（56 + 状态栏）：封面/正文静止时全部位于顶栏之下，
              // 只有滚动时才从半透明毛玻璃下方穿过（旧版加载后 top 为 0，头图被标题栏遮住）。
            .padding({ top: 56 + this.getUIContext().px2vp(this.topAvoid), left: 0, right: 0, bottom: 18 })
            }
            .onScrollEdge((side: Edge) => {
              if (side === Edge.Bottom && this.imageBudget < this.detail.imageCount) {
                this.imageBudget += 8;
              }
            })
            .onDidScroll((_scrollOffsetX: number, scrollOffsetY: number) => {
              const scrolled: boolean = scrollOffsetY > 20;
              if (scrolled !== this.topScrolled) {
                this.topScrolled = scrolled;
              }
            })
            .onScrollStart(() => {
              if (!this.detailScrolling) {
                this.detailScrolling = true;
              }
            })
            .onScrollStop(() => {
              if (this.detailScrolling) {
                this.detailScrolling = false;
              }
            })
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
            .layoutWeight(1)
            .width('100%')
            .onAreaChange((oldArea: Area, newArea: Area) => {
            })
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(C.ground)


        // 顶栏浮在滚动区之上（静止透明、滚动后毛玻璃），内容从其下方穿过
        this.detailTopBar()
        this.miniPlayerBar()
      }
      .width('100%')
      .height('100%')
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const width: number = Number(newArea.width);
        if (width > 0) {
          this.sidePad = Layout.readSidePad(width);
        }
      })
      .bindContentCover($$this.showGallery, this.galleryView(), {
        modalTransition: ModalTransition.DEFAULT,
        onDisappear: () => {
        }
      })
    }
    // 顶栏自绘：官方标题栏常驻隐藏，避免 56 高点位被系统标题栏再占一次；
    // 返回手势 / onBackPressed / onReady 全部保留，返回键自己走 Nav.pop()
    .hideTitleBar(true)
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .onShown(() => {
    })
    .bindToScrollable([this.scroller])
    .onBackPressed(() => {
      if (this.showGallery) {
        this.showGallery = false;
        return true;
      }
      return false;
    })
    .onReady((ctx: NavDestinationContext) => {
      if (ctx !== undefined && ctx !== null && ctx.pathInfo !== undefined) {
        const p: DetailParams = ctx.pathInfo.param as DetailParams;
        if (p !== undefined && p !== null && this.url.length === 0) {
          this.url = p.url ?? '';
          this.itemId = p.id ?? '';
          this.fallbackTitle = p.title ?? '';
          this.fallbackCover = p.cover ?? '';
          this.fallbackAuthor = p.author ?? '';
          this.fallbackDate = p.dateIso ?? '';
          this.fallbackCats = p.categories ?? '';
          this.isFav = Store.isFavorite(this.itemId);
          this.isLater = Store.isLater(this.itemId);
          this.load();
        }
      }
    })
    .onShown(() => {
    })
    .onHidden(() => {
    })
  }

  /** 加载骨架：按新结构摆位（16:9 视频框 / 两行标题 / 46 行动条 / 正文行） */
  @Builder
  loadingView() {
    Column() {
      Text('LOADING')
        .fontSize(C.fsKicker)
        .fontWeight(700)
        .letterSpacing(T.trackKicker)
        .fontColor(C.faint)
        .margin({ top: 24, bottom: 14 })
      Column({ space: 12 }) {
        Row()
          .width('100%')
          .height(300)
          .borderRadius(C.radiusL)
          .backgroundColor(C.surface)
        Row().width('44%').height(9).borderRadius(4).backgroundColor(C.surface)
        Row().width('94%').height(20).borderRadius(5).backgroundColor(C.surface)
        Row().width('68%').height(20).borderRadius(5).backgroundColor(C.surface)
        Row({ space: 10 }) {
          Row().layoutWeight(1).height(46).borderRadius(C.pill).backgroundColor(C.surface)
          Row().width(46).height(46).borderRadius(C.pill).backgroundColor(C.surface)
          Row().width(46).height(46).borderRadius(C.pill).backgroundColor(C.surface)
        }
        .width('100%')
        Row().width('100%').height(12).backgroundColor(C.surface)
        Row().width('92%').height(12).backgroundColor(C.surface)
        Row().width('78%').height(12).backgroundColor(C.surface)
      }
      .width('100%')
      .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: 4 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  errorView() {
    Column({ space: 12 }) {
      Text('内容加载失败')
        .fontSize(C.fsTitle)
        .fontWeight(800)
        .fontColor(C.paper)
      Text(this.error)
        .fontSize(C.fsSub)
        .lineHeight(20)
        .fontColor(C.muted)
        .textAlign(TextAlign.Center)
      Text('重试')
        .fontSize(C.fsSub)
        .fontWeight(800)
        .fontColor(C.onFlame)
        .constraintSize({ minHeight: 48 })
        .padding({ left: 26, right: 26, top: 12, bottom: 12 })
        .borderRadius(C.pill)
        .backgroundColor(C.flame)
        .margin({ top: 6 })
        .textAlign(TextAlign.Center)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText('重试加载')
        .onClick(() => {
          this.load();
        })
      Text('在浏览器中打开')
        .fontSize(C.fsSub)
        .fontWeight(600)
        .fontColor(C.paper)
        .constraintSize({ minHeight: 48 })
        .padding({ left: 16, right: 16, top: 12, bottom: 12 })
        .backgroundColor(C.surface)
        .border({ width: 1, color: C.lineStrong })
        .borderRadius(C.pill)
        .textAlign(TextAlign.Center)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText('在浏览器中打开')
        .onClick(() => {
          this.openBrowser();
        })
    }
    .width('100%')
    // 多语言/长文案下的宽度：贴住页面安全边，不再用固定 36 内缩把正文压成窄条
    .padding({ left: C.pageH + 12 + this.sidePad, right: C.pageH + 12 + this.sidePad })
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  galleryView() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(C.ground)

      Swiper() {
        LazyForEach(this.gallerySource, (src: string, index: number) => {
          Stack() {
            // 背景：同一张图模糊铺满，替代纯黑边
            NetImage({ src: src, cover: true, targetWidth: 720, blurAmount: 28, dim: 0.8, alt: '' })
            // 前景：原比例完整显示
            NetImage({ src: src, cover: false, targetWidth: 1440, alt: '图集第 ' + (index + 1).toString() + ' 张' })
          }
          .width('100%')
          .height('100%')
        }, (src: string) => src)
      }
      .cachedCount(1)
      .index(this.galleryIndex)
      .loop(false)
      .indicator(false)
      .onChange((index: number) => {
        this.galleryIndex = index;
      })
      .width('100%')
      .height('100%')

      Column()
        .width('100%')
        .height(120)
        .linearGradient({
          angle: 180,
          colors: [[0xB0000000, 0.0], [0x00000000, 1.0]]
        })

      Row() {
        Text(Fmt.pad2(this.galleryIndex + 1) + ' / ' + Fmt.pad2(this.images().length))
          .fontSize(C.fsSub)
          .letterSpacing(T.trackKicker)
          .fontColor(C.paper)
        Blank()
        Stack({ alignContent: Alignment.Center }) {
          SymIcon({ glyph: $r('sys.symbol.xmark'), glyphSize: C.iconM, glyphColor: C.paper, glyphWeight: 500 })
        }
        .width(48)
        .height(48)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText('关闭图集')
        .onClick(() => {
          this.showGallery = false;
        })
      }
      .width('100%')
      .padding({ left: 20, right: 4, top: this.getUIContext().px2vp(this.topAvoid) + 6 })
    }
    .width('100%')
    .height('100%')
  }
}

/** routerMap 入口：DetailPage 由 HdsNavigation 按 name 懒加载 */
@Builder
export function DetailBuilder(name: string, param: Object) {
  DetailPage({ incoming: param })
}
