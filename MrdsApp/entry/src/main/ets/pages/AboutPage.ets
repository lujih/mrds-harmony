import { bundleManager, common, Want } from '@kit.AbilityKit';
import { HdsNavDestination } from '@kit.UIDesignKit';
import { C, Light } from '../common/Theme';
import { Layout } from '../common/Layout';
import { SiteConfig } from '../common/SiteConfig';
import { SymIcon } from '../view/SymIcon';
import { AmbientGlow, GlassPanel, RoundBackButton } from '../view/LightChrome';
import { Nav } from '../service/Nav';
import { ParserConfig } from '../service/ParserConfig';
import { UpdateProxy, UpdateService, UpdateResult } from '../service/UpdateService';
import { Store } from '../service/Store';

/**
 * 关于（沉浸光感版）：设置页「关于」入口的落地页，也是隐私与合规的父页。
 *
 * 这一屏的问题：这是哪个应用、哪个版本、数据与合规去哪看。
 * 因此最大的块是身份玻璃卡——应用名 + 版本事实条（版本 / 构建号 / 解析规则版本，
 * 全部是真实读数，取不到构建号时显示「—」）。
 *
 * 子页面与动作：
 * - 检查更新：从 GitHub Releases 最新正式版本读取更新说明与 HAP 资产摘要，只提示并打开发布页；
 * - 隐私与合规：push 到 privacy 子页（全文离线静态页）；
 * - 技术构成：行内展开，文字取自旧设置页脚与隐私页的既有表述，不新写技术承诺。
 * 版权与 18+ 声明收在页脚声明卡，不再以 9 号小字贴边。
 */
