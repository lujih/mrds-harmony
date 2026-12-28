import { HdsNavDestination, HdsNavDestinationTitleMode } from '@kit.UIDesignKit';
import { C, Fmt, Light, T } from '../common/Theme';
import { Layout } from '../common/Layout';
import { Motion } from '../common/Motion';
import { DetailParams, ListParams } from '../model/Nav';
import { FavoriteRecord, HistoryRecord, PostItem } from '../model/Models';
import { Nav } from '../service/Nav';
import { Store } from '../service/Store';
import { NetImage } from '../view/NetImage';
import { RoundBackButton } from '../view/LightChrome';

/**
 * 三段切换里的一段：数字 17/800 + 标签 10/700（字距 1.1）+ 选中态下方 16×2 朱砂短线。
 *
 * 为什么抽成独立 struct：@Builder 多参数是值传递，切换 mode 时选中态不会重绘
 * （原 modeTab 就是这样，点第二段时第一段的高亮留在屏幕上）。
 * @Prop 让 count / label / selected 在父组件刷新后跟着重建，且只有这几项是外部输入。
 * 数字比标签重一档（paper vs muted / faint），让「条数」成为这一屏的信息主体。
 */
@Component
struct ListModeTab {
  @Prop label: string = '';
  @Prop count: number = 0;
  @Prop selected: boolean = false;
  onPick: () => void = () => {
  };

  build() {
    Column({ space: 4 }) {
      Text(this.count.toString())
        .fontSize(C.fsTitle)
        .fontWeight(800)
        .fontColor(this.selected ? C.paper : C.muted)
        .maxLines(1)

      Text(this.label)
        .fontSize(C.fsKicker)
        .fontWeight(700)
        .letterSpacing(T.trackMeta)
        .fontColor(this.selected ? C.muted : C.faint)
        .maxLines(1)

      // 选中短线用透明占位而不是条件渲染：三段底板高度恒为 56，切换时不抖
      Row()
        .width(16)
        .height(2)
        .borderRadius(1)
        .backgroundColor(this.selected ? C.flame : Color.Transparent)
    }
    .layoutWeight(1)
    .height(56)
    .justifyContent(FlexAlign.Center)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.label + ' ' + this.count.toString() + ' 条')
    .accessibilitySelected(this.selected)
    .onClick(() => {
      this.onPick();
    })
  }
}

/**
 * 收藏 / 稍后再看 / 历史（ARENA v5）：顺序与「我的」页事实行、分组行一致。
 *   标题栏（条数 + 清空菜单）→ 三段切换 → 64×64 缩略图行卡列表
 *   → 空态（EMPTY kicker + 一句说明 + 「去首页看看」胶囊）。
 *
 * 只做视觉与排版：数据取自 Store，删除 / 清空 / 跳详情的逻辑与改造前一致。
 */
@Component
export struct ListPage {
  incoming: Object = new Object();

  @State mode: string = 'favorites';
  @State items: PostItem[] = [];
  /** 列表滚动句柄：供标题栏滚动模糊 bindToScrollable 绑定 */
  private listScroller: Scroller = new Scroller();
  /** 顶栏滚动模糊开关：列表滚动偏移超过 20vp 后浮现 */
  @State topScrolled: boolean = false;
  @State sidePad: number = 0;
  /** 状态栏避让（px）：顶栏高度 = 56 + 状态栏，内容顶部留白同值 */
  @StorageProp('topAvoid') topAvoid: number = 0;

  private topInset(): number {
    return this.getUIContext().px2vp(this.topAvoid);
  }

  aboutToAppear(): void {
    const params: ListParams = this.incoming as ListParams;
    if (params !== undefined && params !== null && params.mode !== undefined) {
      this.mode = params.mode;
    }
    this.sync();
  }

