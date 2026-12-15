import { C, Fmt, T } from '../common/Theme';
import { DetailParams } from '../model/Nav';
import { PostItem } from '../model/Models';
import { Nav } from '../service/Nav';
import { NetImage } from './NetImage';

function openDetail(item: PostItem): void {
  const params: DetailParams = new DetailParams();
  params.id = item.id;
  params.url = item.url;
  params.title = item.title;
  params.cover = item.cover;
  params.author = item.author;
  params.dateIso = item.dateIso;
  params.categories = item.categories;
  Nav.push('detail', params);
}

/** 只有时间（20:14）——头条 kicker 右侧用 */
function clockOf(iso: string): string {
  return iso.length >= 16 ? iso.substring(11, 16) : '';
}

/**
 * 头条卡（ARENA v5）：C.surface 卡底 + 1vp C.line，16 圆角；
 * 封面固定 16:9（372×208），左上朱砂「头条」角标、右上深色角标、
 * 右下 58 号幽灵序号；卡内是 kicker 行 + 21/700 标题 + 元信息。
 */
@Component
export struct PostHero {
  @Prop item: PostItem;

  private dateOf(): string {
    return Fmt.shortDate(this.item.dateIso, this.item.dateText);
  }

  private kickerTime(): string {
    const t: string = clockOf(this.item.dateIso);
    return t.length > 0 ? t : this.dateOf();
  }

  private metaTail(): string {
    const badge: string = this.item.badge;
    return badge.length > 0 ? ' · ' + badge : '';
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.TopStart }) {
        NetImage({ src: this.item.cover, cover: true, privateBlur: true, targetWidth: 1080 })
          .width('100%')
          .height(208)

        // 角标行：左「头条」朱砂实心，右真实角标（图集张数等），中间用 Blank 撑开
        Row() {
          Text('头条')
            .fontSize(C.fsKicker)
            .fontWeight(FontWeight.Bold)
            .fontColor(C.onFlame)
            .height(24)
            .padding({ left: 9, right: 9 })
            .backgroundColor(C.flame)
            .borderRadius(C.pill)

          Blank()

          if (this.item.badge.length > 0) {
            Text(this.item.badge)
              .fontSize(C.fsKicker)
              .fontWeight(FontWeight.Bold)
              .fontColor(C.paper)
              .height(24)
              .padding({ left: 9, right: 9 })
              .backgroundColor(0x9E08080A)
              .border({ width: 1, color: 0x24FFFFFF })
              .borderRadius(C.pill)
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 12 })
        .alignItems(VerticalAlign.Top)

        // 右下：大号幽灵序号，给头条一个「本期 01」的占位感
        Column() {
          Blank()
          Text('01')
            .fontSize(58)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(-3)
            .fontColor(0x1FF4F0E8)
        }
        .width('100%')
        .height(208)
        .alignItems(HorizontalAlign.End)
        .padding({ right: 12 })
        .hitTestBehavior(HitTestMode.None)
      }
      .width('100%')
      .height(208)
      .clip(true)

      Column({ space: 8 }) {
        Row({ space: 8 }) {
          Text('头条')
            .fontSize(C.fsKicker)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(T.trackKicker)
            .fontColor(C.flame)
          Text('TOP STORY')
            .fontSize(C.fsKicker)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(T.trackKicker)
            .fontColor(C.faint)
          Blank()
          Text(this.kickerTime())
            .fontSize(C.fsKicker)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(0.4)
            .fontColor(C.faint)
        }
        .width('100%')

        Text(this.item.title)
          .width('100%')
          .fontSize(C.fsHero)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(T.trackTitle)
          .fontColor(C.paper)
          .lineHeight(T.heroLine)
          .maxLines(2)
          .maxFontScale(1.15)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Row({ space: 6 }) {
          Row()
            .width(5)
            .height(5)
            .borderRadius(C.pill)
            .backgroundColor(C.flame)
          Text(this.item.author.length > 0 ? this.item.author : '每日大赛')
            .fontSize(C.fsKicker)
            .fontColor(C.muted)
            .maxLines(1)
          Text('·')
            .fontSize(C.fsKicker)
            .fontColor(C.line)
          Text(this.dateOf() + this.metaTail())
            .fontSize(C.fsKicker)
            .fontColor(C.muted)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 15, right: 15, top: 12, bottom: 15 })
    }
    .width('100%')
    .backgroundColor(C.surface)
    .border({ width: 1, color: C.line })
    .borderRadius(C.radiusL)
    .clip(true)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
    .onClick(() => openDetail(this.item))
  }
}

