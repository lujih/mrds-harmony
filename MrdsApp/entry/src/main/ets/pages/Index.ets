import { common } from '@kit.AbilityKit';
import { display, SymbolGlyphModifier } from '@kit.ArkUI';
import { HdsNavigation, HdsTabs, HdsTabsController, hdsMaterial } from '@kit.UIDesignKit';
import { C, T } from '../common/Theme';
import { Nav } from '../service/Nav';
import { ListParams } from '../model/Nav';
import { Store } from '../service/Store';
import { MaterialPolicy } from '../common/MaterialPolicy';
import { HomeTab } from '../view/HomeTab';
import { CategoryTab } from '../view/CategoryTab';
import { SearchTab } from '../view/SearchTab';
import { MineTab } from '../view/MineTab';

/**
 * 首页容器：HdsNavigation 作为路由根视图，内容区是四个 HdsTabs 页签；
 * 子页面（detail / category / list / settings / player）通过 routerMap 注册为 HdsNavDestination。
 *
 * 沉浸式布局（鸿蒙7 沉浸光感，HDS 方案B）：
 * - 窗口全屏 + 透明系统栏（EntryAbility 已设），页面背景出血到状态栏与底栏之下；
 * - 顶部避让不再由容器统一 padding，改由各页签刊头自补状态栏高度
 *   （PageMasthead / SearchTab / MineTab 各读 topAvoid）；
 * - 底部 Tab 栏为悬浮玻璃栏（官方 HdsTabs「页签栏悬浮样式」示例三要素：
 *   barOverlap(true) + vertical(false) + barPosition=End）：barFloatingStyle 给系统沉浸材质
 *   （IMMERSIVE + ADAPTIVE 等级随系统策略）+ 左右/底部边距 + 栏宽锁定三断点；
 *   各页签滚动末尾留 Light.tabFloatClearance 净空，内容可延伸到栏下透出玻璃、停在栏上方；
 * - 页签图标走 BottomTabBarStyle + TabBarSymbol 双色渲染（未选暖白 / 选中朱砂），
 *   高亮胶囊由 HDS 系统原生渲染，不再自绘顶部短线书签。
 */
@Entry
@Component
struct Index {
  @State currentIndex: number = 0;
  /** 屏幕宽度（vp）：悬浮栏 barWidth 三断点锁定时用（screenW - 2×边距），防系统默认值越界 */
  @State screenW: number = 0;
  @StorageProp('ageAccepted') ageAccepted: boolean = false;
  @StorageProp('bottomAvoid') bottomAvoid: number = 0;
  private tabs: HdsTabsController = new HdsTabsController();
  private pageStack: NavPathStack = new NavPathStack();
  private hdsFloatingSupported: boolean = MaterialPolicy.isHdsFloatingMaterialSupported();

  aboutToAppear(): void {
    Nav.bind(this.pageStack);
    try {
      this.screenW = this.getUIContext().px2vp(display.getDefaultDisplaySync().width);
    } catch (e) {
      this.screenW = 390;
    }
    MaterialPolicy.logStatus();
  }

  private switchTo(index: number): void {
    this.currentIndex = index;
    this.tabs.changeIndex(index);
  }

  /** 手势条避让（vp）：叠进悬浮栏底边距，栏跟手势条之间始终留呼吸 */
  private bottomVp(): number {
    return this.getUIContext().px2vp(this.bottomAvoid);
  }

  @Builder
  tabContents() {
    TabContent() {
      HomeTab({
        onOpenSearch: () => {
          this.switchTo(2);
        },
        onOpenChannels: () => {
          this.switchTo(1);
        },
        onOpenFavorites: () => {
          const params: ListParams = new ListParams();
          params.mode = 'favorites';
          Nav.push('list', params);
        }
      })
    }
    .tabBar(this.tabBarStyle('首页', $r('sys.symbol.house')))

    TabContent() {
      CategoryTab()
    }
    .tabBar(this.tabBarStyle('频道', $r('sys.symbol.circle_grid_2x2')))

    TabContent() {
      SearchTab({
        onOpenChannels: () => {
          this.switchTo(1);
        }
      })
    }
    .tabBar(this.tabBarStyle('搜索', $r('sys.symbol.magnifyingglass')))

    TabContent() {
      MineTab()
    }
    .tabBar(this.tabBarStyle('我的', $r('sys.symbol.person')))
  }


