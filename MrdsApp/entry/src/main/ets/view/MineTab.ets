import { bundleManager } from '@kit.AbilityKit';
import { Nav } from '../service/Nav';
import { C, Light, T } from '../common/Theme';
import { Layout } from '../common/Layout';
import { SymIcon } from './SymIcon';
import { AmbientGlow, GlassPanel } from './LightChrome';
import { ListParams } from '../model/Nav';
import { FavoriteRecord, HistoryRecord } from '../model/Models';
import { Store } from '../service/Store';

/**
 * 「我的」分组行规格。
 *
 * 为什么打成对象：行副标（「4 条 · 最近 11-01 17:17」）会随收藏/历史变化，
 * 而 @Builder 按值传多个参数时不刷新，只有单对象参数按引用传递才会跟着状态更新。
 */
interface MineRowSpec {
  glyph: Resource;
  title: string;
  sub: string;
  divider: boolean;
  action: () => void;
}

/** 档案卡事实格：独立组件接收 @Prop，收藏/稍后再看/历史计数变化时大数字会随父状态刷新 */
@Component
struct MineFactCell {
  @Prop count: number = 0;
  @Prop label: string = '';
  @Prop wide: boolean = false;
  onOpen: () => void = () => {};

  build() {
    Column({ space: 4 }) {
      Text(this.count.toString())
        .fontSize(this.wide ? C.fsStatWide : C.fsStat + 1)
        .fontWeight(700)
        .fontFeature('"tnum" 1')
        .fontColor(C.paper)
        .maxLines(1)
      Text(this.label)
        .fontSize(C.fsMicro)
        .fontColor(C.muted)
        .maxLines(1)
    }
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.Center)
    .layoutWeight(1)
    .constraintSize({ minHeight: 48 })
    .padding({ left: 4, top: 6, bottom: 6 })
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.label + ' ' + this.count.toString() + ' 条')
    .onClick(() => {
      this.onOpen();
    })
  }
}

/**
 * 我的（沉浸光感版）
 *
 * 这一屏的问题只有一句：我攒了什么、最近一次是什么。答案在档案卡的事实行里，
 * 因此三枚数字是全页最大的字（24/700），其余文字全部退到 15 以下。
 *
 * 版式（鸿蒙7 沉浸光感）：
 * - 背景层是 AmbientGlow：顶部暖朱砂光晕，下半截渐隐回纯色地面；
 * - 刊头只剩「我的」+ 一句说明，不再用英文 kicker 行；
 * - 身份与分组都是玻璃浮卡（GlassPanel），大圆角 + 高光上沿 + 柔影；
 * - 收藏 / 稍后再看 / 历史 / 设置各只出现一次：数字进事实行，入口进分组卡；
 * - 分组行去掉旧版图标底盒，只留 20 的素描字形，行底分割线收进文字列内（左缩进 56）。
 *
 * 沉浸式出血：容器不再统一避让，刊头自补状态栏高度（topInset），
 * 光晕从状态栏下开始；底部由根 Stack 的 tabFloatClearance 净空让给悬浮玻璃栏。
 */
@Component
export struct MineTab {
  @State sidePad: number = 0;
  /** 窗口级宽屏标志（AppStorage.wideLayout）：档案卡与内容分组并排双栏、侧栏底部净空 */
  @StorageProp('wideLayout') @Watch('onWideLayoutChanged') wide: boolean = false;
  private lastAreaWidth: number = 0;
  @StorageProp('baseUrl') baseUrl: string = Store.DEFAULT_BASE;
  /** 状态栏避让：沉浸式出血后刊头自补（EntryAbility 下发 px） */
  @StorageProp('topAvoid') topAvoid: number = 0;

  private topInset(): number {
    return this.getUIContext().px2vp(this.topAvoid);
  }

  private applyLayout(width: number): void {
    this.lastAreaWidth = width;
    this.sidePad = Layout.browseSidePad(width, this.wide);
  }

  private onWideLayoutChanged(): void {
    if (this.lastAreaWidth > 0) {
      this.applyLayout(this.lastAreaWidth);
    }
  }
  @State favCount: number = 0;
  @State histCount: number = 0;
  @State laterCount: number = 0;
  /** 分组行副标：条数 + 最近时间 */
  @State favNote: string = '';
  @State laterNote: string = '';
  @State histNote: string = '';
  @State verName: string = 'v—';
  @State verCode: number = 0;
  /** 当前按下的分组行标题；由触摸生命周期显式清零，替代会滞留的 stateStyles.pressed 覆膜。 */
  @State pressedRow: string = '';
  @StorageProp('storeRev') @Watch('onStoreChanged') storeRev: number = 0;

