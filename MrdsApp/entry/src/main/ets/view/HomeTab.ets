import { C, Fmt, Light } from '../common/Theme';
import { SymIcon } from './SymIcon';
import { FeedList } from './FeedList';
import { PageMasthead } from './PageMasthead';
import { SiteService } from '../service/SiteService';
import { CategoryInfo } from '../model/Models';

/**
 * 首页频道胶囊：32 高胶囊，选中为朱砂实心 + 墨色文字，未选中为 C.surface + 1vp 描边。
 * 独立成组件是为了拿到 @Prop 刷新（@Builder 多参数不会随状态更新）。
 */
@Component
struct HomeChip {
  @Prop label: string = '';
  @Prop selected: boolean = false;
  onTap: () => void = () => {
  };

  build() {
    Text(this.label)
      .fontSize(C.fsSub)
      .fontWeight(this.selected ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.selected ? C.onFlame : C.muted)
      .maxLines(1)
      .height(32)
      .padding({ left: 14, right: 14 })
      .backgroundColor(this.selected ? C.flame : C.surface)
      .border({ width: 1, color: this.selected ? C.flame : C.line })
      .borderRadius(C.pill)
      .accessibilityText(this.selected ? this.label + '：当前频道' : this.label + '：切换到该频道')
      .onClick(() => {
        this.onTap();
      })
  }
}

/**
 * 首页（ARENA v5）：
 *   刊头「每日大赛 + DAILY ARENA · 11.03 · 第 307 期」+ 右侧圆形搜索键
 *   → 频道胶囊（全部 / 每日大赛 / 主题大赛 / 热搜吃瓜 / 校园学生）
 *   → 头条大卡 + 最新行卡（FeedList 负责分页与刷新）。
 *
 * 频道胶囊是真实筛选：选中某个频道后信息流切到该频道的分页数据，
 * 和「频道」页进入的是同一套解析逻辑，只是不再跳页。
 */
@Component
export struct HomeTab {
  @State slug: string = '';
  onOpenSearch: () => void = () => {
  };
  onOpenChannels: () => void = () => {
  };
  onOpenFavorites: () => void = () => {
  };

  private chipScroller: Scroller = new Scroller();
  /** 刊头右端的频道胶囊只取前 4 个频道，保证一屏能看到「全部」与首屏热点 */
  private chips(): CategoryInfo[] {
    return SiteService.CATEGORIES.slice(0, 4);
  }

  /** 期号：按当年第几天，制造刊物连续感 */
  private issue(): string {
    const now = new Date();
    const start = new Date(now.getFullYear(), 0, 0);
    const day = Math.floor((now.getTime() - start.getTime()) / 86400000);
    return '第 ' + day.toString() + ' 期';
  }

  build() {
    Column() {
      Row({ space: 12 }) {
        Column() {
          PageMasthead({
            title: '每日大赛',
            en: 'DAILY ARENA',
            sub: Fmt.issueDate() + ' · ' + this.issue()
          })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        // 圆形搜索键：40 圆、C.surface 底 + 1vp 描边，和详情页的辅助圆钮同一套语言
        Stack() {
          SymIcon({ glyph: $r('sys.symbol.magnifyingglass'), glyphSize: 19, glyphColor: C.paper, glyphWeight: 500 })
        }
        .width(40)
        .height(40)
        .backgroundColor(C.surface)
        .border({ width: 1, color: C.line })
        .borderRadius(C.pill)
        .accessibilityText('搜索')
        .onClick(() => {
          this.onOpenSearch();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: C.pageH, right: C.pageH })

      // 频道胶囊：横向可滚，右侧渐隐靠 Scroll 边缘效果自然带出
      Scroll(this.chipScroller) {
        Row({ space: 8 }) {
          HomeChip({
            label: '全部',
            selected: this.slug.length === 0,
            onTap: () => {
              this.slug = '';
            }
          })
          ForEach(this.chips(), (cat: CategoryInfo) => {
            HomeChip({
              label: cat.name,
              selected: this.slug === cat.slug,
              onTap: () => {
                this.slug = cat.slug;
              }
            })
          }, (cat: CategoryInfo) => cat.slug)
        }
        .padding({ left: C.pageH, right: C.pageH })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')
      .padding({ top: 12, bottom: 10 })

      // 悬浮底栏净空走列表内部末尾垫高（bottomInset）：根容器不留 padding，
      // 信息流才能真正延伸到玻璃栏下方，滚动时透出栏体，否则栏后是一片纯黑地面
      FeedList({ mode: this.slug.length === 0 ? 'home' : 'category', slug: this.slug, bottomInset: Light.tabFloatClearance })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.ground)
  }
}
