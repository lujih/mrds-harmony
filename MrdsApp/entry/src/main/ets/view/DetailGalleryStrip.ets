import { C, Fmt, T } from '../common/Theme';
import { NetImage } from './NetImage';
import { StringSource } from './StringSource';

/**
 * 详情图集缩略条（对齐设计稿 .gallery-head 465–468 + .gallery 469–475）
 *
 * 排版理由：
 * - 头行左右两端：「图集 · N」与「左右滑动」同款 10/700、字距 0.7、C.faint，
 *   右侧这句是操作提示，正好对应下面这条可横向滚动的缩略条。
 * - 缩略条用横向 Scroll + Row：每格 118×72（412 宽屏下三格 + 两道 8 间距正好 370，
 *   落在 372 的内容宽里），既是设计稿的三列观感，又能真的左右滑动看完整图集。
 * - 当前项用 1.5vp C.flame 描边（不发光、不加阴影），右下角「02 / 10」
 *   9/700 + 0xB8F4F0E8 只出现在当前项，作为「正在看第几张」的锚点。
 * - 点击仍然只是切图回调，不新增任何业务逻辑。
 */
@Component
export struct DetailGalleryStrip {
  @Prop @Watch('onImagesChanged') images: string[] = [];
  @Prop current: number = 0;
  /** 站点标签，非空时在图集下补一行小字，保持数据不丢 */
  @Prop tags: string = '';
  onSelect: (index: number) => void = () => {};
  private source: StringSource = new StringSource();

  aboutToAppear(): void {
    this.source.setItems(this.images);
  }

  onImagesChanged(): void {
    this.source.setItems(this.images);
  }

  private countLabel(): string {
    return '图集 · ' + this.images.length.toString();
  }

  private ordinalLabel(): string {
    return Fmt.pad2(this.current + 1) + ' / ' + Fmt.pad2(this.images.length);
  }

  build() {
    Column() {
      if (this.images.length > 0) {
        Row() {
          Text(this.countLabel())
            .fontSize(C.fsKicker)
            .fontWeight(700)
            .letterSpacing(0.7)
            .fontColor(C.faint)
          Blank()
          Text('左右滑动')
            .fontSize(C.fsKicker)
            .fontWeight(700)
            .letterSpacing(0.7)
            .fontColor(C.faint)
        }
        .width('100%')
        .margin({ top: 16 })

        List({ space: 8 }) {
          LazyForEach(this.source, (src: string, idx: number) => {
            ListItem() {
              Stack({ alignContent: Alignment.BottomEnd }) {
                NetImage({ src: src, cover: true, targetWidth: 240 })
                if (idx === this.current) {
                  Text(this.ordinalLabel())
                    .fontSize(C.fsMicro)
                    .fontWeight(700)
                    .letterSpacing(0.7)
                    .fontColor(0xB8F4F0E8)
                    .margin({ right: 7, bottom: 5 })
                }
              }
              .width(118)
              .height(72)
              .borderRadius(C.radiusM)
              .clip(true)
              .backgroundColor(C.surface)
              .border({ width: idx === this.current ? 1.5 : 0, color: C.flame })
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText('图集第 ' + (idx + 1).toString() + ' 张')
              .accessibilitySelected(idx === this.current)
              .onClick(() => {
                this.onSelect(idx);
              })
            }
          }, (src: string) => src)
        }
        .listDirection(Axis.Horizontal)
        .cachedCount(2)
        .scrollBar(BarState.Off)
        .width('100%')
        .height(72)
        .margin({ top: 8 })
      }

      if (this.tags.length > 0) {
        Scroll() {
          Row({ space: 8 }) {
            ForEach(this.tags.split(' / '), (tag: string) => {
              Text(tag)
                .fontSize(C.fsMicro)
                .fontColor(C.muted)
                .height(30)
                .padding({ left: 12, right: 12 })
                .backgroundColor(C.surface)
                .border({ width: 1, color: C.line })
                .borderRadius(C.pill)
                .textAlign(TextAlign.Center)
            }, (tag: string) => tag)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .margin({ top: 14 })
      }
    }
    .width('100%')
  }
}
