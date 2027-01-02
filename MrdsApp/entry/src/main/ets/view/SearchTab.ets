import { C, Light, T } from '../common/Theme';
import { SiteService } from '../service/SiteService';
import { Store } from '../service/Store';
import { FeedList } from './FeedList';
import { SymIcon } from './SymIcon';
import { PageMasthead } from './PageMasthead';
import { Layout } from '../common/Layout';

/**
 * 搜索（设计稿 04）
 *
 * 版式：刊头 → 胶囊搜索框 → 推荐搜索 → 最近搜索（可换行胶囊）。
 *
 * 排版取舍：
 * 1. 刊头、搜索框、分节头、卡片各自吃自己的页边距（20），而不是统一套一层页面 padding。
 *    这样分节头可以做成「文字贴 20、右侧链接也贴 20」的通栏结构，卡片则独立成 16 圆角浮动块。
 * 2. 搜索框仍是官方 Search 组件：放大镜 / 清除键 / 提交按钮 / 返回键提交都由它托管，
 *    页面只负责把它调成胶囊（raised 底 + line 描边），键盘与光标行为完全不变。
 * 3. 搜索词来自站点常量推荐，不冒充实时热搜/热度数据；不展示伪热度条。
 */
@Component
export struct SearchTab {
  @State query: string = '';
  @State keyword: string = '';
  @State history: string[] = [];
  @State searchFocused: boolean = false;
  @State sidePad: number = 0;
  /** 窗口级宽屏标志（AppStorage.wideLayout）：推荐词卡片改双列、刊头放大、侧栏净空 */
  @StorageProp('wideLayout') @Watch('onWideLayoutChanged') wideLayout: boolean = false;
  private lastAreaWidth: number = 0;
  @State showAllRecommend: boolean = false;
  @StorageProp('storeRev') @Watch('onStoreChanged') storeRev: number = 0;
  /** 状态栏避让：沉浸式出血后刊头自补（EntryAbility 下发 px） */
  @StorageProp('topAvoid') topAvoid: number = 0;

  private applyLayout(width: number): void {
    this.lastAreaWidth = width;
    this.sidePad = Layout.browseSidePad(width, this.wideLayout);
  }

  private onWideLayoutChanged(): void {
    if (this.lastAreaWidth > 0) {
      this.applyLayout(this.lastAreaWidth);
    }
  }

  private topInset(): number {
    return this.getUIContext().px2vp(this.topAvoid);
  }
  aboutToAppear(): void {
    this.history = Store.searchHistory().slice(0);
  }

  /** 设置页清除搜索记录后，本页 capsule 立即同步 */
  private onStoreChanged(): void {
    this.history = Store.searchHistory().slice(0);
  }

  /** 推荐搜索固定取前 6 个词；来源是编辑常量，不是实时热搜。 */
  private hotWords(): string[] {
    return this.showAllRecommend ? SiteService.HOT_WORDS : SiteService.HOT_WORDS.slice(0, 6);
  }

  private submit(word: string): void {
    const w: string = word.trim();
    if (w.length === 0) {
      return;
    }
    this.query = w;
    this.keyword = w;
    // 提交后收起键盘，避免遮挡结果
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (e) {
    }
    Store.addSearch(w).then(() => {
      this.history = Store.searchHistory().slice(0);
    });
  }

  /** 清空搜索历史前确认，避免误触后无法找回 */
  private async clearHistory(): Promise<void> {
    if (this.history.length === 0) {
      return;
    }
    try {
      const res = await this.getUIContext().getPromptAction().showDialog({
        title: '清空搜索记录',
        message: '将删除本机全部搜索历史，操作不可恢复。',
        buttons: [
          { text: '取消', color: C.muted },
          { text: '清空', color: C.flame }
        ]
      });
      if (res.index === 1) {
        await Store.clearSearch();
        this.history = [];
      }
    } catch (e) {
    }
  }

