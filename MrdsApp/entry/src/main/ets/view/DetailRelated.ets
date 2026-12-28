import { C, T } from '../common/Theme';
import { PostItem } from '../model/Models';
import { NetImage } from './NetImage';

/**
 * 详情页「继续阅读」（对齐设计稿 .section-head-sm 356–365 + .related 476–477）
 *
 * 排版理由：
 * - 分节头改成设计稿的小号形态：主标 15/800，副标「MORE · N 条」9/700、
 *   字距 1.3（T.trackKicker）、C.faint，上 16 下 6，比旧的 20/800 更贴详情页层级。
 * - 相关行：缩略图 52×52、10 圆角（--radius-s），标题 13/18（1.35 行高）最多两行，
 *   元信息 10 / C.faint；行内边距 8 上 8 下，行间用 1vp 0x10FFFFFF 分隔，
 *   最后一行不画线（等价设计稿 .feed-row:last-child{border-bottom:0}）。
 * - 每行仍是整行可点，回调原样抛给页面，不涉及数据层。
 */
@Component
export struct DetailRelated {
  @Prop related: PostItem[] = [];
  onOpen: (item: PostItem) => void = () => {};

  private metaLine(item: PostItem): string {
    const a: string = item.author.length > 0 ? item.author : '每日大赛';
    const d: string = item.dateText.length > 0 ? item.dateText : '';
    return d.length > 0 ? a + ' · ' + d : a;
  }

  build() {
    Column() {
      // 分节头：15/800 + MORE · N 条
      Column() {
        Text('相似内容')
          .fontSize(C.fsBodySm)
          .fontWeight(800)
          .fontColor(C.paper)
        Text(this.related.length.toString() + ' 条相关内容')
          .fontSize(C.fsMicro)
          .fontWeight(700)
          .letterSpacing(T.trackKicker)
          .fontColor(C.faint)
          .margin({ top: 3 })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ top: 16, bottom: 10 })

      Scroll() {
        Row({ space: 12 }) {
          ForEach(this.related, (item: PostItem) => {
            Column({ space: 6 }) {
              Stack() {
                NetImage({ src: item.cover, cover: true, targetWidth: 240 })
              }
              .width(118)
              .height(158)
              .borderRadius(C.radiusM)
              .clip(true)
              .backgroundColor(C.surfaceHigh)

              Text(item.title.length > 0 ? item.title : '未命名内容')
                .fontSize(C.fsCaption)
                .fontWeight(600)
                .lineHeight(18)
                .fontColor(C.paper)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width(118)

              Text(this.metaLine(item))
                .fontSize(C.fsMicro)
                .fontColor(C.faint)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width(118)
            }
            .alignItems(HorizontalAlign.Start)
            .width(118)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .accessibilityGroup(true)
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityText((item.title.length > 0 ? item.title : '未命名内容') + '，' + this.metaLine(item))
            .onClick(() => {
              this.onOpen(item);
            })
          }, (item: PostItem) => item.id)
        }
        .padding({ right: 4 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
    }
    .width('100%')
  }
}