  aboutToAppear(): void {
    this.loadVersion();
    this.sync();
  }

  private onStoreChanged(): void {
    this.sync();
  }

  private loadVersion(): void {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      this.verName = 'v' + info.versionName;
      this.verCode = info.versionCode;
    } catch (e) {
      // 取不到时保留占位，不影响页面其余部分
    }
  }

  private sync(): void {
    const favs: FavoriteRecord[] = Store.favorites();
    const hists: HistoryRecord[] = Store.history();
    const later: FavoriteRecord[] = Store.laterList();
    this.favCount = favs.length;
    this.histCount = hists.length;
    this.laterCount = later.length;
    this.favNote = this.favNoteOf(favs);
    this.laterNote = this.laterNoteOf(later);
    this.histNote = this.histNoteOf(hists);
  }

  private trackRowPress(title: string, event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      this.pressedRow = title;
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

  /** 收藏副标：条数 + 「最近 …」；条数为 0 时给一句能直接照做的空态文案 */
  private favNoteOf(recs: FavoriteRecord[]): string {
    if (recs.length === 0) {
      return '还没有收藏 · 在详情页点收藏';
    }
    const t: string = this.timeLabel(recs[0].savedAt);
    return t.length > 0 ? recs.length.toString() + ' 条 · 最近 ' + t : recs.length.toString() + ' 条';
  }

  /** 稍后再看副标：与收藏同口径，按加入时间倒序取第一条 */
  private laterNoteOf(recs: FavoriteRecord[]): string {
    if (recs.length === 0) {
      return '还没有加入 · 在详情页点稍后再看';
    }
    const t: string = this.timeLabel(recs[0].savedAt);
    return t.length > 0 ? recs.length.toString() + ' 条 · 最近加入 ' + t : recs.length.toString() + ' 条';
  }

  /** 历史副标：条数 + 最近时间（「今天 23:08」本身已带日期语义，不再加「最近」） */
  private histNoteOf(recs: HistoryRecord[]): string {
    if (recs.length === 0) {
      return '还没有浏览记录 · 看过即记';
    }
    const t: string = this.timeLabel(recs[0].viewedAt);
    return t.length > 0 ? recs.length.toString() + ' 条 · ' + t : recs.length.toString() + ' 条';
  }

  /** 时间标签：当天只给时分，跨天补 MM-DD；时间戳缺失时返回空串由调用处降级 */
  private timeLabel(ts: number): string {
    if (ts <= 0) {
      return '';
    }
    const d: Date = new Date(ts);
    const now: Date = new Date();
    const hh: string = d.getHours().toString().padStart(2, '0');
    const mm: string = d.getMinutes().toString().padStart(2, '0');
    const sameDay: boolean = d.getFullYear() === now.getFullYear() &&
      d.getMonth() === now.getMonth() && d.getDate() === now.getDate();
    if (sameDay) {
      return '今天 ' + hh + ':' + mm;
    }
    const mo: string = (d.getMonth() + 1).toString().padStart(2, '0');
    const dd: string = d.getDate().toString().padStart(2, '0');
    return mo + '-' + dd + ' ' + hh + ':' + mm;
  }

  /** 线路地址只留 host：协议与结尾斜杠对读者没有信息量 */
  private hostText(): string {
    let s: string = this.baseUrl;
    if (s.indexOf('https://') === 0) {
      s = s.substring(8);
    } else if (s.indexOf('http://') === 0) {
      s = s.substring(7);
    }
    while (s.length > 0 && s.charAt(s.length - 1) === '/') {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  private versionText(): string {
    return this.verCode > 0 ? this.verName + ' · 构建 ' + this.verCode.toString() : this.verName;
  }

  /** 只反映是否保存了线路地址，不把「已配置」说成「线路正常」 */
  private hasConfiguredRoute(): boolean {
    return this.baseUrl.trim().length > 0;
  }

  private routeStatusText(): string {
    return this.hasConfiguredRoute() ? '已配置线路' : '未配置线路';
  }

  private openList(mode: string): void {
    const params: ListParams = new ListParams();
    params.mode = mode;
    Nav.push('list', params);
  }

  private openSettings(): void {
    Nav.push('settings', new Object());
  }

  build() {
    Stack() {
      AmbientGlow()

      Scroll() {
        Column() {
          this.pageHead()

          if (this.wide) {
            // 宽屏双栏：左 5/11 档案卡，右 6/11 内容分组；两侧留白统一由本行承担
            Row({ space: 20 }) {
              Column() {
                this.profileCard()
              }
              .layoutWeight(5)

              Column() {
                this.sectionTitle('内容', '本机内容')
                this.groupCard()
              }
              .layoutWeight(6)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
            .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
            .margin({ top: 18 })
          } else {
            Column() {
              this.profileCard()
            }
            .width('100%')
            .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
            .margin({ top: 18 })

            this.sectionTitle('内容', '本机内容')

            Column() {
              this.groupCard()
            }
            .width('100%')
            .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
          }

          this.foot()
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.TopStart)
      .onVisibleAreaChange([0.0, 1.0], (visible: boolean) => {
        // 从详情页返回、或切到本页签时重算计数，避免收藏后数字停在上一次
        if (visible) {
          this.sync();
        }
      })
    }
    .width('100%')
    .height('100%')
    // 根容器不留底 padding：净空走滚动末尾（页脚底边距），内容能延伸到玻璃栏下
    .backgroundColor(C.ground)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const width: number = Number(newArea.width);
      if (width > 0) {
        this.applyLayout(width);
      }
    })
  }

  /** 刊头：一句大标题 + 一句说明，本页不回答的问题不放在首屏 */
  @Builder
  pageHead() {
    Column({ space: 8 }) {
      Text('我的')
        .fontSize(this.wide ? C.fsMastheadWide : C.fsMasthead)
        .fontWeight(800)
        .letterSpacing(this.wide ? T.mastheadTrackWide : T.mastheadTrack)
        .fontColor(C.paper)
        .maxLines(2)

      Text('收藏、历史与稍后再看，只存放在这台设备上。')
        .fontSize(C.fsSub)
        .lineHeight(20)
        .fontColor(C.muted)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({
      top: 10 + this.topInset(),
      left: C.pageH + this.sidePad,
      right: C.pageH + this.sidePad
    })
  }

  /** 分节头：标题 + 右端一句口径说明（不做英文装饰行） */
  @Builder
  sectionTitle(title: string, note: string) {
    Row() {
      Text(title)
        .fontSize(C.fsTitle)
        .fontWeight(800)
        .letterSpacing(-0.34)
        .fontColor(C.paper)
        .maxLines(1)
        .layoutWeight(1)
      Text(note)
        .fontSize(C.fsMicro)
        .fontColor(C.faint)
        .maxLines(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({
      top: this.wide ? 0 : 24,
      left: this.wide ? 0 : C.pageH + this.sidePad,
      right: this.wide ? 0 : C.pageH + this.sidePad,
      bottom: 12
    })
  }

  /** 档案玻璃卡：身份 + 线路配置状态，上半截；下半截是本页答案——三等分事实数字 */
  @Builder
  profileCard() {
    GlassPanel({ radius: 26 }) {
      Column() {
        Row({ space: 14 }) {
          Image($r('app.media.startIcon'))
            .width(60)
            .height(60)
            .objectFit(ImageFit.Contain)
            .border({ width: 1, color: Light.specLine })
            .borderRadius(C.radiusL)
            .shadow({ radius: 18, color: Light.flameShadow, offsetX: 0, offsetY: 6 })
            .accessibilityLevel('no')

          Column({ space: 4 }) {
            Text('每日大赛')
              .fontSize(C.fsLg)
              .fontWeight(800)
              .letterSpacing(-0.4)
              .fontColor(C.paper)
              .maxLines(1)
            Text(this.hostText())
              .fontSize(C.fsSub)
              .fontFeature('"tnum" 1')
              .fontColor(C.muted)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Row({ space: 6 }) {
            Row()
              .width(6)
              .height(6)
              .borderRadius(3)
              .backgroundColor(this.hasConfiguredRoute() ? C.muted : C.faint)
            Text(this.routeStatusText())
              .fontSize(C.fsMicro)
              .fontWeight(600)
              .fontColor(C.muted)
              .maxLines(1)
          }
          .alignItems(VerticalAlign.Center)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .backgroundColor(Light.glass)
          .border({ width: 1, color: Light.glassLine })
          .borderRadius(C.pill)
          .accessibilityText(this.routeStatusText())
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        this.factsRow()
      }
      .width('100%')
      .padding(20)
    }
  }

  /**
   * 档案事实行：三等分，数字（24/700 等宽）压标签（12）上方，
   * 竖线只压数字区高度；每格可点进对应列表，保留旧 openList 行为。
   */
  @Builder
  factsRow() {
    Row() {
      MineFactCell({
        count: this.favCount,
        label: '收藏',
        wide: this.wide,
        onOpen: () => {
          this.openList('favorites');
        }
      })
      Row().width(1).height(38).backgroundColor(Light.hairline)
      MineFactCell({
        count: this.laterCount,
        label: '稍后再看',
        wide: this.wide,
        onOpen: () => {
          this.openList('later');
        }
      })
      Row().width(1).height(38).backgroundColor(Light.hairline)
      MineFactCell({
        count: this.histCount,
        label: '历史',
        wide: this.wide,
        onOpen: () => {
          this.openList('history');
        }
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .margin({ top: 18 })
    .padding({ top: 16 })
    .border({ width: { top: 1 }, color: { top: Light.glassLine } })
  }

  /** 分组卡：收藏 / 稍后再看 / 历史 / 设置 四行共用一张玻璃卡，行间细线只在文字列内 */
  @Builder
  groupCard() {
    GlassPanel({ radius: 24 }) {
      Column() {
        this.groupRow({
          glyph: $r('sys.symbol.heart'),
          title: '我的收藏',
          sub: this.favNote,
          divider: true,
          action: () => {
            this.openList('favorites');
          }
        })
        this.groupRow({
          glyph: $r('sys.symbol.bookmark'),
          title: '稍后再看',
          sub: this.laterNote,
          divider: true,
          action: () => {
            this.openList('later');
          }
        })
        this.groupRow({
          glyph: $r('sys.symbol.clock'),
          title: '浏览历史',
          sub: this.histNote,
          divider: true,
          action: () => {
            this.openList('history');
          }
        })
        this.groupRow({
          glyph: $r('sys.symbol.gearshape'),
          title: '设置',
          sub: '线路 / 网络 / 播放 / 离线视频 / 数据',
          divider: true,
          action: () => {
            this.openSettings();
          }
        })
        this.groupRow({
          glyph: $r('sys.symbol.info_circle'),
          title: '关于',
          sub: '版本、更新与合规说明',
          divider: false,
          action: () => {
            Nav.push('about', new Object());
          }
        })
      }
      .width('100%')
    }
  }

  /**
   * 单条分组行：20 素描字形（无底盒）→ 标题 15/600 + 副标 12.5 → chevron。
   * 分割线左缩进到文字列（56vp），不画满卡宽，按压时整行白 10% 覆膜。
   */
  @Builder
  groupRow(row: MineRowSpec) {
    Column() {
      Row({ space: 12 }) {
        Row() {
          SymIcon({ glyph: row.glyph, glyphSize: 21, glyphColor: C.muted, glyphWeight: 500 })
        }
        .width(28)
        .height(28)
        .justifyContent(FlexAlign.Center)

        Column({ space: 4 }) {
          Text(row.title)
            .fontSize(C.fsBodySm)
            .fontWeight(600)
            .letterSpacing(-0.14)
            .fontColor(C.paper)
            .maxLines(2)
          Text(row.sub)
            .fontSize(C.fsSub)
            .fontColor(C.faint)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        SymIcon({ glyph: $r('sys.symbol.chevron_right'), glyphSize: 16, glyphColor: C.faint, glyphWeight: 500 })
      }
      .width('100%')
      .constraintSize({ minHeight: 68 })
      .padding({ left: 18, right: 16 })
      .backgroundColor(this.pressedRow === row.title ? Light.pressed : 0x00000000)
      .onTouch((event: TouchEvent) => {
        this.trackRowPress(row.title, event);
      })
      .accessibilityText(row.title + '：' + row.sub)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .onClick(() => {
        // 跳转/弹层前主动清除按压态，避免导航吞掉 Up 事件后背景一直泛白。
        this.releaseRowPress();
        row.action();
      })

      if (row.divider) {
        Row()
          .width('100%')
          .height(1)
          .backgroundColor(Light.hairline)
          .margin({ left: 58 })
      }
    }
    .width('100%')
  }

  /** 页脚：声明整句可读（13/20）+ 版本与分级收尾行 */
  @Builder
  foot() {
    Column() {
      Text('本应用为内容浏览客户端，内容由站点提供。请确认你已满 18 周岁，并遵守所在地法律法规。')
        .fontSize(C.fsSub)
        .lineHeight(20)
        .fontColor(C.muted)
        .width('100%')

      Row() {
        Text(this.versionText())
          .fontSize(C.fsMicro)
          .fontFeature('"tnum" 1')
          .fontColor(C.faint)
          .maxLines(1)
        Blank()
        Text('18+ · 仅限成人')
          .fontSize(C.fsMicro)
          .fontWeight(600)
          .fontColor(C.muted)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .border({ width: 1, color: Light.glassLine })
          .borderRadius(C.pill)
          .maxLines(1)
      }
      .width('100%')
      .margin({ top: 14 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({
      left: C.pageH + this.sidePad,
      right: C.pageH + this.sidePad,
      bottom: 34 + (this.wide ? Layout.railBottomClearance : Light.tabFloatClearance)
    })
    .margin({ top: 22 })
  }
}
