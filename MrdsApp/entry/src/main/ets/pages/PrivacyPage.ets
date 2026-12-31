import { HdsNavDestination } from '@kit.UIDesignKit';
import { C, Fmt, Light, T } from '../common/Theme';
import { Layout } from '../common/Layout';
import { SymIcon } from '../view/SymIcon';
import { AmbientGlow, RoundBackButton } from '../view/LightChrome';
import { Nav } from '../service/Nav';

interface Clause {
  title: string;
  body: string;
}

interface Chapter {
  /** 两位序号，如 01 */
  no: string;
  /** 英文标记，如 DATA */
  en: string;
  /** 中文章节名 */
  title: string;
  clauses: Clause[];
}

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

  private readonly chapters: Chapter[] = [
    {
      no: '01',
      en: 'DATA',
      title: '本机数据与权限',
      clauses: [
        {
          title: '本机保存的数据',
          body: '收藏、浏览历史、搜索记录、线路选择、代理地址、播放进度、诊断计数仅保存在本机应用沙箱（Preferences / 缓存目录）。客户端没有账号体系，不上传、不备份这些数据。'
        },
        {
          title: '权限用途',
        body: 'ohos.permission.INTERNET：访问站点页面、图床与视频流；ohos.permission.GET_NETWORK_INFO：下载时判断当前网络类型；ohos.permission.VIBRATE：收藏、复制等操作提供 12ms 轻触感反馈；ohos.permission.PRIVACY_WINDOW：仅在直接上滑进入多任务或切到后台时临时开启系统隐私保护，让最近任务卡片不显示页面内容，回到前台立即关闭，不影响前台截屏、录屏。可在「设置 → 隐私 → 后台隐私保护」关闭该保护。应用不申请通讯录、相册、位置、麦克风、摄像头等权限。'
        },
        {
          title: '网络代理',
          body: '「设置 → 网络 → HTTP 代理」中的地址与端口只保存在本机，由你主动填写；开启后请求经你指定的代理转发。请只使用你信任的代理。'
        }
      ]
    },
    {
      no: '02',
      en: 'NETWORK',
      title: '第三方请求',
      clauses: [
        {
          title: '请求会带什么',
          body: '浏览内容时，站点、图床与视频 CDN 会收到常规请求信息：IP 地址、User-Agent、所访问的页面与资源路径。你主动搜索时，编码后的搜索词会随搜索路径发送给内容站点；你主动发表评论时，昵称和评论正文会提交给内容站点并可能对其他用户可见。这些是完成你主动请求所必需的数据，客户端不额外添加设备标识。'
        },
        {
          title: '没有第三方 SDK',
          body: '客户端不集成广告 SDK、统计 SDK 或第三方登录 SDK，不向广告或统计方回传收藏、历史与搜索词。但注意：你主动发起的搜索请求会把搜索词发送给内容站点，评论会把昵称和正文提交给内容站点；这些内容会离开本机，而不是仅保存在本地。'
        }
      ]
    },
    {
      no: '03',
      en: 'CONTENT',
      title: '内容与版权',
      clauses: [
        {
          title: '内容声明',
          body: '应用仅提供浏览能力，图文与视频内容由「每日大赛」站点及原作者提供，版权归其所有。内容含成人向信息，仅面向 18 周岁以上用户；请遵守所在地法律法规。'
        },
        {
          title: '不做二次分发',
          body: '客户端不转存、不二次分发站点内容；离线缓存只用于本机播放，可在「设置 → 数据」中逐条删除。'
        }
      ]
    },
    {
      no: '04',
      en: 'CONTACT',
      title: '投诉与联系',
      clauses: [
        {
          title: '投诉与联系',
          body: '应用维护者的隐私咨询与投诉渠道：https://github.com/lujih/mrds-harmony/issues 。如认为某条内容侵犯你的权益，请通过「每日大赛」站点公布的官方渠道联系内容提供方处理；客户端不存储、不二次分发站点内容。'
        }
      ]
    },
    {
      no: '05',
      en: 'DELETE',
      title: '数据删除',
      clauses: [
        {
          title: '数据删除',
          body: '可在「设置 → 数据」中清除浏览历史、搜索记录与页面缓存；卸载应用会删除全部本地数据。撤回隐私同意可停止使用应用；已发送给内容站点的搜索请求或评论不能由客户端保证删除，请联系内容站点处理。'
        }
      ]
    },
    {
      no: '06',
      en: 'VERSION',
      title: '版本与生效',
      clauses: [
        {
          title: '版本与生效',
          body: '本说明随应用版本更新；首次启动必须明确点击同意后才能初始化内容与网络功能，仅确认年龄或继续使用不视为隐私同意。当前适用版本以「设置 → 关于」中的版本号及设置中的页面解析规则为准。'
        }
      ]
    }
  ];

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
                ForEach(this.chapters, (c: Chapter, i: number) => {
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
                  .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
                  .border({ width: 1, color: i === this.activeChapter ? C.flame : Light.glassLineStrong })
                  .borderRadius(C.pill)
                  .margin({ right: 8, top: 10 })
                  .accessibilityRole(AccessibilityRoleType.BUTTON)
                  .accessibilityText('第 ' + c.no + ' 章：' + c.title)
                  .accessibilitySelected(i === this.activeChapter)
                  .onClick(() => {
                    this.goChapter(i);
                  })
                }, (c: Chapter) => c.no)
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

        ForEach(this.chapters, (c: Chapter, i: number) => {
          ListItemGroup({ header: this.chapterHeader(c, i), space: 0 }) {
            ListItem() {
              Column() {
                // 小节：17/800 标题 + 15/26 正文；条与条之间只留 16 的间距，不画分隔线
                // ——长文的分隔靠「标题更重、正文更淡」就够，多一条线反而碎。
                ForEach(c.clauses, (item: Clause, ci: number) => {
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
                }, (item: Clause) => item.title)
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
        }, (c: Chapter) => c.no)

        // 页脚：一条压在内容宽度上的 1vp 线 + 9/700 字距 1.1 的版本行
        ListItem() {
          Column() {
            Column() {
              Text('最后更新：2026-11-03 · 适用于当前发布版本')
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
          this.sidePad = Layout.sidePad(width);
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
  chapterHeader(c: Chapter, i: number) {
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