  private sync(): void {
    const list: PostItem[] = [];
    if (this.mode === 'history') {
      const recs: HistoryRecord[] = Store.history();
      for (let i = 0; i < recs.length; i++) {
        list.push(recs[i].item);
      }
    } else if (this.mode === 'later') {
      const recs: FavoriteRecord[] = Store.laterList();
      for (let i = 0; i < recs.length; i++) {
        list.push(recs[i].item);
      }
    } else {
      const recs: FavoriteRecord[] = Store.favorites();
      for (let i = 0; i < recs.length; i++) {
        list.push(recs[i].item);
      }
    }
    this.items = list;
  }

  private switchMode(mode: string): void {
    if (this.mode === mode) {
      return;
    }
    this.mode = mode;
    this.sync();
    // 三段切换已收进列表首项：切换后回滚顶部，避免停在上一段的滚动位置
    if (this.items.length > 0) {
      this.listScroller.scrollToIndex(0);
    }
  }

  private countOf(mode: string): number {
    if (mode === 'history') {
      return Store.history().length;
    }
    if (mode === 'later') {
      return Store.laterList().length;
    }
    return Store.favorites().length;
  }

  private titleText(): string {
    return this.mode === 'history' ? '浏览历史' : (this.mode === 'later' ? '稍后再看' : '我的收藏');
  }

  /** 空态说明只留一句：三段各说清「内容从哪来」，不再堆第二行小字 */
  private emptyLine(): string {
    if (this.mode === 'history') {
      return '浏览过的内容会按时间出现在这里';
    }
    if (this.mode === 'later') {
      return '在详情页点「稍后」，内容会留在这里';
    }
    return '在详情页点「收藏」，内容会留在这里';
  }

  private open(item: PostItem): void {
    const params: DetailParams = new DetailParams();
    params.id = item.id;
    params.url = item.url;
    params.title = item.title;
    params.cover = item.cover;
    params.author = item.author;
    params.dateIso = item.dateIso;
    params.categories = item.categories;
    Nav.push('detail', params);
  }

  /** 作者与日期合成一段，日期为空时不留孤立分隔点 */
  private metaText(item: PostItem): string {
    const a: string = item.author.length > 0 ? item.author : '每日大赛';
    const d: string = Fmt.shortDate(item.dateIso, item.dateText);
    return d.length > 0 ? a + ' · ' + d : a;
  }