  build() {
    Column() {
      this.pageHead()
      this.searchField()

      if (this.keyword.length === 0) {
        if (this.query.trim().length > 0) {
          this.suggestPanel()
        } else {
          this.discoverPanel()
        }
      } else {
        // 结果标题统一由 FeedList 的分节头显示，避免搜索词与条数重复两遍
        FeedList({
          mode: 'search',
          keyword: this.keyword,
          bottomInset: this.wideLayout ? Layout.railBottomClearance : Light.tabFloatClearance
        })
      }
    }
    .width('100%')
    .height('100%')
    // 根容器不留底 padding：净空走各面板滚动末尾（发现面板自带、结果走 FeedList.bottomInset）
    .backgroundColor(C.ground)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const width: number = Number(newArea.width);
      if (width > 0) {
        this.applyLayout(width);
      }
    })
  }

  /**
   * 刊头与首页/频道/我的共享 PageMasthead，保证四个主 Tab 的顶部基线一致。
   */
  @Builder
  pageHead() {
    Column() {
      PageMasthead({
        title: '搜索',
        en: '',
        sub: '标题 / 作者 / 频道',
        wide: this.wideLayout
      })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
  }

  /**
   * 搜索框：54 高、胶囊、raised 底 + 高对比交互边界；聚焦时边界加粗并转为浅朱砂。
   * 外边距 16/10 是给「刊头 → 输入 → 榜单」三段留呼吸，不再加额外分割线。
   */
  @Builder
  searchField() {
    Column() {
      Search({ value: this.query, placeholder: '输入关键词 / 作者 / 频道' })
        .width('100%')
        .height(54)
        .backgroundColor(C.raised)
        .border({ width: this.searchFocused ? 2 : 1, color: this.searchFocused ? C.flameSoft : C.lineStrong })
        .borderRadius(C.pill)
        .fontColor(C.paper)
        .placeholderColor(C.faint)
        .placeholderFont({ size: C.fsBodySm })
        .textFont({ size: C.fsBody })
        .caretStyle({ color: C.flame })
        .searchIcon({ size: 19, color: C.muted })
        // 清除键只在有输入时出现；空框上常驻一个 × 会像多余的控件
        .cancelButton({ style: CancelButtonStyle.INPUT, icon: { size: 18, color: C.faint } })
        .searchButton('搜索', { fontSize: C.fsSub, fontColor: C.flame })
        .onFocus(() => {
          this.searchFocused = true;
        })
        .onBlur(() => {
          this.searchFocused = false;
        })
        .onChange((v: string) => {
          this.query = v;
          // 输入内容一旦偏离已提交的关键词，就回到建议面板，
          // 避免页面继续显示上一组结果、搜索框里却已经是另一个词。
          if (v.trim() !== this.keyword) {
            this.keyword = '';
          }
        })
        .onSubmit((v: string) => {
          this.submit(v);
        })
    }
    .width('100%')
    .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
    .margin({ top: 16, bottom: 10 })
  }

  /**
   * 小分节头：左标题 + 可选副标，右侧仅在有真实动作时给文字动作（不渲染假入口）。
   */
  @Builder
  sectionHeadSm(title: string, sub: string, link: string, clickable: boolean, action: () => void) {
    Row() {
      Column({ space: 3 }) {
        Text(title)
          .fontSize(C.fsTitle)
          .fontWeight(800)
          .letterSpacing(-0.34)
          .fontColor(C.paper)
          .maxLines(1)
        if (sub.length > 0) {
          Text(sub)
            .fontSize(C.fsMicro)
            .fontWeight(700)
            .letterSpacing(T.trackKicker)
            .fontColor(C.faint)
            .maxLines(1)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (link.length > 0) {
        Text(link)
          .fontSize(C.fsKicker)
          .fontWeight(700)
          .fontColor(C.muted)
          .maxLines(1)
          .constraintSize({ minHeight: 48 })
          .padding({ left: 14, right: 2, top: 12, bottom: 12 })
          .textAlign(TextAlign.Center)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .onClick(() => {
            if (clickable) {
              action();
            }
          })
      }
    }
    .width('100%')
    .padding({ top: 12, left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, bottom: 6 })
    .alignItems(VerticalAlign.Center)
  }

  /** 推荐搜索：静态编辑词，不冒充实时热搜/热度；每行 48vp 可点。 */
  @Builder
  hotCard() {
    Column() {
      // 宽屏改双列（Flex 换行 + 50% 行宽），一屏能同时看到更多推荐词；
      // 手机/竖屏平板保持单列整行。
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.hotWords(), (w: string) => {
          Row({ space: 12 }) {
            Text(w)
              .fontSize(C.fsRowTitle)
              .fontWeight(600)
              .fontColor(C.paper)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            SymIcon({ glyph: $r('sys.symbol.magnifyingglass'), glyphSize: 16, glyphColor: C.faint, glyphWeight: 500 })
          }
          .width(this.wideLayout ? '50%' : '100%')
          .height(48)
          .padding({ left: 14, right: 14 })
          .border({
            width: { bottom: 1 },
            color: { bottom: Light.hairline }
          })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('搜索推荐词 ' + w)
          .onClick(() => {
            this.submit(w);
          })
        }, (w: string) => w)
      }
      .width('100%')
      .backgroundColor(C.surface)
      .border({ width: 1, color: C.line })
      .borderRadius(C.radiusL)
    }
    .width('100%')
    .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
  }

  /** 最近搜索：可换行胶囊，命中区 ≥48vp；空历史时整块不渲染。 */
  @Builder
  historyChips() {
    Column() {
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.history, (w: string) => {
          Row() {
            Text(w)
              .fontSize(C.fsSub)
              .fontColor(C.paperSoft)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .constraintSize({ minHeight: 48, minWidth: 48, maxWidth: '100%' })
          .padding({ left: 14, right: 14, top: 12, bottom: 12 })
          .backgroundColor(C.surface)
          .border({ width: 1, color: C.lineStrong })
          .borderRadius(C.pill)
          .margin({ right: 8, bottom: 8 })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('历史搜索 ' + w)
          .onClick(() => {
            this.submit(w);
          })
        }, (w: string) => w)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
  }

  private suggestions(): string[] {
    const q: string = this.query.trim().toLowerCase();
    const out: string[] = [];
    const pool: string[] = SiteService.HOT_WORDS.concat(this.history);
    for (let i = 0; i < pool.length && out.length < 8; i++) {
      const w: string = pool[i];
      if (w.toLowerCase().indexOf(q) >= 0 && out.indexOf(w) < 0) {
        out.push(w);
      }
    }
    return out;
  }

  /** 建议面板：输入中但未提交时的候选词，形态与热门榜一致（list-card 行），高度 48 */
  @Builder
  suggestPanel() {
    Column() {
      Column() {
        ForEach(this.suggestions(), (w: string, index: number) => {
          Row({ space: 10 }) {
            Text(w)
              .fontSize(C.fsRowTitle)
              .fontColor(C.paper)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('回车')
              .fontSize(C.fsMicro)
              .fontColor(C.faint)
              .maxLines(1)
          }
          .width('100%')
          .height(48)
          .border({
            width: { bottom: index === this.suggestions().length - 1 ? 0 : 1 },
            color: { bottom: Light.hairline }
          })
          .padding({ left: 14, right: 14 })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('搜索 ' + w)
          .onClick(() => {
            this.submit(w);
          })
        }, (w: string) => w)

        if (this.suggestions().length === 0) {
          Text('按回车搜索「' + this.query.trim() + '」')
            .fontSize(C.fsSub)
            .fontColor(C.faint)
            .width('100%')
            .padding({ top: 16, bottom: 16 })
        }
      }
      .width('100%')
      .backgroundColor(C.surface)
      .border({ width: 1, color: C.line })
      .borderRadius(C.radiusL)
    }
    .width('100%')
    .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
  }

  /** 发现面板：推荐搜索 → 最近搜索（频道入口由底部“频道”Tab 承担，不再重复）。 */
  @Builder
  discoverPanel() {
    Scroll() {
      Column() {
        this.sectionHeadSm('推荐搜索', '编辑精选关键词', this.showAllRecommend ? '收起' : '全部推荐词', true, () => {
          this.showAllRecommend = !this.showAllRecommend;
        })
        this.hotCard()

        // 无历史时不渲染「最近搜索」，避免出现一个空标题加一条空行
        if (this.history.length > 0) {
          this.sectionHeadSm('最近搜索', '', '清空', true, () => {
            this.clearHistory();
          })
          this.historyChips()
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ bottom: 44 + (this.wideLayout ? Layout.railBottomClearance : Light.tabFloatClearance) })
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
    .align(Alignment.TopStart)
  }
}
