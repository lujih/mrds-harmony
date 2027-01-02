import { common } from '@kit.AbilityKit';
import { SymbolGlyphModifier, display } from '@kit.ArkUI';
import { HdsNavigation, HdsTabs, HdsTabsController, hdsMaterial } from '@kit.UIDesignKit';
import { C, T } from '../common/Theme';
import { SiteConfig } from '../common/SiteConfig';
import { Layout } from '../common/Layout';
import { Nav } from '../service/Nav';
import { ListParams } from '../model/Nav';
import { Store } from '../service/Store';
import { MaterialPolicy } from '../common/MaterialPolicy';
import { PrivacyMask } from '../common/PrivacyMask';
import { PRIVACY_POLICY_VERSION } from '../common/PrivacyPolicy';
import { AppRuntime } from '../service/AppRuntime';
import { ConsentStore } from '../service/ConsentStore';
import { HomeTab } from '../view/HomeTab';
import { CategoryTab } from '../view/CategoryTab';
import { SearchTab } from '../view/SearchTab';
import { MineTab } from '../view/MineTab';
import { ShortVideoTab } from '../view/ShortVideoTab';
import { PrivacyGate } from '../view/PrivacyGate';

/**
 * 首页容器：HdsNavigation 作为路由根视图，内容区是五个 HdsTabs 页签（短视频流入口居中）；
 * 子页面（detail / category / list / settings / player）通过 routerMap 注册为 HdsNavDestination。
 *
 * 沉浸式布局（鸿蒙7 沉浸光感，HDS 方案B）：
 * - 窗口全屏 + 透明系统栏（EntryAbility 已设），页面背景出血到状态栏与底栏之下；
 * - 顶部避让不再由容器统一 padding，改由各页签刊头自补状态栏高度
 *   （PageMasthead / SearchTab / MineTab 各读 topAvoid）；
 * - 底部 Tab 栏为悬浮玻璃栏（官方 HdsTabs「页签栏悬浮样式」三要素：
 *   barOverlap(true) + vertical(false) + barPosition=End）：栏高用官方 56vp，
 *   barBottomMargin 动态取底部避让高度（导航指示条/三键导航栏），
 *   材质用官方推荐的 ADAPTIVE 类型 + ADAPTIVE 等级（由系统按设备算力选档）；
 *   各页签滚动末尾留 Light.tabFloatClearance 净空，内容可延伸到栏下透出玻璃、停在栏上方；
 * - 页签图标走 BottomTabBarStyle + TabBarSymbol 双色渲染（未选暖白 / 选中朱砂），
 *   高亮胶囊由 HDS 系统原生渲染，不再自绘顶部短线书签。
 */
@Entry
@Component
struct Index {
  @State currentIndex: number = 0;
  /** HdsNavigation 根内容是否可见：被详情等路由覆盖时为 false，避免页签内视频在后台出声 */
  @State navBarVisible: boolean = true;
  /** 窗口级宽屏档位（窗口宽 ≥1080vp）：主导航由底部悬浮栏切换为左侧 96vp 纵向页签栏 */
  @State wideNav: boolean = false;
  @StorageProp('privacyAccepted') @Watch('onPrivacyAcceptedChanged') privacyAccepted: boolean = false;
  @StorageProp('ageAccepted') ageAccepted: boolean = false;
  @StorageProp('bottomAvoid') bottomAvoid: number = 0;
  @State privacyBusy: boolean = false;
  @State privacyError: string = '';
  @State businessReady: boolean = false;
  @State businessStarting: boolean = false;
  @State businessError: string = '';
  @State ageSaving: boolean = false;
  @State ageError: string = '';
  private pageActive: boolean = false;
  private runtimeStartRequested: boolean = false;
  private bootSeq: number = 0;
  private tabs: HdsTabsController = new HdsTabsController();
  private pageStack: NavPathStack = new NavPathStack();
  private hdsFloatingSupported: boolean = MaterialPolicy.isHdsFloatingMaterialSupported();

