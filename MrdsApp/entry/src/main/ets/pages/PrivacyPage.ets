import { HdsNavDestination } from '@kit.UIDesignKit';
import { C, Fmt, Light, T } from '../common/Theme';
import { Layout } from '../common/Layout';
import { SymIcon } from '../view/SymIcon';
import { AmbientGlow, RoundBackButton } from '../view/LightChrome';
import { Nav } from '../service/Nav';
import {
  PRIVACY_POLICY_CHAPTERS,
  PRIVACY_POLICY_UPDATED_AT,
  PRIVACY_POLICY_VERSION,
  PrivacyPolicyChapter,
  PrivacyPolicyClause
} from '../common/PrivacyPolicy';

/**
 * 隐私与合规说明（离线静态页，ARENA v5 长文版）：
 * 面向侧载分发场景，明确本地数据范围、权限用途、第三方请求、内容声明与投诉渠道。
 *
 * 长文结构：阅读指引 + 章节索引 → 分章正文 → 章尾「下一章」。
 * 吸顶条只显示当前章节位置，不承担跳转，避免滚动定位与吸顶高度互相牵制。
 *
 * 沉浸光感版排版：正文 15 / 行高 26（1.73）/ paperSoft；小节标题 17/800 paper；
 * 段落间距 16；页边距 20。正文全部直接落在光晕背景上，不再包一层卡片
 * ——长文一旦卡片化，页面里会出现「卡片套卡片」的双重边距。
 * 顶栏自绘为玻璃浮岛样式（透至状态栏 + 强面模糊），右端显示当前章节位置「02 / 06」；
 * 章节吸顶头同样是玻璃强面，滚动时正文在头下隐约流动。
 */
@Component
export struct PrivacyPage {
  private scroller: Scroller = new Scroller();
  @StorageProp('topAvoid') topAvoid: number = 0;

  private readonly chapters: PrivacyPolicyChapter[] = PRIVACY_POLICY_CHAPTERS;

  @State activeChapter: number = 0;
  @State sidePad: number = 0;
  /** 各章吸顶头的最近窗口纵坐标（vp），用于按位置选“最后一个已到顶栏下沿”的章节 */
  private chapterTops: number[] = [];

  aboutToAppear(): void {
    this.chapterTops = [];
    for (let i = 0; i < this.chapters.length; i++) {
      this.chapterTops.push(1000000000);
    }
  }

  /** 状态栏避让高度（沉浸式布局由 EntryAbility 下发 px，这里换算成 vp） */
  private topInset(): number {
    return this.getUIContext().px2vp(this.topAvoid);
  }

  private goChapter(index: number): void {
    if (index < 0 || index >= this.chapters.length) {
      return;
    }
    this.activeChapter = index;
    // 开头的「阅读指引 + 章节索引」也占一个 ListItemGroup（index 0），
    // 章节组从 1 开始；直接传章节号会整体错位一章。
    this.scroller.scrollToIndex(index + 1, true, ScrollAlign.START);
  }

  /** 末章「回到章节索引」回到开头的索引组，而不是第一章 */
  private backToIndex(): void {
    this.activeChapter = 0;
    this.scroller.scrollToIndex(0, true, ScrollAlign.START);
  }

  /**
   * 自绘顶栏占据 px2vp(topAvoid) + 60vp，List 视口从顶栏下沿开始；
   * 章节吸顶头的 globalPosition.y 到达这条下沿（留 1vp 浮点余量）即视为已到顶。
   */
  private trackChapter(index: number, top: number): void {
    if (index < 0 || index >= this.chapters.length) {
      return;
    }
    this.chapterTops[index] = top;
    const threshold: number = this.topInset() + 60 + 1;
    let active: number = 0;
    for (let i = 0; i < this.chapterTops.length; i++) {
      if (this.chapterTops[i] <= threshold) {
        active = i;
      }
    }
    if (active !== this.activeChapter) {
      this.activeChapter = active;
    }
  }

