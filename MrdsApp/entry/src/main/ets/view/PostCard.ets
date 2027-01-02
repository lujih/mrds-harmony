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

/**
 * 头条卡（ARENA v5）：C.surface 卡底 + 1vp C.line，16 圆角；
 * 封面固定 16:9（372×208），左上朱砂「头条」角标、右上真实角标；
 * 卡内是 21/700 标题 + 元信息。去掉重复的“头条 TOP STORY”行与幽灵序号。
 *
 * 平板宽屏（wide）改为横向头条：左侧 6/11 封面（高度由 FeedList 按内容宽给出），
 * 右侧 5/11 竖排标题与元信息，避免 1000vp 宽的卡片里封面被压成扁条。
 */
@Component
export struct PostHero {
  @Prop item: PostItem;
  /** 宽屏（横屏平板）横向头条：左封面 + 右文字 */
  @Prop wide: boolean = false;
  /** 封面高度（手机 208；宽屏由 FeedList 按内容宽传入） */
  @Prop heroHeight: number = 208;

  private dateOf(): string {
    return Fmt.shortDate(this.item.dateIso, this.item.dateText);
  }

  private metaTail(): string {
    const badge: string = this.item.badge;
    return badge.length > 0 ? ' · ' + badge : '';
  }

  private a11yText(): string {
    const author: string = this.item.author.length > 0 ? this.item.author : '每日大赛';
    return this.item.title + '，' + author + '，' + this.dateOf() + this.metaTail();
  }

  @Builder
  coverBlock() {
    Stack({ alignContent: Alignment.TopStart }) {
      NetImage({ src: this.item.cover, cover: true, privateBlur: true, targetWidth: 1080 })
        .width('100%')
        .height('100%')

      // 角标行：左「头条」朱砂实心，右真实角标（图集张数等），中间用 Blank 撑开
      Row() {
        Text('头条')
          .fontSize(C.fsKicker)
          .fontWeight(FontWeight.Bold)
          .fontColor(C.onFlame)
          .constraintSize({ minHeight: 24 })
          .padding({ left: 9, right: 9, top: 4, bottom: 4 })
          .backgroundColor(C.flame)
          .borderRadius(C.pill)

        Blank()

        if (this.item.badge.length > 0) {
          Text(this.item.badge)
            .fontSize(C.fsKicker)
            .fontWeight(FontWeight.Bold)
            .fontColor(C.paper)
            .constraintSize({ minHeight: 24 })
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .backgroundColor(0x9E08080A)
            .border({ width: 1, color: 0x24FFFFFF })
            .borderRadius(C.pill)
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 12 })
      .alignItems(VerticalAlign.Top)
    }
    .width('100%')
    .height(this.heroHeight)
    .clip(true)
  }

  @Builder
  textBlock() {
    Column({ space: 8 }) {
      Text(this.item.title)
        .width('100%')
        .fontSize(this.wide ? C.fsHeroWide : C.fsHero)
        .fontWeight(FontWeight.Bold)
        .letterSpacing(T.trackTitle)
        .fontColor(C.paper)
        .lineHeight(this.wide ? T.heroLineWide : T.heroLine)
        .maxLines(2)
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
          .fontColor(C.faint)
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
    .padding({
      left: this.wide ? 24 : 15,
      right: this.wide ? 24 : 15,
      top: this.wide ? 20 : 12,
      bottom: this.wide ? 20 : 15
    })
  }

  build() {
    Column() {
      if (this.wide) {
        Row() {
          Column() {
            this.coverBlock()
          }
          .layoutWeight(6)

          Column() {
            this.textBlock()
          }
          .layoutWeight(5)
          .justifyContent(FlexAlign.Center)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      } else {
        this.coverBlock()
        this.textBlock()
      }
    }
    .width('100%')
    .backgroundColor(C.surface)
    .border({ width: 1, color: C.line })
    .borderRadius(C.radiusL)
    .clip(true)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
    .accessibilityGroup(true)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.a11yText())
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
  /**
   * 宽屏下放大缩略图与标题字号（84 / fsTitle / T.titleLine），避免 1000vp 宽列表里 64 缩略图过小。
   * 直接订阅窗口级 AppStorage.wideLayout，而不是经 LazyForEach 条目传 @Prop wide：
   * 复用节点（aboutToReuse 只回填 item）在父级状态变化时可能不刷新 @Prop（见 DEV-PITFALLS #15）。
   */
  @StorageProp('wideLayout') wide: boolean = false;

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
    Row({ space: this.wide ? 16 : 12 }) {
      Stack() {
        NetImage({ src: this.item.cover, cover: true, privateBlur: true, targetWidth: 360 })
      }
      .width(this.wide ? 84 : 64)
      .height(this.wide ? 84 : 64)
      .backgroundColor(C.raised)
      .borderRadius(C.radiusM)
      .clip(true)

      Column({ space: 5 }) {
        Text(this.item.title)
          .width('100%')
          .fontSize(this.wide ? C.fsTitle : C.fsRowTitle)
          .fontWeight(FontWeight.Medium)
          .fontColor(C.paper)
          .lineHeight(this.wide ? T.titleLine : T.rowTitleLine)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(this.metaText())
          .fontSize(C.fsKicker)
          .fontColor(C.faint)
          .maxLines(1)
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
    .accessibilityGroup(true)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.item.title + '，' + this.metaText() +
      (this.item.badge.length > 0 ? '，' + this.item.badge : ''))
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
  /** 横屏平板宽屏：分节标题由 17 提到 20，与横向头条卡、列表行构成更清楚的层级 */
  @Prop wide: boolean = false;

  private subText(): string {
    return this.sub.length > 0 ? this.sub : this.en;
  }

  build() {
    Row({ space: 8 }) {
      Column({ space: 3 }) {
        Text(this.label)
          .fontSize(this.wide ? C.fsLg : C.fsTitle)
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
      }
    }
    .width('100%')
    .padding({ top: this.padTop, bottom: this.padBottom })
  }
}