@Component
export struct AboutPage {
  @StorageProp('topAvoid') topAvoid: number = 0;
  @State sidePad: number = 0;
  @State verName: string = 'v' + SiteConfig.APP_VERSION;
  @State verCode: number = 0;
  @State techExpanded: boolean = false;
  @State checkingUpdate: boolean = false;
  @State updateHint: string = '从 GitHub Releases 检查新版本';
  /** 当前按下的行 key；显式触摸状态机清零，避免按压覆膜滞留泛白。 */
  @State pressedRow: string = '';
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.loadVersion();
  }

  aboutToDisappear(): void {
    this.disposed = true;
  }

  private loadVersion(): void {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      this.verName = 'v' + info.versionName;
      this.verCode = info.versionCode;
    } catch (e) {
      // 取不到时保留 SiteConfig 里的静态版本，页面其余部分不受影响
    }
  }

  /** 状态栏避让高度（沉浸式布局由 EntryAbility 下发 px，这里换算成 vp） */
  private topInset(): number {
    return this.getUIContext().px2vp(this.topAvoid);
  }

  private buildText(): string {
    return this.verCode > 0 ? this.verCode.toString() : '—';
  }

  private pageRuleText(): string {
    return 'v' + ParserConfig.version().toString();
  }

  private toast(message: string, duration: number): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: duration });
    } catch (e) {
    }
  }

  private trackRowPress(key: string, event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      this.pressedRow = key;
    } else if (event.type === TouchType.Move || event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (this.pressedRow.length > 0) {
        this.pressedRow = '';
      }
    }
  }

  private releaseRowPress(): void {
    if (this.pressedRow.length > 0) {
      this.pressedRow = '';
    }
  }

  /** 检查更新：独立访问公开 GitHub Release；网络/限流失败给出可操作提示，不阻塞页面。 */
  private async checkUpdate(): Promise<void> {
    if (this.checkingUpdate) {
      return;
    }
    this.checkingUpdate = true;
    this.updateHint = '正在连接 GitHub…';
    this.toast('正在检查更新…', 1200);
    const proxy: UpdateProxy = new UpdateProxy();
    proxy.enabled = Store.proxyEnabled();
    proxy.host = Store.proxyHost();
    proxy.port = Store.proxyPort();
    const result: UpdateResult = await UpdateService.check(proxy, (): boolean => !this.disposed);
    if (this.disposed) {
      return;
    }
    this.checkingUpdate = false;
    if (result.status === 'latest') {
      this.updateHint = '当前 v' + result.currentName + ' · 已是最新';
      this.toast(result.message.length > 0 ? result.message : '当前已是最新版本', 2200);
      return;
    }
    if (result.status === 'new') {
      this.updateHint = '发现新版本 v' + result.versionName;
      let message: string = result.notes.length > 0 ? result.notes : '建议更新到最新版本';
      if (result.assetName.length > 0) {
        message += '\n\n安装包：' + result.assetName +
          (result.assetSizeMb.length > 0 ? ' · ' + result.assetSizeMb : '');
      }
      if (result.sha256.length > 0) {
        message += '\nSHA-256：' + result.sha256.substring(0, 16) + '…';
      }
      message += '\n\n将在浏览器打开 GitHub Release 页面，请下载 HAP 并按说明使用相同签名覆盖安装。';
      let openRelease: boolean = false;
      try {
        const res = await this.getUIContext().getPromptAction().showDialog({
          title: '发现新版本 ' + result.versionName,
          message: message,
          buttons: [
            { text: '稍后', color: C.muted },
            { text: '查看发布页', color: C.flame }
          ]
        });
        openRelease = res.index === 1;
      } catch (e) {
        openRelease = false;
      }
      if (!this.disposed && openRelease && result.url.length > 0) {
        const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
        const want: Want = { action: 'ohos.want.action.viewData', uri: result.url };
        ctx.startAbility(want).catch(() => {
          this.toast('没有可用的浏览器，请复制链接手动打开', 2000);
        });
      }
      return;
    }
    this.updateHint = '检查失败 · 点击重试';
    this.toast('检查失败：' + (result.message.length > 0 ? result.message : '更新服务不可用'), 2600);
  }

  build() {
    HdsNavDestination() {
      Stack() {
        AmbientGlow()

        Column() {
          this.topBar()

          Scroll() {
            Column() {
              Column() {
                this.identityPanel()
              }
              .width('100%')
              .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
              .margin({ top: 18 })

              this.sectionHead('更新与说明', '版本更新、隐私合规与技术构成', true)

              Column() {
                GlassPanel({ radius: 24 }) {
                  Column() {
                    this.linkRow('检查更新', () => this.updateHint, () => this.checkingUpdate ? '检查中' : '查看', false, true, () => {
                      this.checkUpdate();
                    })
                    this.linkRow('隐私与合规', () => '内容声明与使用条款', () => '', true, true, () => {
                      Nav.push('privacy', new Object());
                    })
                    this.techRow()
                  }
                  .width('100%')
                }
              }
              .width('100%')
              .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })

              this.sectionHead('声明', '内容来源与年龄要求', false)

              Column() {
                GlassPanel({ radius: 24 }) {
                  Column({ space: 10 }) {
                    Text('内容与版权声明')
                      .fontSize(C.fsBodySm)
                      .fontWeight(700)
                      .fontColor(C.paper)
                      .maxLines(2)
                    Text('本应用为内容浏览客户端，图文与视频内容由「每日大赛」站点及原作者提供，版权归其所有；本客户端仅提供浏览能力，不转存、不二次分发。内容仅面向 18 周岁以上用户，请遵守所在地法律法规。')
                      .fontSize(C.fsSub)
                      .lineHeight(21)
                      .fontColor(C.muted)
                      .width('100%')
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                  .padding(18)
                }
              }
              .width('100%')
              .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })

              Text('每日大赛 for HarmonyOS · ' + this.verName)
                .fontSize(C.fsMicro)
                .fontFeature('"tnum" 1')
                .fontColor(C.faint)
                .maxLines(2)
                .margin({ top: 22, bottom: 36 })
                .alignSelf(ItemAlign.Center)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
          .edgeEffect(EdgeEffect.Spring)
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

  /** 玻璃顶栏：与设置页同一套写法——透状态栏 + 强面模糊 + 底部高光线 */
  @Builder
  topBar() {
    Row({ space: 12 }) {
      RoundBackButton({
        onTap: () => {
          Nav.pop();
        }
      })

      Text('关于')
        .fontSize(C.fsHero)
        .fontWeight(800)
        .letterSpacing(-0.5)
        .fontColor(C.paper)
        .maxLines(2)
        .layoutWeight(1)
    }
    .width('100%')
    .height(60 + this.topInset())
    .padding({ left: 16 + this.sidePad, right: C.pageH + this.sidePad, top: this.topInset() })
    .backgroundColor(Light.glassStrong)
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
    .border({ width: { bottom: 1 }, color: { bottom: Light.glassLine } })
  }

  /** 分节头：与设置页同规格（16/700 + 12.5 口径说明） */
  @Builder
  sectionHead(title: string, desc: string, first: boolean) {
    Column({ space: 3 }) {
      Text(title)
        .fontSize(C.fsBody)
        .fontWeight(700)
        .fontColor(C.paper)
        .maxLines(2)
      Text(desc)
        .fontSize(C.fsCaption)
        .fontColor(C.muted)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: first ? 26 : 28, bottom: 10 })
  }

  /** 身份卡：应用名是本页最大的字，下方是版本事实条 */
  @Builder
  identityPanel() {
    GlassPanel({ radius: 26 }) {
      Column() {
        Row({ space: 16 }) {
          Stack({ alignContent: Alignment.Center }) {
            Text('赛')
              .fontSize(C.fsMasthead)
              .fontWeight(800)
              .letterSpacing(-1.1)
              .fontColor(C.onFlame)
              .maxLines(2)
          }
          .width(72)
          .height(72)
          .backgroundColor(C.flame)
          .border({ width: 1, color: Light.specLine })
          .borderRadius(22)
          .shadow({ radius: 20, color: 'Light.flameShadow', offsetX: 0, offsetY: 7 })

          Column({ space: 4 }) {
            Text('每日大赛')
              .fontSize(C.fsDisplay)
              .fontWeight(800)
              .letterSpacing(-0.6)
              .fontColor(C.paper)
              .maxLines(2)
            Text('内容浏览客户端')
              .fontSize(C.fsCaption)
              .fontColor(C.muted)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        this.factsRow()
      }
      .width('100%')
      .padding(20)
    }
  }

  /** 版本事实条：版本 / 构建号 / 页面规则，三枚真实读数等分 */
  @Builder
  factsRow() {
    Row() {
      this.factCell(this.verName, '版本')
      Row().width(1).height(38).backgroundColor(Light.hairline)
      this.factCell(this.buildText(), '构建号')
      Row().width(1).height(38).backgroundColor(Light.hairline)
      this.factCell(this.pageRuleText(), '页面规则')
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .margin({ top: 18 })
    .padding({ top: 16 })
    .border({ width: { top: 1 }, color: { top: Light.glassLine } })
  }

  @Builder
  factCell(value: string, label: string) {
    Column({ space: 4 }) {
      Text(value)
        .fontSize(C.fsBody)
        .fontWeight(700)
        .fontFeature('"tnum" 1')
        .fontColor(C.paper)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(label)
        .fontSize(C.fsMicro)
        .fontColor(C.muted)
        .maxLines(2)
    }
    .alignItems(HorizontalAlign.Start)
    .layoutWeight(1)
    .padding({ left: 4 })
    .accessibilityText(label + ' ' + value)
  }

  /**
   * 通用链接行：64 高、标题 15/600 + 副标 12.5，右侧 either「查看」文字动作或 chevron。
   * topLine 为真时在行尾压一条内缩分割线（左右各 18）。
   */
  @Builder
  linkRow(title: string, subOf: () => string, actionOf: () => string, showChevron: boolean, topLine: boolean,
    onTap: () => void) {
    Column() {
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(title)
            .fontSize(C.fsBodySm)
            .fontWeight(600)
            .letterSpacing(-0.1)
            .fontColor(C.paper)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(subOf())
            .fontSize(C.fsCaption)
            .fontColor(C.muted)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (showChevron) {
          SymIcon({ glyph: $r('sys.symbol.chevron_right'), glyphSize: 16, glyphColor: 'C.faint', glyphWeight: 500 })
        } else {
          Text(actionOf())
            .fontSize(C.fsCaption)
            .fontWeight(600)
            .fontColor(C.paper)
            .maxLines(2)
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 64 })
      .padding({ left: 18, right: 16 })
      .backgroundColor(this.pressedRow === 'link:' + title ? Light.pressed : 0x00000000)
      .onTouch((event: TouchEvent) => {
        this.trackRowPress('link:' + title, event);
      })
      .accessibilityText(title + '：' + subOf())
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .onClick(() => {
        this.releaseRowPress();
        onTap();
      })

      if (topLine) {
        Row()
          .width('100%')
          .height(1)
          .backgroundColor(Light.hairline)
          .margin({ left: 18, right: 18 })
      }
    }
    .width('100%')
  }

  /** 技术构成行：展开区放既有技术表述，收起时只占一行入口 */
  @Builder
  techRow() {
    Column() {
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text('技术构成')
            .fontSize(C.fsBodySm)
            .fontWeight(600)
            .letterSpacing(-0.1)
            .fontColor(C.paper)
            .maxLines(2)
          Text('ArkTS + ArkUI 原生界面 · AVPlayer 解码')
            .fontSize(C.fsCaption)
            .fontColor(C.muted)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.techExpanded ? '收起' : '展开')
          .fontSize(C.fsCaption)
          .fontWeight(600)
          .fontColor(C.paper)
          .maxLines(2)
      }
      .width('100%')
      .constraintSize({ minHeight: 64 })
      .padding({ left: 18, right: 16 })
      .backgroundColor(this.pressedRow === 'tech:技术构成' ? Light.pressed : 0x00000000)
      .onTouch((event: TouchEvent) => {
        this.trackRowPress('tech:技术构成', event);
      })
      .accessibilityText('技术构成，' + (this.techExpanded ? '已展开' : '已收起'))
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityChecked(this.techExpanded)
      .onClick(() => {
        this.releaseRowPress();
        this.techExpanded = !this.techExpanded;
      })

      if (this.techExpanded) {
        Text('界面用 ArkTS + ArkUI 原生构建，视频由系统 AVPlayer 解码站点 HLS 流，列表与详情由站点页面实时解析，不含 WebView 容器。收藏、历史、搜索记录与线路选择仅保存在本机沙箱，不集成广告、统计与第三方登录 SDK。')
          .fontSize(C.fsSub)
          .lineHeight(21)
          .fontColor(C.muted)
          .width('100%')
          .padding({ left: 18, right: 18, bottom: 18 })
      }
    }
    .width('100%')
  }
}

/** routerMap 入口 */
@Builder
export function AboutBuilder(name: string, param: Object) {
  AboutPage()
}
