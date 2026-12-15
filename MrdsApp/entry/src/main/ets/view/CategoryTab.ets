import { Nav } from '../service/Nav';
import { C, Fmt, Light } from '../common/Theme';
import { PageMasthead } from './PageMasthead';
import { SectionHead } from './PostCard';
import { CategoryParams } from '../model/Nav';
import { CategoryInfo } from '../model/Models';
import { SiteService } from '../service/SiteService';

/**
 * 频道（ARENA v5）：
 *   刊头「频道 + CHANNELS · 按今日更新排序」
 *   → 分节头（全部频道 / CHANNELS · N 个）
 *   → 双列频道卡（86 高，C.surface + 1vp 描边，15/700 频道名 + 序号 + 进入提示）
 *   → 尾行：已显示 N / N 个频道
 *
 * 按设计稿去掉汇总条与筛选框：20 个频道一屏半就能扫完，多一层统计和检索入口
 * 反而把「按更新排序的入口列表」这件事说糊了。
 */
@Component
export struct CategoryTab {
  private open(cat: CategoryInfo): void {
    const params: CategoryParams = new CategoryParams();
    params.slug = cat.slug;
    params.name = cat.name;
    Nav.push('category', params);
  }

  /** 固定编号：01 每日大赛 … 20 AI剧场，和刊物的目录感一致 */
  private rankOf(cat: CategoryInfo): string {
    for (let i = 0; i < SiteService.CATEGORIES.length; i++) {
      if (SiteService.CATEGORIES[i].slug === cat.slug) {
        return Fmt.pad2(i + 1);
      }
    }
    return '—';
  }

  build() {
    Column() {
      Column() {
        PageMasthead({
          title: '频道',
          en: 'CHANNELS',
          sub: '按今日更新排序'
        })
      }
      .width('100%')
      .padding({ left: C.pageH, right: C.pageH })

      Column() {
        SectionHead({
          label: '全部频道',
          sub: 'CHANNELS · ' + SiteService.CATEGORIES.length.toString() + ' 个',
          trailing: '',
          padTop: 12,
          padBottom: 10
        })
      }
      .padding({ left: C.pageH, right: C.pageH })

      // 外层容器给出确定高度，Grid 内部再取 100%：
      // 仅给 Grid layoutWeight 时首次测量会退化成内容高度（只画 7 行），下方留黑。
      Column() {
        Grid() {
          ForEach(SiteService.CATEGORIES, (cat: CategoryInfo) => {
            GridItem() {
              Column() {
                Row({ space: 8 }) {
                  Text(this.rankOf(cat))
                    .fontSize(C.fsMicro)
                    .fontWeight(FontWeight.Bold)
                    .letterSpacing(0.5)
                    .fontColor(C.flame)
                  Text(cat.name)
                    .fontSize(C.fsBody)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(C.paper)
                    .maxLines(1)
                    .maxFontScale(1.15)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                }
                .width('100%')

                Row({ space: 5 }) {
                  Row()
                    .width(2)
                    .height(12)
                    .borderRadius(2)
                    .backgroundColor(0x59F4502F)
                  Text('进入频道')
                    .fontSize(C.fsKicker)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(C.faint)
                  Text(cat.slug.toUpperCase())
                    .fontSize(C.fsMicro)
                    .letterSpacing(0.4)
                    .fontColor(0x4D827C72)
                    .maxLines(1)
                }
                .width('100%')
                .margin({ top: 6 })
              }
              .width('100%')
              .height(86)
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Start)
              .backgroundColor(C.surface)
              .border({ width: 1, color: C.line })
              .borderRadius(C.radiusL)
              .padding({ left: 14, right: 14, top: 13, bottom: 12 })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .accessibilityText(cat.name + '：进入频道')
              .onClick(() => {
                this.open(cat);
              })
            }
          }, (cat: CategoryInfo) => cat.slug)

          // 尾行收进网格滚动末尾（跨两列）：跟随内容滚到栏上方停住，
          // 不再锚在根容器底部——锚定会在尾行下方留一整段纯黑地面（黑片）
          GridItem() {
            Row({ space: 6 }) {
              Text('共 ' + SiteService.CATEGORIES.length.toString() + ' 个频道')
                .fontSize(C.fsKicker)
                .fontWeight(FontWeight.Medium)
                .fontColor(C.faint)
                .maxLines(1)
            }
            .width('100%')
            .padding({ top: 14, bottom: 6 })
          }
          .columnStart(0)
          .columnEnd(2)
        }
        .columnsTemplate('1fr 1fr')
        .columnsGap(10)
        .rowsGap(10)
        .height('100%')
        // 末尾净空垫在滚动内部：最后一行频道卡能滚到悬浮栏上方停住
        .padding({ left: C.pageH, right: C.pageH, top: 2, bottom: 12 + Light.tabFloatClearance })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.ground)
  }
}