  build() {
    HdsNavDestination() {
      Stack() {
        AmbientGlow()

        Column() {
          this.topBar()

          List({ scroller: this.scroller, space: 0 }) {
        // 阅读指引 + 章节索引：长文不再只能一路滚到底
        ListItemGroup({ header: this.introHeader(), space: 0 }) {
          ListItem() {
            Column() {
              Text('本页说明客户端如何处理你的数据、请求哪些权限，以及内容来源与投诉方式。所有说明均为离线文本，不依赖网络。')
                .width('100%')
                .fontSize(C.fsBody)
                .lineHeight(T.bodyLine)
                .fontColor(C.paperSoft)
                .margin({ top: 12, bottom: 20 })

              Text('共 ' + this.chapters.length.toString() + ' 章，点击任意一枚直达。')
                .fontSize(C.fsCaption)
                .fontColor(C.muted)
                .maxLines(1)
                .width('100%')

              // 索引胶囊：选中一枚朱砂实心（全页唯一实心色块），其余是 surface + 1vp 描边
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.chapters, (c: PrivacyPolicyChapter, i: number) => {
                  Row({ space: 6 }) {
                    Text(c.no)
                      .fontSize(C.fsMicro)
                      .fontWeight(700)
                      .fontFeature('"tnum" 1')
                      .fontColor(i === this.activeChapter ? C.onFlame : C.flameSoft)
                    Text(c.title)
                      .fontSize(C.fsSub)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(i === this.activeChapter ? C.onFlame : C.paperSoft)
                      .maxLines(1)
                  }
                  .height(48)
                  .padding({ left: 13, right: 15 })
                  .backgroundColor(i === this.activeChapter ? C.flame : Light.glass)
                  // 选中态是朱砂实心胶囊，不叠模糊材质：COMPONENT_THICK 会把实心朱砂压成暗红，
                  // 与 onFlame 近黑字对比不足（手机实测几乎读不清章名）。
                  .backgroundBlurStyle(i === this.activeChapter ? BlurStyle.NONE : BlurStyle.COMPONENT_THICK)
                  .border({ width: 1, color: i === this.activeChapter ? C.flame : Light.glassLineStrong })
                  .borderRadius(C.pill)
                  .margin({ right: 8, top: 10 })
                  .accessibilityRole(AccessibilityRoleType.BUTTON)
                  .accessibilityText('第 ' + c.no + ' 章：' + c.title)
                  .accessibilitySelected(i === this.activeChapter)
                  .onClick(() => {
                    this.goChapter(i);
                  })
                }, (c: PrivacyPolicyChapter) => c.no)
              }
              .width('100%')
              .margin({ bottom: 4 })

              Text('本页不收集账号信息，也不含任何统计上报。')
                .width('100%')
                .fontSize(C.fsMicro)
                .lineHeight(18)
                .fontColor(C.muted)
                .margin({ top: 10, bottom: 8 })
            }
            .width('100%')
            .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
            .alignItems(HorizontalAlign.Start)
          }
        }

        ForEach(this.chapters, (c: PrivacyPolicyChapter, i: number) => {
          ListItemGroup({ header: this.chapterHeader(c, i), space: 0 }) {
            ListItem() {
              Column() {
                // 小节：17/800 标题 + 15/26 正文；条与条之间只留 16 的间距，不画分隔线
                // ——长文的分隔靠「标题更重、正文更淡」就够，多一条线反而碎。
                ForEach(c.clauses, (item: PrivacyPolicyClause, ci: number) => {
                  Column({ space: 8 }) {
                    Text(item.title)
                      .width('100%')
                      .fontSize(C.fsTitle)
                      .fontWeight(800)
                      .letterSpacing(-0.34)
                      .fontColor(C.paper)
                      .maxLines(2)

                    Text(item.body)
                      .width('100%')
                      .fontSize(C.fsBody)
                      .lineHeight(T.bodyLine)
                      .fontColor(C.paperSoft)
                  }
                  .width('100%')
                  .padding({ top: ci === 0 ? 0 : 16, bottom: ci === c.clauses.length - 1 ? 20 : 0 })
                  .alignItems(HorizontalAlign.Start)
                }, (item: PrivacyPolicyClause) => item.title)
              }
              .width('100%')
              .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: 12 })
              .alignItems(HorizontalAlign.Start)
            }

            // 章尾动作：读完一章能直接继续，不必回到顶部；最后一章给「回到索引」
            ListItem() {
              this.chapterFooter(i)
            }
          }
        }, (c: PrivacyPolicyChapter) => c.no)

        // 页脚：一条压在内容宽度上的 1vp 线 + 9/700 字距 1.1 的版本行
        ListItem() {
          Column() {
            Column() {
              Text('最后更新：' + PRIVACY_POLICY_UPDATED_AT + ' · 政策版本 ' + PRIVACY_POLICY_VERSION)
                .width('100%')
                .fontSize(C.fsMicro)
                .fontColor(C.muted)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding({ top: 14 })
            .border({ width: { top: 1 }, color: { top: Light.hairline } })
          }
          .width('100%')
          .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: 18, bottom: 40 })
        }
      }
          .scrollBar(BarState.Off)
          .sticky(StickyStyle.Header)
          .layoutWeight(1)
          .width('100%')
          }
          .width('100%')
          .height('100%')
        }
      .width('100%')
      .height('100%')
      .backgroundColor(C.ground)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const width: number = Number(newArea.width);
        if (width > 0) {
          this.sidePad = Layout.readSidePad(width);
        }
      })
      }
      .hideTitleBar(true)
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
    }

  /**
   * 玻璃顶栏：与设置/关于页同一套——透状态栏 + 强面模糊 + 底部高光线；
   * 右端章节位置随滚动更新（activeChapter），是这页唯一的读数。
   */
  @Builder
  topBar() {
    Row({ space: 12 }) {
      RoundBackButton({
        onTap: () => {
          Nav.pop();
        }
      })

      Text('隐私与合规')
        .fontSize(C.fsLg)
        .fontWeight(800)
        .letterSpacing(-0.4)
        .fontColor(C.paper)
        .maxLines(1)
        .layoutWeight(1)

      Text(Fmt.pad2(this.activeChapter + 1) + ' / ' + Fmt.pad2(this.chapters.length))
        .fontSize(C.fsCaption)
        .fontFeature('"tnum" 1')
        .fontColor(C.muted)
        .maxLines(1)
    }
    .width('100%')
    .height(60 + this.topInset())
    .padding({ left: 16, right: C.pageH, top: this.topInset() })
    .backgroundColor(Light.glassStrong)
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
    .border({ width: { bottom: 1 }, color: { bottom: Light.glassLine } })
  }

  /** 首组头：与章节吸顶条同为玻璃强面，保证第一屏不会出现「假吸顶」 */
  @Builder
  introHeader() {
    Text('阅读指引 · 离线说明 · 不联网 · ' + this.chapters.length.toString() + ' 章')
      .fontSize(C.fsCaption)
      .fontColor(C.muted)
      .maxLines(1)
      .width('100%')
      .height(48)
      .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
      .backgroundColor(Light.glassStrong)
      .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
  }

  /** 章节头：吸顶时显示「序号 · 章节名 · 英文标记」，玻璃强面压住下方正文 */
  @Builder
  chapterHeader(c: PrivacyPolicyChapter, i: number) {
    Row({ space: 8 }) {
      Text(c.no)
        .fontSize(C.fsCaption)
        .fontWeight(800)
        .fontFeature('"tnum" 1')
        .fontColor(C.flameSoft)
        .maxLines(1)
      Text(c.title)
        .fontSize(C.fsBodySm)
        .fontWeight(700)
        .fontColor(C.paper)
        .maxLines(1)
        .layoutWeight(1)
      Text(c.en)
        .fontSize(C.fsMicro)
        .fontColor(C.muted)
        .maxLines(1)
    }
    .width('100%')
    .height(48)
    .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
    .backgroundColor(Light.glassStrong)
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
    .border({ width: { top: 1 }, color: { top: Light.specLine } })
    .onAreaChange((oldValue: Area, newValue: Area) => {
      const top: number = Number(newValue.globalPosition.y);
      if (!isNaN(top)) {
        this.trackChapter(i, top);
      }
    })
  }

  @Builder
  chapterFooter(i: number) {
    Row({ space: 8 }) {
      if (i < this.chapters.length - 1) {
        Text('下一章')
          .fontSize(C.fsCaption)
          .fontColor(C.muted)
          .maxLines(1)
        Text(this.chapters[i + 1].no + ' · ' + this.chapters[i + 1].title)
          .fontSize(C.fsSub)
          .fontWeight(FontWeight.Medium)
          .fontColor(C.paper)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        SymIcon({ glyph: $r('sys.symbol.chevron_right'), glyphSize: C.iconS, glyphColor: C.faint, glyphWeight: 500 })
      } else {
        Text(Fmt.pad2(i + 1) + ' / ' + Fmt.pad2(this.chapters.length) + ' · 阅读完毕')
          .fontSize(C.fsCaption)
          .fontFeature('"tnum" 1')
          .fontColor(C.muted)
          .maxLines(1)
        Blank()
        Text('回到章节索引')
          .fontSize(C.fsSub)
          .fontWeight(FontWeight.Medium)
          .fontColor(C.paper)
          .maxLines(1)
      }
    }
    .width('100%')
    .height(52)
    .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
    .border({ width: { top: 1 }, color: { top: Light.hairline } })
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(i < this.chapters.length - 1 ? '下一章：' + this.chapters[i + 1].title : '回到章节索引')
    .onClick(() => {
      if (i < this.chapters.length - 1) {
        this.goChapter(i + 1);
      } else {
        this.backToIndex();
      }
    })
  }
}

/** routerMap 入口 */
@Builder
export function PrivacyBuilder(name: string, param: Object) {
  PrivacyPage()
}