/**
 * 行卡：左 64×64 缩略图（12 圆角）+ 右两行标题与元信息 + 右端时长/张数。
 * 行间 1vp 0x14FFFFFF 分隔；外层由 FeedList 统一给左右页边距。
 */
@Reusable
@Component
export struct PostRow {
  @Prop item: PostItem;

  aboutToReuse(params: Record<string, Object>): void {
    const next: PostItem | undefined = params.item as PostItem;
    if (next !== undefined) {
      this.item = next;
    }
  }

  private metaText(): string {
    const a: string = this.item.author.length > 0 ? this.item.author : '每日大赛';
    const d: string = Fmt.shortDate(this.item.dateIso, this.item.dateText);
    return d.length > 0 ? a + ' · ' + d : a;
  }

  build() {
    Row({ space: 12 }) {
      Stack() {
        NetImage({ src: this.item.cover, cover: true, privateBlur: true, targetWidth: 360 })
      }
      .width(64)
      .height(64)
      .backgroundColor(C.raised)
      .borderRadius(C.radiusM)
      .clip(true)

      Column({ space: 5 }) {
        Text(this.item.title)
          .width('100%')
          .fontSize(C.fsRowTitle)
          .fontWeight(FontWeight.Medium)
          .fontColor(C.paper)
          .lineHeight(20)
          .maxLines(2)
          .maxFontScale(1.15)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(this.metaText())
          .fontSize(C.fsKicker)
          .fontColor(C.faint)
          .maxLines(1)
          .maxFontScale(1.15)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .justifyContent(FlexAlign.Center)

      if (this.item.badge.length > 0) {
        Text(this.item.badge)
          .fontSize(C.fsMicro)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(0.5)
          .fontColor(C.faint)
          .alignSelf(ItemAlign.Start)
          .margin({ top: 3 })
      }
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 1 }, color: { bottom: 0x14FFFFFF } })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
    .onClick(() => openDetail(this.item))
  }
}

/**
 * 分节标题：17/800 主标题 + 9/700 全大写副标（LATEST · 27 条）+ 右端 10.5 次要链接。
 * `en` 保留给旧调用（作为 sub 的兜底）。
 */
@Component
export struct SectionHead {
  @Prop label: string = '';
  @Prop sub: string = '';
  @Prop en: string = '';
  @Prop trailing: string = '';
  @Prop padTop: number = 18;
  @Prop padBottom: number = 10;

  private subText(): string {
    return this.sub.length > 0 ? this.sub : this.en;
  }

  build() {
    Row({ space: 8 }) {
      Column({ space: 3 }) {
        Text(this.label)
          .fontSize(C.fsTitle)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(-0.4)
          .fontColor(C.paper)
          .maxLines(1)

        if (this.subText().length > 0) {
          Text(this.subText())
            .fontSize(C.fsMicro)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(T.trackKicker)
            .fontColor(C.faint)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.trailing.length > 0) {
        Text(this.trailing)
          .fontSize(C.fsKicker)
          .fontWeight(FontWeight.Medium)
          .fontColor(C.muted)
          .maxLines(1)
          .maxFontScale(1.15)
      }
    }
    .width('100%')
    .padding({ top: this.padTop, bottom: this.padBottom })
  }
}
