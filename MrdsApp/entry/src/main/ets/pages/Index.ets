import { common } from '@kit.AbilityKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { HdsNavigation, HdsTabs, HdsTabsController, hdsMaterial } from '@kit.UIDesignKit';
import { C, T } from '../common/Theme';
import { SiteConfig } from '../common/SiteConfig';
import { Nav } from '../service/Nav';
import { ListParams } from '../model/Nav';
import { Store } from '../service/Store';
import { AppRuntime } from '../service/AppRuntime';
import { MaterialPolicy } from '../common/MaterialPolicy';
import { PrivacyMask } from '../common/PrivacyMask';
import { HomeTab } from '../view/HomeTab';
import { CategoryTab } from '../view/CategoryTab';
import { SearchTab } from '../view/SearchTab';
import { MineTab } from '../view/MineTab';
import { ShortVideoTab } from '../view/ShortVideoTab';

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
  @StorageProp('ageAccepted') ageAccepted: boolean = false;
  @StorageProp('privacyAcceptedVersion') privacyVersion: number = 0;
  @StorageProp('bottomAvoid') bottomAvoid: number = 0;
  private tabs: HdsTabsController = new HdsTabsController();
  private pageStack: NavPathStack = new NavPathStack();
  private hdsFloatingSupported: boolean = MaterialPolicy.isHdsFloatingMaterialSupported();

  aboutToAppear(): void {
    Nav.bind(this.pageStack);
    MaterialPolicy.logStatus();
    // 短视频流通过 AppStorage 感知「当前主 Tab」与「根内容是否被路由覆盖」：
    // 跨 @Builder / TabContent 也可靠触发暂停/恢复。
    AppStorage.setOrCreate<number>('mainTabIndex', this.currentIndex);
    AppStorage.setOrCreate<boolean>('mainNavBarVisible', true);
    if (this.privacyVersion >= SiteConfig.PRIVACY_VERSION && this.ageAccepted) {
      this.startBusiness();
    }
  }

  private startBusiness(): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      AppRuntime.startBusiness(ctx).catch(() => {
      });
    } catch (e) {
    }
  }

  private switchTo(index: number): void {
    this.currentIndex = index;
    AppStorage.setOrCreate<number>('mainTabIndex', index);
    this.tabs.changeIndex(index);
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


  @Builder
  mainContent() {
      HdsNavigation(this.pageStack) {
        Column() {
          if (this.hdsFloatingSupported) {
            // API 23+：HDS 官方悬浮玻璃页签，IMMERSIVE 材质随系统策略自适应。
            HdsTabs({ barPosition: BarPosition.End, index: this.currentIndex, controller: this.tabs }) {
              this.tabContents()
            }
            .barOverlap(true)
            .vertical(false)
            // 官方悬浮样式默认栏高即 56vp，显式固定便于与滚动净空常量对齐
            .barHeight(56)
            .barFloatingStyle({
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
              this.currentIndex = index;
              AppStorage.setOrCreate<number>('mainTabIndex', index);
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
              AppStorage.setOrCreate<number>('mainTabIndex', index);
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
      .onNavBarStateChange((isVisible: boolean) => {
        this.navBarVisible = isVisible;
        AppStorage.setOrCreate<boolean>('mainNavBarVisible', isVisible);
      })
  }

  build() {
    Stack() {
      if (this.privacyVersion < SiteConfig.PRIVACY_VERSION) {
        this.privacyGate()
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

  /** 年龄确认前的隐私摘要：不要求先进入应用才能了解数据处理方式。 */
  private showAgePrivacySummary(): void {
    try {
      this.getUIContext().getPromptAction().showDialog({
        title: '隐私与合规摘要',
        message: '本应用不要求账号，不接入第三方统计或广告 SDK。\n\n' +
          '本机保存：收藏、历史、搜索记录、播放进度、离线视频与线路/代理设置。\n\n' +
          '你主动搜索时，搜索词会发送给第三方内容站点；你主动发表评论时，昵称与评论正文会提交给内容站点。' +
          '收藏、历史与本地搜索记录不会回传给第三方。\n\n' +
          '仅使用浏览与离线下载所需的能力：网络访问、网络状态判断（仅 Wi-Fi 下载）、轻触振动、隐私窗口保护；' +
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
  privacyGate() {
    Stack() {
      Column().width('100%').height('100%').backgroundColor(C.bg)
      Column({ space: 12 }) {
        Text('隐私与个人信息保护')
          .fontSize(C.fsTitle)
          .fontWeight(FontWeight.Bold)
          .fontColor(C.paper)
        Scroll() {
          Text('每日大赛客户端隐私政策（版本 1）\n\n' +
            '一、同意前不联网\n' +
            '在你点击“同意并继续”前，应用只读取本机隐私同意状态，不初始化内容页面、不刷新规则或线路、不访问内容站点，也不加载图片、视频或发送评论。拒绝后应用退出。\n\n' +
            '二、应用处理的数据\n' +
            '1. 本机保存：收藏、浏览历史、搜索记录、线路与代理设置、播放进度、离线文件、诊断计数。这些数据保存在应用沙箱，不上传到应用维护者服务器，也不参与系统备份。\n' +
            '2. 你主动搜索时，搜索词会随搜索请求发送给第三方内容站点；你主动发表评论时，页面使用的昵称和评论正文会提交给内容站点，其他用户可以看见。\n' +
            '3. 收藏、历史与本地搜索记录仅用于本机展示，不会由应用回传第三方。\n\n' +
            '三、第三方请求与接收方\n' +
            '浏览、搜索、评论、图床与视频播放会向「每日大赛」站点及其图床、视频 CDN 发起网络请求；对方会收到 IP 地址、User-Agent、访问路径、搜索词或评论内容等完成请求所必需的信息。应用不集成广告、统计或第三方登录 SDK，不读取 OAID 等设备标识。\n\n' +
            '四、权限\n' +
            '使用网络访问、网络状态判断（仅 Wi-Fi 下载）、轻触振动、隐私窗口保护；不申请通讯录、位置、麦克风或摄像头。\n\n' +
            '五、保存、撤回与删除\n' +
            '本地数据保存在应用沙箱，可通过设置清除历史、搜索、缓存，或卸载应用删除全部本地数据。你可停止使用并撤回同意；已发送到第三方站点的搜索请求或评论无法由客户端保证删除，请联系内容站点处理。\n\n' +
            '六、未成年人\n' +
            '本应用仅面向 18 周岁以上成年人。\n\n' +
            '七、运营者与投诉渠道\n' +
            '本应用为开源客户端，维护者通过项目 Issue 渠道接收隐私咨询与投诉：' +
            SiteConfig.PRIVACY_CONTACT_URL + '\n内容侵权投诉还可通过内容站点公布的联系方式提交。')
            .fontSize(C.fsBodySm)
            .lineHeight(25)
            .fontColor(C.paperSoft)
            .width('100%')
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Auto)

        Text('同意并继续')
          .fontSize(C.fsBody)
          .fontWeight(FontWeight.Bold)
          .fontColor(C.onFlame)
          .width('100%')
          .constraintSize({ minHeight: 52 })
          .textAlign(TextAlign.Center)
          .padding({ top: 12, bottom: 12 })
          .backgroundColor(C.flame)
          .borderRadius(C.pill)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('同意隐私政策并继续')
          .onClick(() => {
            Store.acceptPrivacy(SiteConfig.PRIVACY_VERSION).then((): void => {
              if (this.ageAccepted) {
                this.startBusiness();
              }
            }).catch(() => {
            });
          })

        Text('不同意并退出')
          .fontSize(C.fsSub)
          .fontColor(C.muted)
          .constraintSize({ minHeight: 48 })
          .padding({ left: 18, right: 18, top: 12, bottom: 12 })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('不同意隐私政策并退出应用')
          .onClick(() => {
            const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
            ctx.terminateSelf();
          })
      }
      .width('100%')
      .height('100%')
      .padding({ left: 24, right: 24, top: 48, bottom: 28 })
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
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
          .constraintSize({ minHeight: 52 })
          .padding({ top: 12, bottom: 12 })
          .textAlign(TextAlign.Center)
          .backgroundColor(C.flame)
          .borderRadius(C.pill)
          .margin({ top: 34 })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('我已满 18 周岁，继续进入')
          .onClick(() => {
            Store.setAgeAccepted().then((): void => {
              this.startBusiness();
            }).catch(() => {
            });
          })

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