  aboutToAppear(): void {
    this.pageActive = true;
    this.runtimeStartRequested = false;
    Nav.bind(this.pageStack);
    MaterialPolicy.logStatus();
    // 短视频流通过 AppStorage 感知「当前主 Tab」与「根内容是否被路由覆盖」：
    // 跨 @Builder / TabContent 也可靠触发暂停/恢复。
    AppStorage.setOrCreate<number>('mainTabIndex', this.currentIndex);
    AppStorage.setOrCreate<boolean>('mainNavBarVisible', true);
    // 响应式布局初始种子：先用整屏显示尺寸（best-effort），随后由根列 onAreaChange 用真实窗口宽校正。
    // 页面内的宽屏判定统一读取 AppStorage.wideLayout，不再各自按扣除侧栏后的内容区宽度自判。
    try {
      const d = display.getDefaultDisplaySync();
      const w: number = this.getUIContext().px2vp(d.width);
      AppStorage.setOrCreate<number>('windowWidthVp', w);
      AppStorage.setOrCreate<boolean>('wideLayout', Layout.isWide(w));
      this.wideNav = Layout.isWide(w);
    } catch (e) {
    }
    this.resumeBusinessIfAuthorized();
  }

  aboutToDisappear(): void {
    this.pageActive = false;
    this.bootSeq++;
  }

  /** 授权状态可能在页面重建后才由旧页面的异步写盘完成，新页面也必须启动业务。 */
  onPrivacyAcceptedChanged(): void {
    this.resumeBusinessIfAuthorized();
  }

  private resumeBusinessIfAuthorized(): void {
    if (!this.pageActive || !this.privacyAccepted || !ConsentStore.isAccepted()) {
      return;
    }
    if (AppRuntime.isReady()) {
      this.businessReady = true;
      this.businessError = '';
    }
    // 即使已就绪也始终经过 AppRuntime，补偿被取消的延迟任务并处理待探测线路快照。
    this.startBusiness();
  }

