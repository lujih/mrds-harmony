import { Nav } from '../service/Nav';
import { C, Light } from '../common/Theme';
import { Layout } from '../common/Layout';
import { PageMasthead } from './PageMasthead';
import { SectionHead } from './PostCard';
import { SymIcon } from './SymIcon';
import { CategoryParams } from '../model/Nav';
import { CategoryInfo } from '../model/Models';
import { SiteService } from '../service/SiteService';

/**
 * 频道（ARENA v5）：
 *   刊头「频道 / 按分类浏览」→ 分节头（全部频道 · 20 个分类）
 *   → 目录式频道卡（无序号、无原始 slug、无重复「进入频道」）
 *   → 尾行：全部频道已显示
 *
 * 分类来自站点固定的 20 个频道常量，不是按今日更新排序；文案如实说明。
 * 手机 2 列、平板 3 列，内容宽度与 FeedList 共享 680vp 阅读宽。
 */
@Component
export struct CategoryTab {
  @State sidePad: number = 0;
  @State gridCols: number = 2;

  private open(cat: CategoryInfo): void {
    const params: CategoryParams = new CategoryParams();
    params.slug = cat.slug;
    params.name = cat.name;
    Nav.push('category', params);
  }

  private updateLayout(width: number): void {
    if (width <= 0) {
      return;
    }
    this.sidePad = Layout.sidePad(width);
    const contentWidth: number = Math.min(width, Layout.contentMaxWidth);
    this.gridCols = contentWidth >= 600 ? 3 : 2;
  }

  build() {
    Column() {
      Column() {
        PageMasthead({
          title: '频道',
          en: '',
          sub: '全部频道 · 固定目录'
        })
      }
      .width('100%')
      .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })

      Column() {
        SectionHead({
          label: '全部频道',
          sub: SiteService.CATEGORIES.length.toString() + ' 个分类',
          trailing: '',
          padTop: 10,
          padBottom: 8
        })
      }
      .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })

      // 外层容器给出确定高度，Grid 内部再取 100%：
      // 仅给 Grid layoutWeight 时首次测量会退化成内容高度（只画 7 行），下方留黑。
      Column() {
        Grid() {
          ForEach(SiteService.CATEGORIES, (cat: CategoryInfo) => {
            GridItem() {
              Row({ space: 8 }) {
                Text(cat.name)
                  .fontSize(C.fsBodySm)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(C.paper)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                SymIcon({ glyph: $r('sys.symbol.chevron_right'), glyphSize: 16, glyphColor: C.faint, glyphWeight: 500 })
              }
              .width('100%')
              .constraintSize({ minHeight: 64 })
              .alignItems(VerticalAlign.Center)
              .backgroundColor(C.surface)
              .border({ width: 1, color: C.line })
              .borderRadius(C.radiusM)
              .padding({ left: 16, right: 14, top: 14, bottom: 14 })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .accessibilityGroup(true)
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText(cat.name)
              .onClick(() => {
                this.open(cat);
              })
            }
          }, (cat: CategoryInfo) => cat.slug)

          // 尾行收进网格滚动末尾（跨整行）：跟随内容滚到栏上方停住。
          GridItem() {
            Row({ space: 6 }) {
              Text('已显示全部 ' + SiteService.CATEGORIES.length.toString() + ' 个频道')
                .fontSize(C.fsKicker)
                .fontWeight(FontWeight.Medium)
                .fontColor(C.faint)
                .maxLines(2)
            }
            .width('100%')
            .padding({ top: 14, bottom: 6 })
          }
          .columnStart(0)
          .columnEnd(this.gridCols - 1)
        }
        .columnsTemplate(this.gridCols === 3 ? '1fr 1fr 1fr' : '1fr 1fr')
        .columnsGap(10)
        .rowsGap(10)
        .height('100%')
        // 末尾净空垫在滚动内部：最后一行频道卡能滚到悬浮栏上方停住
        .padding({
          left: C.pageH + this.sidePad,
          right: C.pageH + this.sidePad,
          top: 2,
          bottom: 12 + Light.tabFloatClearance
        })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.ground)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      this.updateLayout(Number(newArea.width));
    })
  }
}
