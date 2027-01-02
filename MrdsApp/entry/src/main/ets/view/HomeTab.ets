import { C, Fmt, Light } from '../common/Theme';
import { Layout } from '../common/Layout';
import { SymIcon } from './SymIcon';
import { FeedList } from './FeedList';
import { PageMasthead } from './PageMasthead';

/**
 * 首页（ARENA v5）：
 *   刊头「每日大赛 + DAILY ARENA · 11.03 · 第 307 期」+ 右侧圆形搜索键
 *   → 头条大卡 + 最新行卡（FeedList 负责分页与刷新）。
 *
 * 频道导航统一收在底部「频道」页签，首页不再硬编码前 4 个频道胶囊；
 * 首页只保留全部信息流，避免与频道页重复并让首条内容上移。
 */
@Component
export struct HomeTab {
  @State sidePad: number = 0;
  /** 窗口级宽屏标志（Index 根列写入 AppStorage）：刊头放大、底部按侧栏/悬浮栏切换净空 */
  @StorageProp('wideLayout') @Watch('onWideLayoutChanged') wideLayout: boolean = false;
  private lastAreaWidth: number = 0;
  onOpenSearch: () => void = () => {
  };
  onOpenChannels: () => void = () => {
  };
  onOpenFavorites: () => void = () => {
  };

  /** 期号：按当年第几天，制造刊物连续感 */
  private issue(): string {
    const now = new Date();
    const start = new Date(now.getFullYear(), 0, 0);
    const day = Math.floor((now.getTime() - start.getTime()) / 86400000);
    return '第 ' + day.toString() + ' 期';
  }

  private applyLayout(width: number): void {
    this.lastAreaWidth = width;
    this.sidePad = Layout.browseSidePad(width, this.wideLayout);
  }

  private onWideLayoutChanged(): void {
    if (this.lastAreaWidth > 0) {
      this.applyLayout(this.lastAreaWidth);
    }
  }

  build() {
    Column() {
      Row({ space: 12 }) {
        Column() {
          PageMasthead({
            title: '每日大赛',
            en: 'DAILY ARENA',
            sub: Fmt.issueDate() + ' · ' + this.issue(),
            wide: this.wideLayout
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
        .border({ width: 1, color: C.lineStrong })
        .borderRadius(C.pill)
        .accessibilityText('搜索')
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .responseRegion({ x: -4, y: -4, width: 48, height: 48 })
        .onClick(() => {
          this.onOpenSearch();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })

      // 悬浮底栏净空走列表内部末尾垫高（bottomInset）：根容器不留 padding，
      // 信息流才能真正延伸到玻璃栏下方，滚动时透出栏体，否则栏后是一片纯黑地面
      FeedList({
        mode: 'home',
        slug: '',
        bottomInset: this.wideLayout ? Layout.railBottomClearance : Light.tabFloatClearance
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.ground)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const width: number = Number(newArea.width);
      if (width > 0) {
        this.applyLayout(width);
      }
    })
  }
}