  private async acceptPrivacy(): Promise<void> {
    if (this.privacyBusy) {
      return;
    }
    this.privacyBusy = true;
    this.privacyError = '';
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const ok: boolean = await ConsentStore.accept(ctx, PRIVACY_POLICY_VERSION);
      if (!ok) {
        this.privacyError = '保存选择失败，请重试。';
        return;
      }
      await this.startBusiness();
    } catch (e) {
      this.privacyError = '保存选择失败，请重试。';
    } finally {
      this.privacyBusy = false;
    }
  }

  private exitApp(): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      ctx.terminateSelf();
    } catch (e) {
    }
  }

  private async confirmAge(): Promise<void> {
    if (this.ageSaving) {
      return;
    }
    this.ageSaving = true;
    this.ageError = '';
    try {
      await Store.setAgeAccepted();
    } catch (e) {
      if (this.pageActive) {
        this.ageError = '年龄确认保存失败，请检查存储空间后重试。';
      }
      return;
    } finally {
      this.ageSaving = false;
    }
  }

  private async startBusiness(): Promise<void> {
    if (!this.pageActive || !ConsentStore.isAccepted() || this.businessStarting || this.runtimeStartRequested) {
      return;
    }
    this.runtimeStartRequested = true;
    this.businessStarting = true;
    this.businessError = '';
    this.bootSeq++;
    const seq: number = this.bootSeq;
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const ok: boolean = await AppRuntime.startAfterConsent(ctx);
      if (!this.pageActive || seq !== this.bootSeq) {
        return;
      }
      if (ok) {
        this.businessReady = true;
      } else {
        this.runtimeStartRequested = false;
        this.businessError = '应用初始化失败，请重试。';
      }
    } catch (e) {
      if (this.pageActive && seq === this.bootSeq) {
        this.runtimeStartRequested = false;
        this.businessError = '应用初始化失败，请重试。';
      }
    } finally {
      if (this.pageActive && seq === this.bootSeq) {
        this.businessStarting = false;
      }
    }
  }

  private switchTo(index: number): void {
    this.currentIndex = index;
    AppStorage.setOrCreate<number>('mainTabIndex', index);
    this.tabs.changeIndex(index);
  }

  private onTabChange(index: number): void {
    this.currentIndex = index;
    AppStorage.setOrCreate<number>('mainTabIndex', index);
  }

  /** 底部避让（vp）：导航指示条或三键导航栏高度，直接作为悬浮栏底边距 */
  private bottomVp(): number {
    return this.getUIContext().px2vp(this.bottomAvoid);
  }

  @Builder
  tabContents() {
    TabContent() {
      HomeTab({
        onOpenSearch: () => {
          this.switchTo(3);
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

    // 短视频流：入口固定在页签中间，竖向全屏短视频流由 ShortVideoTab 自绘完整沉浸内容
    TabContent() {
      ShortVideoTab()
    }
    .tabBar(this.tabBarStyle('视频', $r('sys.symbol.play_round_rectangle_fill')))

    TabContent() {
      SearchTab()
    }
    .tabBar(this.tabBarStyle('搜索', $r('sys.symbol.magnifyingglass')))

    TabContent() {
      MineTab()
    }
    .tabBar(this.tabBarStyle('我的', $r('sys.symbol.person')))
  }


  build() {
    Stack() {
      if (!this.privacyAccepted) {
        PrivacyGate({
          privacyBusy: this.privacyBusy,
          privacyError: this.privacyError,
          onAccept: () => {
            this.acceptPrivacy();
          },
          onDecline: () => {
            this.exitApp();
          }
        })
      } else if (!this.businessReady) {
        this.startupState()
      } else if (!this.ageAccepted) {
        this.ageGate()
      } else {
        this.mainContent()
      }

      // 最后入栈：窗口隐藏前盖住所有路由内容，避免最近任务快照泄露页面信息。
      PrivacyMask()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.ground)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }

  @Builder
  mainContent() {
      HdsNavigation(this.pageStack) {
        Column() {
          // 单一 HdsTabs 实例（按系统能力分两条静态路径，能力值在进程生命周期内不变）：
          // 跨 1080vp 断点时只切换布局属性（vertical / barPosition / 栏宽 / 材质），
          // 不再用 if/else 切换页签子树 —— ArkUI 条件分支会销毁并重建 TabContent，
          // 导致信息流滚动位置、搜索词/结果、短视频索引全部重置（PR #7 评审 P1）。
          if (this.hdsFloatingSupported) {
            // API 23+：窄屏保留官方悬浮玻璃页签；宽屏由同一实例切为 HDS 纵向侧边栏
            // （vertical(true) + BottomTabBarStyle，默认 96vp 宽，系统高亮胶囊不变）。
            HdsTabs({ barPosition: this.wideNav ? BarPosition.Start : BarPosition.End, index: this.currentIndex, controller: this.tabs }) {
              this.tabContents()
            }
            .vertical(this.wideNav)
            .barPosition(this.wideNav ? BarPosition.Start : BarPosition.End)
            .barWidth(this.wideNav ? Layout.navRailWidth : '100%')
            .barHeight(this.wideNav ? '100%' : 56)
            .barOverlap(!this.wideNav)
            .barBackgroundColor(this.wideNav ? C.ground : Color.Transparent)
            .barFloatingStyle(this.wideNav ? undefined : {
              // 官方最佳实践：底边距取导航指示条高度，避免悬浮页签与小白条重叠；
              // 取不到避让高度时回退系统间距资源（barBottomMargin 支持 Length/Resource）。
              barBottomMargin: this.bottomVp() > 0 ? this.bottomVp() : $r('sys.float.padding_level8'),
              // 智感握姿：页签跟随操作手左右布局（硬件不支持时由系统忽略）。
              adaptToHandedness: true,
              // 官方推荐：ADAPTIVE 材质 + ADAPTIVE 等级，由系统按设备算力自适应。
              systemMaterialEffect: {
                materialType: hdsMaterial.MaterialType.ADAPTIVE,
                materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
              }
            })
            .scrollable(false)
            .layoutWeight(1)
            .width('100%')
            .onChange((index: number) => {
              this.onTabChange(index);
            })
          } else {
            // API 20~22：不调用 API 23 的 barFloatingStyle/hdsMaterial，降级为基础页签栏；
            // 宽屏侧栏形态只用到 API 20 已有的 vertical/barPosition/barWidth 属性。
            HdsTabs({ barPosition: this.wideNav ? BarPosition.Start : BarPosition.End, index: this.currentIndex, controller: this.tabs }) {
              this.tabContents()
            }
            .vertical(this.wideNav)
            .barPosition(this.wideNav ? BarPosition.Start : BarPosition.End)
            .barWidth(this.wideNav ? Layout.navRailWidth : '100%')
            .barHeight(this.wideNav ? '100%' : 48)
            .barOverlap(false)
            .barBackgroundColor(this.wideNav ? C.ground : Color.Transparent)
            .scrollable(false)
            .layoutWeight(1)
            .width('100%')
            .onChange((index: number) => {
              this.onTabChange(index);
            })
          }
        }
        .width('100%')
        .height('100%')
        // 沉浸式出血：容器不做统一避让 padding——顶部由各页签刊头自补状态栏高度，
        // 底部悬浮栏净空由各页签滚动末尾留（Light.tabFloatClearance，真机实测栏高 56vp）
        .backgroundColor(C.ground)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const width: number = Number(newArea.width);
          if (width > 0) {
            // 宽屏档位只看窗口宽度；页面拿到的宽度会扣除 96vp 侧栏，1080–1175vp 窗口下
            // 不能用页面宽度自判 wide，否则会出现「有侧栏但内容仍是 800vp/竖排头条」的混合态。
            const wide: boolean = Layout.isWide(width);
            AppStorage.setOrCreate<number>('windowWidthVp', width);
            AppStorage.setOrCreate<boolean>('wideLayout', wide);
            if (wide !== this.wideNav) {
              this.wideNav = wide;
            }
          }
        })
      }
      .hideTitleBar(true)
      .mode(NavigationMode.Stack)
      .width('100%')
      .height('100%')
      .onNavBarStateChange((isVisible: boolean) => {
        this.navBarVisible = isVisible;
        AppStorage.setOrCreate<boolean>('mainNavBarVisible', isVisible);
      })
  }

  @Builder
  startupState() {
    Column({ space: 14 }) {
      Text('每日大赛')
        .fontSize(C.fsMasthead)
        .fontWeight(FontWeight.Bold)
        .fontColor(C.paper)
      if (this.businessError.length > 0) {
        Text(this.businessError)
          .fontSize(C.fsBody)
          .fontColor(C.paperSoft)
          .textAlign(TextAlign.Center)
        Text('重试')
          .fontSize(C.fsBody)
          .fontWeight(FontWeight.Bold)
          .fontColor(C.onFlame)
          .textAlign(TextAlign.Center)
          .constraintSize({ minHeight: 48 })
          .width('calc(100% - 48vp)')
          .constraintSize({ maxWidth: 280, minHeight: 52 })
          .padding({ top: 12, bottom: 12 })
          .backgroundColor(C.flame)
          .borderRadius(C.pill)
          .margin({ top: 10 })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('重试初始化')
          .onClick(() => {
            this.startBusiness();
          })
        Text('退出应用')
          .fontSize(C.fsSub)
          .fontColor(C.muted)
          .constraintSize({ minHeight: 48 })
          .padding({ left: 18, right: 18, top: 12, bottom: 12 })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('退出应用')
          .onClick(() => {
            this.exitApp();
          })
      } else {
        Text('正在准备内容…')
          .fontSize(C.fsBody)
          .fontColor(C.muted)
      }
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 24, right: 24 })
  }

  /**
   * 页签双色图标：未选暖白（玻璃栏上可读）、选中朱砂（品牌唯一色），
   * MULTIPLE_COLOR 多色渲染，颜色随 HDS 高亮胶囊一起由系统切换。
   */
  private tabSymbol(icon: Resource): TabBarSymbol {
    const normal: SymbolGlyphModifier = new SymbolGlyphModifier(icon)
      .renderingStrategy(SymbolRenderingStrategy.MULTIPLE_COLOR)
      .fontColor([C.paperSoft, C.paperSoft]);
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
      .labelStyle({ selectedColor: C.flame, unselectedColor: C.muted });
  }

  /** 年龄确认页的隐私提醒；完整政策已在隐私门中展示并取得同意。 */
  private showAgePrivacySummary(): void {
    try {
      this.getUIContext().getPromptAction().showDialog({
        title: '隐私与合规摘要',
        message: '本应用不要求账号，不接入第三方统计或广告 SDK。\n\n' +
          '本机保存：收藏、历史、搜索记录、播放进度、离线视频与线路/代理设置。\n\n' +
          '你主动搜索时，搜索词会发送给第三方内容站点；你主动发表评论时，昵称与评论正文会提交给内容站点。' +
          '收藏、历史与本地搜索记录不会回传给第三方。\n\n' +
          '仅使用浏览与离线下载所需的能力：网络访问、轻触振动、隐私窗口保护；' +
          '不申请通讯录、位置、麦克风等权限。\n\n' +
          '图文与视频来自「每日大赛」站点，客户端仅提供浏览；内容面向 18 周岁以上成年人。\n\n' +
          '进入后可在「我的 → 关于 → 隐私与合规」查看完整离线说明；应用维护者隐私联系渠道：' +
          SiteConfig.PRIVACY_CONTACT_URL,
        buttons: [
          { text: '知道了', color: C.paper }
        ]
      });
    } catch (e) {
    }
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

        Text(this.ageSaving ? '正在保存…' : '我已满 18 周岁，继续进入')
          .fontSize(C.fsBody)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(0.2)
          .fontColor(C.onFlame)
          // 320vp 以下不再让固定 280 宽的主按钮贴边或溢出，宽屏仍收到 280
          .width('calc(100% - 48vp)')
          .constraintSize({ maxWidth: 280 })
          .constraintSize({ minHeight: 52 })
          .padding({ top: 12, bottom: 12 })
          .textAlign(TextAlign.Center)
          .backgroundColor(C.flame)
          .borderRadius(C.pill)
          .margin({ top: 34 })
          .enabled(!this.ageSaving)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(this.ageSaving ? '正在保存年龄确认' : '我已满 18 周岁，继续进入')
          .onClick(() => {
            this.confirmAge();
          })

        if (this.ageError.length > 0) {
          Text(this.ageError)
            .fontSize(C.fsSub)
            .fontColor(C.flame)
            .textAlign(TextAlign.Center)
            .padding({ left: 24, right: 24, top: 12 })
            .accessibilityText(this.ageError)
        }

        Text('查看隐私与合规摘要')
          .fontSize(C.fsSub)
          .fontColor(C.paperSoft)
          .constraintSize({ minHeight: 48 })
          .padding({ left: 18, right: 18, top: 12, bottom: 12 })
          .margin({ top: 4 })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('查看隐私与合规摘要')
          .onClick(() => {
            this.showAgePrivacySummary();
          })

        Text('未满 18 周岁，退出应用')
          .fontSize(C.fsSub)
          .letterSpacing(0.2)
          .fontColor(C.muted)
          .constraintSize({ minHeight: 48 })
          .padding({ left: 18, right: 18, top: 12, bottom: 12 })
          .margin({ top: 2 })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('未满 18 周岁，退出应用')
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
