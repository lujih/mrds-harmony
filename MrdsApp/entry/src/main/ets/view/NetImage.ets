import { image } from '@kit.ImageKit';
import { C } from '../common/Theme';
import { SymIcon } from './SymIcon';
import { ImageLoader } from '../service/ImageLoader';

/**
 * 网络图片组件：走 ImageLoader（下载 + 解码 + 缓存），支持封面填充 / 原比例 /
 * 隐私模糊与失败重试。
 */
@Component
export struct NetImage {
  @Prop @Watch('onSrcChanged') src: string = '';
  @Prop cover: boolean = true;
  @Prop privateBlur: boolean = false;
  @Prop targetWidth: number = 720;
  @Prop autoRatio: boolean = false;
  @Prop minRatio: number = 0.2;
  @Prop maxRatio: number = 8;
  /** 非 0 时对该图做高斯模糊（图集背景用） */
  @Prop blurAmount: number = 0;
  /** 不透明度（0-1），图集背景用 */
  @Prop dim: number = 1;
  /** Cover 时靠顶部对齐裁切（竖图人像头脸在上端时用，默认居中） */
  @Prop alignTop: boolean = false;
  /** 内容图片的无障碍描述；空字符串表示纯装饰/由父级卡片朗读 */
  @Prop alt: string = '';
  @StorageProp('blurCover') blurOn: boolean = false;
  @State pm: image.PixelMap | undefined = undefined;
  @State ratio: number = 1.5;
  @State failed: boolean = false;
  /** 原图高/宽比（apply 时记录），alignTop 裁切算高用 */
  @State imgRatio: number = 0;
  @State boxW: number = 0;
  @State boxH: number = 0;
  private disposed: boolean = false;
  /** 每次开始加载递增；异步结果只有与当前代际一致且组件仍存活时才能落地 */
  private generation: number = 0;

  aboutToAppear(): void {
    this.disposed = false;
    this.startLoad();
  }

  aboutToReuse(_params: Record<string, Object>): void {
    this.disposed = false;
    this.startLoad();
  }

  aboutToRecycle(): void {
    this.disposed = true;
    this.generation++;
    this.pm = undefined;
    this.failed = false;
    this.imgRatio = 0;
  }

  onSrcChanged(): void {
    this.startLoad();
  }

  /** 占位高度：命中比例缓存则按真实比例，未命中给 220vp 中性块，避免大跳变 */
  private placeholderHeight(): number {
    const hint: number = ImageLoader.ratioOf(this.src);
    if (hint > 0) {
      return Math.min(1200, Math.max(120, 350 * hint));
    }
    return 220;
  }

  private clampRatio(r: number): number {
    if (r < this.minRatio) {
      return this.minRatio;
    }
    if (r > this.maxRatio) {
      return this.maxRatio;
    }
    return r;
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.generation++;
  }

  /** 首次出现、复用、src 变化与用户点重试都从这里开始新一轮加载并清掉上一轮状态 */
  private startLoad(): void {
    const requestId: number = ++this.generation;
    this.pm = undefined;
    this.failed = false;
    this.imgRatio = 0;
    if (this.autoRatio) {
      const hint: number = ImageLoader.ratioOf(this.src);
      this.ratio = hint > 0 ? this.clampRatio(hint) : 1.5;
    }
    this.load(requestId);
  }

  private async load(requestId: number): Promise<void> {
    if (this.disposed || requestId !== this.generation) {
      return;
    }
    const src: string = this.src;
    const width: number = this.targetWidth;
    if (src.length === 0) {
      if (!this.disposed && requestId === this.generation) {
        this.failed = true;
      }
      return;
    }
    try {
      const hit: image.PixelMap | undefined = ImageLoader.cached(src, width);
      if (this.disposed || requestId !== this.generation) {
        return;
      }
      if (hit !== undefined) {
        this.apply(hit);
        return;
      }
      let pm: image.PixelMap | undefined = undefined;
      if (src.startsWith('file://')) {
        pm = await ImageLoader.loadLocal(src.substring(7), width);
      } else {
        pm = await ImageLoader.load(src, width);
      }
      // 切图/复用的旧请求晚到时，只丢弃结果，不覆盖新图的 PixelMap 或失败态。
      if (this.disposed || requestId !== this.generation) {
        return;
      }
      if (pm !== undefined) {
        this.apply(pm);
      } else {
        // ImageLoader.download 已集中重试 3 次，这里直接进入可点击重试的失败态。
        this.failed = true;
      }
    } catch (e) {
      if (!this.disposed && requestId === this.generation) {
        this.failed = true;
      }
    }
  }

