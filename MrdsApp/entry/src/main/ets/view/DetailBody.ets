import { C, Fmt, T } from '../common/Theme';
import { ContentBlock, ContentSegment } from '../model/Models';
import { NetImage } from './NetImage';

/**
 * 详情正文（对齐设计稿 .body-copy 463–464）
 *
 * 排版理由：
 * - 正文 15/26（T.bodyLine = 15 × 1.72），首段 C.paper、第二段起退到 C.muted，
 *   对应设计稿 `.body-copy p+p{color:var(--muted)}`，读完第一段自然知道后面是延伸。
 * - 段间距 12：设计稿 p+p 是 9，但客户端把段落和插图放在同一个流里，
 *   文字接图片需要更大呼吸，统一取 12 更稳。
 * - 正文图片保持原比例（NetImage autoRatio），12 圆角 + 1vp C.line 描边，
 *   与视频区同一套画框语言；右下「02 / 10」序号沿用半透明底 0xB308080A。
 * - 分批渲染策略不变：超出 imageBudget 的图片仍显示「点击加载」占位。
 */
@Component
export struct DetailBody {
  @Prop blocks: ContentBlock[] = [];
  @Prop imageBudget: number = 8;
  @Prop imageCount: number = 0;
  onImage: (index: number) => void = () => {};
  onLoadMore: () => void = () => {};
  onLink: (url: string) => void = () => {};

  private imageOrdinal(index: number): number {
    let n: number = 0;
    for (let i = 0; i < index && i < this.blocks.length; i++) {
      if (this.blocks[i].kind === 'image') {
        n++;
      }
    }
    return n;
  }

  private images(): string[] {
    const list: string[] = [];
    for (let i = 0; i < this.blocks.length; i++) {
      if (this.blocks[i].kind === 'image') {
        list.push(this.blocks[i].src);
      }
    }
    return list;
  }

  private indexOfImage(src: string): number {
    return this.images().indexOf(src);
  }

  /** 第一个非空文字块用主色，其余文案退到次级色（等价设计稿 p+p） */
  private isFirstText(index: number): boolean {
    for (let i = 0; i < index && i < this.blocks.length; i++) {
      if (this.blocks[i].kind === 'text' && this.blocks[i].text.length > 0) {
        return false;
      }
    }
    return true;
  }

  /** 只有存在真实 href 时才走 Span 分段渲染，普通段落保持单 Text。 */
  private hasLink(block: ContentBlock): boolean {
    const segs: ContentSegment[] | undefined = block.segments;
    if (segs === undefined) {
      return false;
    }
    for (let i = 0; i < segs.length; i++) {
      if (segs[i].href.length > 0) {
        return true;
      }
    }
    return false;
  }

  build() {
    Column() {
      if (this.blocks.length === 0) {
        Text('本条内容以视频为主，可直接播放上方视频。')
          .fontSize(C.fsBodySm)
          .lineHeight(22)
          .fontColor(C.faint)
          .width('100%')
      } else {
        Column({ space: 12 }) {
          ForEach(this.blocks, (block: ContentBlock, index: number) => {
            if (block.kind === 'image') {
              if (this.imageOrdinal(index) < this.imageBudget) {
                Stack({ alignContent: Alignment.BottomEnd }) {
                  NetImage({
                    src: block.src,
                    cover: false,
                    autoRatio: true,
                    targetWidth: 720,
                    alt: '正文图片 ' + (this.imageOrdinal(index) + 1).toString() +
                      '，共 ' + this.imageCount.toString() + ' 张'
                  })
                  Text(Fmt.pad2(this.indexOfImage(block.src) + 1) + ' / ' + Fmt.pad2(this.images().length))
                    .fontSize(C.fsMicro)
                    .fontWeight(700)
                    .letterSpacing(0.7)
                    .fontColor(C.paper)
                    .padding({ left: 6, right: 6, top: 3, bottom: 3 })
                    .backgroundColor(0xB308080A)
                    .borderRadius(C.pill)
                    .margin({ right: 8, bottom: 8 })
                }
                .width('100%')
                .borderRadius(C.radiusM)
                .clip(true)
                .border({ width: 1, color: C.line })
                .onClick(() => {
                  this.onImage(this.indexOfImage(block.src));
                })
              } else {
                Row() {
                  Text('图片 ' + (this.imageOrdinal(index) + 1).toString() + ' 未加载 · 点击加载')
                    .fontSize(C.fsMicro)
                    .fontColor(C.faint)
                }
                .width('100%')
                .height(72)
                .justifyContent(FlexAlign.Center)
                .borderRadius(C.radiusM)
                .backgroundColor(C.surface)
                .border({ width: 1, color: C.line })
                .onClick(() => {
                  this.onLoadMore();
                })
              }
            } else {
              if (this.hasLink(block)) {
                Text() {
                  ForEach(block.segments, (seg: ContentSegment, si: number) => {
                    Span(seg.text)
                      .fontColor(seg.href.length > 0 ? C.flame :
                        (this.isFirstText(index) ? C.paper : C.muted))
                      .decoration({
                        type: seg.href.length > 0 ? TextDecorationType.Underline : TextDecorationType.None,
                        color: C.flame
                      })
                      .onClick(() => {
                        if (seg.href.length > 0) {
                          this.onLink(seg.href);
                        }
                      })
                  }, (seg: ContentSegment, si: number) => si.toString() + seg.href)
                }
                .fontSize(C.fsBody)
                .lineHeight(T.bodyLine)
                .width('100%')
                .textAlign(TextAlign.Start)
              } else {
                Text(block.text)
                  .fontSize(C.fsBody)
                  .lineHeight(T.bodyLine)
                  .fontColor(this.isFirstText(index) ? C.paper : C.muted)
                  .width('100%')
                  .textAlign(TextAlign.Start)
              }
            }
          }, (block: ContentBlock, index: number) => {
            if (block.kind === 'image') {
              // 业务键：块序号 + 类型 + 加载态，保证预算变化时只重建需要变的那格
              return index.toString() + block.kind + block.src +
                (this.imageOrdinal(index) < this.imageBudget ? '_loaded' : '_pending');
            }
            return index.toString() + block.kind;
          })
        }
        .width('100%')

        if (this.imageCount > this.imageBudget) {
          Text('继续加载图片（剩余 ' + (this.imageCount - this.imageBudget).toString() + ' 张）')
            .fontSize(C.fsSub)
            .fontWeight(600)
            .fontColor(C.paper)
            .constraintSize({ minHeight: 48 })
            .padding({ left: 16, right: 16, top: 12, bottom: 12 })
            .borderRadius(C.pill)
            .border({ width: 1, color: C.lineStrong })
            .textAlign(TextAlign.Center)
            .margin({ top: 14 })
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityText('继续加载图片，剩余 ' + (this.imageCount - this.imageBudget).toString() + ' 张')
            .onClick(() => {
              this.onLoadMore();
            })
        }
      }
    }
    .width('100%')
    .margin({ top: 16 })
    .alignItems(HorizontalAlign.Start)
  }
}