  private async clearAll(): Promise<void> {
    if (this.items.length === 0) {
      return;
    }
    try {
    if (this.mode === 'history') {
      const res = await this.getUIContext().getPromptAction().showDialog({
        title: '清空浏览历史',
        message: '将删除本机全部浏览记录，操作不可恢复。',
        buttons: [
          { text: '取消', color: C.muted },
          { text: '清空', color: C.flame }
        ]
      });
      if (res.index === 1) {
        await Store.clearHistory();
        this.sync();
      }
    } else if (this.mode === 'later') {
      const res = await this.getUIContext().getPromptAction().showDialog({
        title: '清空稍后再看',
        message: '将移除全部稍后再看内容。',
        buttons: [
          { text: '取消', color: C.muted },
          { text: '清空', color: C.flame }
        ]
      });
      if (res.index === 1) {
        await Store.clearLater();
        this.sync();
      }
    } else {
      const ids: string[] = [];
      for (let i = 0; i < this.items.length; i++) {
        ids.push(this.items[i].id);
      }
      const res = await this.getUIContext().getPromptAction().showDialog({
        title: '清空收藏',
        message: '将移除全部收藏内容。',
        buttons: [
          { text: '取消', color: C.muted },
          { text: '清空', color: C.flame }
        ]
      });
      if (res.index === 1) {
        for (let i = 0; i < ids.length; i++) {
          await Store.removeFavorite(ids[i]);
        }
      this.sync();
    }
    }
    } catch (e) {
      // 系统确认弹窗不可用时保持数据不变
    }
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.TopStart }) {
        Column() {
        if (this.items.length === 0) {
          // 三段切换在空态仍固定在标题栏下方（无列表可滚，不进列表首项）
          this.modeTabs(false)
          // 空态三件套：EMPTY kicker（唯一强调色）+ 一句说明 + 胶囊动作
          Column({ space: 10 }) {
            Text(this.emptyLine())
              .fontSize(C.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(C.paper)
              .lineHeight(22)
              .maxLines(2)
              .textAlign(TextAlign.Center)
              .padding({ left: 24, right: 24 })

            // 收藏/历史都是由 Index 栈 push 上来的：pop 一次即回到带首页页签的外壳，
            // 所以这里不另造「回首页」路由，避免出现重复页面。
            Text('去首页看看')
              .fontSize(C.fsSub)
              .fontWeight(FontWeight.Medium)
              .fontColor(C.paper)
              .constraintSize({ minHeight: 48 })
              .textAlign(TextAlign.Center)
              .padding({ left: 20, right: 20, top: 12, bottom: 12 })
              .backgroundColor(C.surface)
              .border({ width: 1, color: C.lineStrong })
              .borderRadius(C.pill)
              .margin({ top: 8 })
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .onClick(() => {
                Nav.pop();
              })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          List({ scroller: this.listScroller }) {
            // 三段切换收进列表首项随内容滚动：滚过标题栏时模糊背板可见
            ListItem() {
              this.modeTabs(true)
            }

            ForEach(this.items, (item: PostItem) => {
              ListItem() {
                this.itemRow(item)
              }
              .swipeAction({ end: this.deleteButton(item.id) })
            }, (item: PostItem) => item.id)

            // 列表底部留白用尾项，避免 List 的 padding 裁掉最后一条
            ListItem() {
              Row().width('100%').height(30)
            }
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
          // 不裁剪：内容可穿透到浮层顶栏下方（滚动模糊的前提）
          .clip(false)
            .onDidScroll((_scrollOffsetX: number, scrollOffsetY: number) => {
            const scrolled: boolean = scrollOffsetY > 20;
            if (scrolled !== this.topScrolled) {
              this.topScrolled = scrolled;
            }
          })
        }
        }
        .width('100%')
        .height('100%')
        // 顶部留白 = 浮层顶栏高（56 + 状态栏）：三段切换首项在栏下沿之下
        .padding({ top: 56 + this.topInset() })
        .backgroundColor(C.ground)

        this.topBar()
      }
      .width('100%')
      .height('100%')
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const width: number = Number(newArea.width);
        if (width > 0) {
          this.sidePad = Layout.sidePad(width);
        }
      })
    }
    // 系统标题栏隐藏（自绘覆盖层替代，理由见 CategoryPage 页头注）：MINI 模式与滚动绑定保留
    .hideTitleBar(true)
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .bindToScrollable([this.listScroller])
    .onShown(() => {
      this.sync();
    })
  }

  /** 浮层顶栏：返回浮钮 + 标题/条数 + 清空胶囊，静止透明、滚动后毛玻璃浮现 */
  @Builder
  topBar() {
    Row({ space: 12 }) {
      RoundBackButton({
        onTap: () => {
          Nav.pop();
        }
      })

      Column({ space: 1 }) {
        Text(this.titleText())
          .fontSize(C.fsTitle)
          .fontWeight(700)
          .fontColor(C.paper)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.items.length.toString() + ' 条 · 左滑移除')
          .fontSize(C.fsMicro)
          .fontColor(C.faint)
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text('清空')
        .fontSize(C.fsSub)
        .fontWeight(600)
        .fontColor(this.items.length > 0 ? C.paper : C.faint)
        .maxLines(1)
        .constraintSize({ minHeight: 48 })
        .padding({ left: 14, right: 14, top: 12, bottom: 12 })
        .backgroundColor(C.surface)
        .border({ width: 1, color: C.lineStrong })
        .borderRadius(C.pill)
        .opacity(this.items.length > 0 ? 1 : 0.45)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText('清空')
        .enabled(this.items.length > 0)
        .onClick(() => {
          if (this.items.length > 0) {
            this.clearAll();
          }
        })
    }
    .width('100%')
    .height(56 + this.topInset())
    .padding({ top: this.topInset(), left: 16 + this.sidePad, right: C.pageH + this.sidePad })
    .alignItems(VerticalAlign.Center)
    .backgroundColor(this.topScrolled ? Light.glassStrong : Color.Transparent)
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
    .border({ width: { bottom: 1 }, color: { bottom: this.topScrolled ? Light.glassLine : Color.Transparent } })
    .animation({ duration: Motion.duration(C.durFast), curve: Curve.EaseOut })
  }

  /**
   * 三段切换：56 高，底板与页面同色，只在底部压一条 1vp 淡线（不用整块 surface，
   * 否则标题栏、切换条、列表会形成三层包边，正文区域被压窄）。
   * 非空态时它是列表首项（随内容滚入标题栏下，模糊可见）；空态无列表可滚，
   * 仍固定在标题栏下方。inList 时两侧页边距由 List 自带 padding 提供，不重复加。
   */
  @Builder
  modeTabs(inList: boolean) {
    Row() {
      ListModeTab({
        label: '收藏',
        count: this.countOf('favorites'),
        selected: this.mode === 'favorites',
        onPick: () => {
          this.switchMode('favorites');
        }
      })
      ListModeTab({
        label: '稍后再看',
        count: this.countOf('later'),
        selected: this.mode === 'later',
        onPick: () => {
          this.switchMode('later');
        }
      })
      ListModeTab({
        label: '历史',
        count: this.countOf('history'),
        selected: this.mode === 'history',
        onPick: () => {
          this.switchMode('history');
        }
      })
    }
    .width('100%')
    .height(56)
    .padding({ left: inList ? 0 : C.pageH + this.sidePad, right: inList ? 0 : C.pageH + this.sidePad })
    .border({ width: { bottom: 1 }, color: { bottom: 0x14FFFFFF } })
  }

  /**
   * 行卡：左 64×64 缩略图（raised 底 + 12 圆角）+ 右两行标题与元信息。
   * 与信息流的 PostRow 同一套写法（10/0 内边距、1vp 0x14FFFFFF 行间线），
   * 收藏/历史读起来才像信息流的延续，而不是另开一套卡片。
   */
  @Builder
  itemRow(item: PostItem) {
    Row({ space: 12 }) {
      Stack() {
        NetImage({ src: item.cover, cover: true, targetWidth: 320 })
      }
      .width(64)
      .height(64)
      .backgroundColor(C.raised)
      .borderRadius(C.radiusM)
      .clip(true)

      Column({ space: 5 }) {
        Text(item.title)
          .width('100%')
          .fontSize(C.fsRowTitle)
          .fontWeight(600)
          .fontColor(C.paper)
          .lineHeight(22)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(this.metaText(item))
          .width('100%')
          .fontSize(C.fsKicker)
          .letterSpacing(0.2)
          .fontColor(C.faint)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .justifyContent(FlexAlign.Center)
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 1 }, color: { bottom: 0x14FFFFFF } })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
    .accessibilityGroup(true)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(item.title + '，' + this.metaText(item))
    .onClick(() => {
      this.open(item);
    })
  }

  /** 左滑移除：朱砂实心 + 墨色字（实心强调块上的文字统一用 onFlame，不用纯白） */
  @Builder
  deleteButton(id: string) {
    Column() {
      Text('移除')
        .fontSize(C.fsSub)
        .fontWeight(FontWeight.Medium)
        .letterSpacing(T.trackKicker)
        .fontColor(C.onFlame)
        .maxLines(1)
    }
    .width(68)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(C.flame)
    .borderRadius(C.radiusM)
    .margin({ left: 8 })
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText('移除这条内容')
    .onClick(() => {
      if (this.mode === 'history') {
        Store.removeHistory(id).then(() => {
          this.sync();
        });
      } else if (this.mode === 'later') {
        Store.removeLater(id).then(() => {
          this.sync();
        });
      } else {
        Store.removeFavorite(id).then(() => {
          this.sync();
        });
      }
    })
  }

}

/** routerMap 入口 */
@Builder
export function ListBuilder(name: string, param: Object) {
  ListPage({ incoming: param })
}