  build() {
    Stack() {
      HdsNavigation(this.pageStack) {
        Column() {
          if (this.hdsFloatingSupported) {
            // API 23+：HDS 官方悬浮玻璃页签，IMMERSIVE 材质随系统策略自适应。
            HdsTabs({ barPosition: BarPosition.End, index: this.currentIndex, controller: this.tabs }) {
              this.tabContents()
            }
            .barOverlap(true)
            .vertical(false)
            .barFloatingStyle({
              barSideMargin: 18,
              barBottomMargin: 18 + this.bottomVp(),
              barWidth: this.screenW > 0 ? {
                smallWidth: this.screenW - 36,
                mediumWidth: this.screenW - 36,
                largeWidth: this.screenW - 36
              } : undefined,
              gradientMask: { maskColor: Color.Transparent, maskHeight: 0 },
              // 官方页签栏悬浮样式示例配对：IMMERSIVE（沉浸材质）+ ADAPTIVE（等级随系统策略）
              systemMaterialEffect: {
                materialType: hdsMaterial.MaterialType.IMMERSIVE,
                materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
              }
            })
            .scrollable(false)
            .layoutWeight(1)
            .width('100%')
            .onChange((index: number) => {
              this.currentIndex = index;
            })
          } else {
            // API 20~22：不调用 API 23 的 barFloatingStyle/hdsMaterial，降级为 HDS Tabs 基础页签栏。
            HdsTabs({ barPosition: BarPosition.End, index: this.currentIndex, controller: this.tabs }) {
              this.tabContents()
            }
            .barOverlap(false)
            .vertical(false)
            .scrollable(false)
            .layoutWeight(1)
            .width('100%')
            .onChange((index: number) => {
              this.currentIndex = index;
            })
          }
        }
        .width('100%')
        .height('100%')
        // 沉浸式出血：容器不做统一避让 padding——顶部由各页签刊头自补状态栏高度，
        // 底部悬浮栏净空由各页签滚动末尾留（Light.tabFloatClearance，真机实测栏高 56vp）
        .backgroundColor(C.ground)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }
      .hideTitleBar(true)
      .mode(NavigationMode.Stack)
      .width('100%')
      .height('100%')

      if (!this.ageAccepted) {
        this.ageGate()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.ground)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const width: number = Number(newArea.width);
      if (width > 0) {
        this.screenW = width;
      }
    })
  }

  /**
   * 页签双色图标：未选暖白（玻璃栏上可读）、选中朱砂（品牌唯一色），
   * MULTIPLE_COLOR 多色渲染，颜色随 HDS 高亮胶囊一起由系统切换。
   */
  private tabSymbol(icon: Resource): TabBarSymbol {
    const normal: SymbolGlyphModifier = new SymbolGlyphModifier(icon)
      .renderingStrategy(SymbolRenderingStrategy.MULTIPLE_COLOR)
      .fontColor(['#E7E3DA', '#E7E3DA']);
    const selected: SymbolGlyphModifier = new SymbolGlyphModifier(icon)
      .renderingStrategy(SymbolRenderingStrategy.MULTIPLE_COLOR)
      .fontColor([C.flame, C.flame]);
    // TabBarSymbol 在本 SDK 仅为类型声明，运行时无构造器，必须传普通对象字面量
    const symbol: TabBarSymbol = { normal: normal, selected: selected };
    return symbol;
  }

  /**
   * 页签项：图标双色 + 标签双色（选中朱砂 / 未选暖灰）。
   * 不设 labelStyle 时选中标签默认系统蓝 #FF007DFF，与朱砂图标冲突。
   */
  private tabBarStyle(label: string, icon: Resource): BottomTabBarStyle {
    return new BottomTabBarStyle(this.tabSymbol(icon), label)
      .labelStyle({ selectedColor: C.flame, unselectedColor: '#A8A196' });
  }

  @Builder
  ageGate() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(C.bg)

      Column() {
        Row({ space: 8 }) {
          Text('18+')
            .fontSize(C.fsKicker)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(T.trackKicker)
            .fontColor(C.onFlame)
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .backgroundColor(C.flame)
            .borderRadius(C.pill)
          Text('ADULTS ONLY')
            .fontSize(C.fsKicker)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(T.trackKicker)
            .fontColor(C.faint)
        }

        Text('每日大赛')
          .fontSize(C.fsMasthead)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(T.mastheadTrack)
          .fontColor(C.paper)
          .margin({ top: 22 })

        Row()
          .width(40)
          .height(2)
          .backgroundColor(C.flame)
          .margin({ top: 14, bottom: 20 })

        Text('本应用包含成人向图文与视频内容，仅面向 18 周岁以上成年人。继续使用即表示你已确认年龄，并愿意自行承担浏览行为带来的全部责任。')
          .fontSize(C.fsBodySm)
          .fontColor(C.muted)
          .lineHeight(26)
          .textAlign(TextAlign.Center)
          .padding({ left: 24, right: 24 })

        Text('我已满 18 周岁，继续进入')
          .fontSize(C.fsBody)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(0.2)
          .fontColor(C.onFlame)
          // 320vp 以下不再让固定 280 宽的主按钮贴边或溢出，宽屏仍收到 280
          .width('calc(100% - 48vp)')
          .constraintSize({ maxWidth: 280 })
          .height(52)
          .maxFontScale(1.15)
          .textAlign(TextAlign.Center)
          .backgroundColor(C.flame)
          .borderRadius(C.pill)
          .margin({ top: 34 })
          .onClick(() => {
            Store.setAgeAccepted();
          })

        Text('未满 18 周岁，退出应用')
          .fontSize(C.fsSub)
          .letterSpacing(0.2)
          .fontColor(C.faint)
          .height(44)
          .maxFontScale(1.15)
          .padding({ left: 18, right: 18 })
          .margin({ top: 6 })
          .onClick(() => {
            const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
            ctx.terminateSelf();
          })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .justifyContent(FlexAlign.Center)
    }
    .width('100%')
    .height('100%')
  }
}
