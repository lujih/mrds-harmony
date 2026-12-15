import { HdsNavDestination, HdsNavDestinationTitleMode } from '@kit.UIDesignKit';
import { C, Light } from '../common/Theme';
import { CategoryParams } from '../model/Nav';
import { FeedList } from '../view/FeedList';
import { RoundBackButton } from '../view/LightChrome';
import { Nav } from '../service/Nav';

/**
 * 频道页：HdsNavDestination + 自绘 MINI 顶栏（56vp）。
 *
 * 系统标题栏在全屏沉浸下不自带状态栏避让（enableComponentSafeArea 实测仍压状态栏），
 * 故与详情页同一套做法：hideTitleBar(true) + 覆盖层顶栏，静止透明、滚动超过 20vp 后
 * 毛玻璃浮现（等效官方标题栏滚动模糊），内容穿透到栏下。
 */
@Component
export struct CategoryPage {
  incoming: Object = new Object();

  @State slug: string = '';
  @State name: string = '';
  /** FeedList 的 List scroller（子组件回调回填，不能放 @State）：供 bindToScrollable 绑定 */
  private feedScroller: Scroller = new Scroller();
  /** scroller 回填后置位，触发一次重建把真实 scroller 绑进 bindToScrollable */
  @State scrollerBound: boolean = false;
  /** 顶栏滚动模糊开关：FeedList 滚动偏移超过 20vp 后浮现 */
  @State topScrolled: boolean = false;
  /** 状态栏避让（px）：顶栏高度 = 56 + 状态栏，内容顶部留白同值 */
  @StorageProp('topAvoid') topAvoid: number = 0;

  private topInset(): number {
    return this.getUIContext().px2vp(this.topAvoid);
  }

  aboutToAppear(): void {
    const params: CategoryParams = this.incoming as CategoryParams;
    if (params !== undefined && params !== null) {
      this.slug = params.slug ?? '';
      this.name = params.name ?? '';
    }
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.TopStart }) {
        Column() {
          FeedList({
            mode: 'category', slug: this.slug, penetrateBar: true,
            bindScroller: (s: Scroller) => {
              this.feedScroller = s;
              this.scrollerBound = true;
            },
            onScrollY: (y: number) => {
              const scrolled: boolean = y > 20;
              if (scrolled !== this.topScrolled) {
                this.topScrolled = scrolled;
              }
            }
          })
        }
        .width('100%')
        .height('100%')
        // 顶部留白 = 浮层顶栏高（56 + 状态栏）：静止时首行内容在栏下沿之下
        .padding({ top: 56 + this.topInset() })
        .backgroundColor(C.bg)

        this.topBar()
      }
      .width('100%')
      .height('100%')
    }
    // 系统标题栏隐藏（自绘覆盖层替代）：MINI 模式与滚动绑定保留，和详情页同一写法
    .hideTitleBar(true)
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .bindToScrollable([this.feedScroller])
  }

  /** 浮层顶栏：返回浮钮 + 频道名/ slug，静止透明、滚动后毛玻璃浮现 */
  @Builder
  topBar() {
    Row({ space: 12 }) {
      RoundBackButton({
        onTap: () => {
          Nav.pop();
        }
      })

      Column({ space: 1 }) {
        Text(this.name.length > 0 ? this.name : '频道')
          .fontSize(17)
          .fontWeight(700)
          .fontColor(C.paper)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text('#' + this.slug.toUpperCase())
          .fontSize(12)
          .fontColor(C.dim)
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .height(56 + this.topInset())
    .padding({ top: this.topInset(), left: 16, right: C.pageH })
    .alignItems(VerticalAlign.Center)
    .backgroundColor(this.topScrolled ? Light.glassStrong : Color.Transparent)
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
    .border({ width: { bottom: 1 }, color: { bottom: this.topScrolled ? Light.glassLine : Color.Transparent } })
    .animation({ duration: C.durFast, curve: Curve.EaseOut })
  }
}

/** routerMap 入口 */
@Builder
export function CategoryBuilder(name: string, param: Object) {
  CategoryPage({ incoming: param })
}