  private apply(pm: image.PixelMap): void {
    this.pm = pm;
    let info: image.ImageInfo | null = null;
    try {
      info = pm.getImageInfoSync();
    } catch (e) {
      return;
    }
    if (info === null) {
      return;
    }
    if (info.size.width > 0 && info.size.height > 0) {
      this.imgRatio = info.size.height / info.size.width;
    }
    if (this.autoRatio) {
      if (info.size.width > 0 && info.size.height > 0) {
        this.ratio = this.clampRatio(info.size.height / info.size.width);
        ImageLoader.rememberRatio(this.src, info.size.width, info.size.height);
      }
    }
  }

  build() {
    if (this.autoRatio) {
      Stack() {
        this.bodyAuto()
      }
      .width('100%')
      .clip(true)
      .backgroundColor(C.surface)
    } else {
      Stack() {
        this.body()
      }
      .width('100%')
      .height('100%')
      .clip(true)
      .backgroundColor(C.surfaceHigh)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w: number = Number(newArea.width);
        const h: number = Number(newArea.height);
        if (w > 0 && h > 0) {
          this.boxW = w;
          this.boxH = h;
        }
      })
    }
  }

  /** 原比例展示：只锁宽度，高度随图片比例，避免出现上下/左右黑边 */
  @Builder
  bodyAuto() {
    if (this.pm !== undefined) {
      Image(this.pm)
        .width('100%')
        .objectFit(ImageFit.Contain)
        .accessibilityRole(AccessibilityRoleType.IMAGE)
        .accessibilityText(this.alt)
        .accessibilityLevel(this.alt.length > 0 ? 'yes' : 'no')
        .blur(this.blurAmount > 0 ? this.blurAmount : (this.privateBlur && this.blurOn ? 24 : 0))
        .opacity(this.dim)
    } else if (this.failed) {
      Column({ space: 6 }) {
        SymIcon({ glyph: $r('sys.symbol.flame'), glyphSize: C.iconM, glyphColor: C.muted, glyphWeight: 500 })
        // 大图才给「点击重试」文案；64 缩略图里塞两个字会糊成一团
        if (this.targetWidth >= 720) {
          Text('点击重试')
            .fontSize(C.fsSub)
            .fontColor(C.muted)
        }
      }
      .width('100%')
      .height(180)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        this.startLoad();
      })
    } else {
      Row()
        .width('100%')
        .height(this.placeholderHeight())
        .backgroundColor(C.surfaceHigh)
        .border({ width: 1, color: C.ruleSoft })
    }
  }

  @Builder
  body() {
    if (this.pm !== undefined && this.cover && this.alignTop && this.imgRatio > 0 && this.boxW > 0) {
      // 顶部对齐裁切：图片按容器宽等比放大、顶边对齐，底部溢出由外层 clip 裁掉（本 SDK 无 objectPosition）
      Stack({ alignContent: Alignment.TopStart }) {
        Image(this.pm)
          .width(this.boxW)
          .height(Math.max(this.boxH, this.boxW * this.imgRatio))
          .objectFit(ImageFit.Fill)
          .accessibilityRole(AccessibilityRoleType.IMAGE)
          .accessibilityText(this.alt)
          .accessibilityLevel(this.alt.length > 0 ? 'yes' : 'no')
          .blur(this.blurAmount > 0 ? this.blurAmount : (this.privateBlur && this.blurOn ? 24 : 0))
          .opacity(this.dim)
      }
      .width('100%')
      .height('100%')
    } else if (this.pm !== undefined) {
      Image(this.pm)
        .width('100%')
        .height('100%')
        .objectFit(this.cover ? ImageFit.Cover : ImageFit.Contain)
        .accessibilityRole(AccessibilityRoleType.IMAGE)
        .accessibilityText(this.alt)
        .accessibilityLevel(this.alt.length > 0 ? 'yes' : 'no')
        .blur(this.blurAmount > 0 ? this.blurAmount : (this.privateBlur && this.blurOn ? 24 : 0))
        .opacity(this.dim)
    } else {
      Stack() {
        if (this.failed) {
          Column({ space: 4 }) {
            SymIcon({
              glyph: $r('sys.symbol.flame'),
              glyphSize: this.targetWidth >= 720 ? C.iconM : C.iconS,
              glyphColor: C.muted,
              glyphWeight: 500
            })
            if (this.targetWidth >= 720) {
              Text('点击重试')
                .fontSize(C.fsSub)
                .fontColor(C.muted)
            }
          }
        } else {
          LoadingProgress()
            .width(18)
            .height(18)
            .color(0x55FFFFFF)
        }
      }
      .width('100%')
      .height('100%')
      .onClick(() => {
        if (this.failed) {
          this.startLoad();
        }
      })
    }
  }
}
