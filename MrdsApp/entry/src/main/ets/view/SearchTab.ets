import { C, Fmt, Light, T } from '../common/Theme';
import { SiteService } from '../service/SiteService';
import { Store } from '../service/Store';
import { FeedList } from './FeedList';
import { SymIcon } from './SymIcon';

/**
 * 搜索（设计稿 04）
 *
 * 版式：刊头 → 胶囊搜索框 → 热门榜（细热度条）→ 最近搜索（可换行胶囊）→ 按频道浏览卡。
 *
 * 排版取舍：
 * 1. 刊头、搜索框、分节头、卡片各自吃自己的页边距（20），而不是统一套一层页面 padding。
 *    这样分节头可以做成「文字贴 20、右侧链接也贴 20」的通栏结构，卡片则独立成 16 圆角浮动块。
 * 2. 搜索框仍是官方 Search 组件：放大镜 / 清除键 / 提交按钮 / 返回键提交都由它托管，
 *    页面只负责把它调成胶囊（raised 底 + line 描边），键盘与光标行为完全不变。
 * 3. 热门榜的热度条宽度按名次递减（100/82/64/54/44/31%），前 3 名为朱砂，
 *    第 4 名之后换暖灰，让「前三是重点」这件事靠颜色与长度双重表达。
 */
@Component
export struct SearchTab {
  @State query: string = '';
  @State keyword: string = '';
  @State history: string[] = [];
  @StorageProp('storeRev') @Watch('onStoreChanged') storeRev: number = 0;
  /** 状态栏避让：沉浸式出血后刊头自补（EntryAbility 下发 px） */
  @StorageProp('topAvoid') topAvoid: number = 0;

  private topInset(): number {
    return this.getUIContext().px2vp(this.topAvoid);
  }
  /**
   * 「按频道浏览」的跳转出口：SearchTab 拿不到 HdsTabs 的切页能力，
   * 也不该凭空 push 某个具体频道，因此由容器注入回调（Index 未接线时保持纯视觉，不造假入口）。
   */
  onOpenChannels: () => void = () => {
  };

  aboutToAppear(): void {
    this.history = Store.searchHistory().slice(0);
  }

  /** 设置页清除搜索记录后，本页 capsule 立即同步 */
  private onStoreChanged(): void {
    this.history = Store.searchHistory().slice(0);
  }

  /** 榜单固定取前 6 个热词：设计给的热度阶梯只有 6 档，多出来的词会破坏递减比例 */
  private hotWords(): string[] {
    return SiteService.HOT_WORDS.slice(0, 6);
  }

  private hotCount(): number {
    return this.hotWords().length;
  }

  /** 热度条填充宽度（轨道 64vp）：按名次取设计给定的百分比，超出档位按最窄一档 */
  private heatWidth(index: number): number {
    const pct: number[] = [100, 82, 64, 54, 44, 31];
    const p: number = index >= 0 && index < pct.length ? pct[index] : 31;
    return 64 * p / 100;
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
        FeedList({ mode: 'search', keyword: this.keyword, bottomInset: Light.tabFloatClearance })
      }
    }
    .width('100%')
    .height('100%')
    // 根容器不留底 padding：净空走各面板滚动末尾（发现面板自带、结果走 FeedList.bottomInset）
    .backgroundColor(C.ground)
  }

  /**
   * 刊头：30/800 主标题 + 10/700 kicker。
   * 标题行距收到 -1.2vp、kicker 拉开 1.1vp，一紧一松是这一版刊头的性格。
   */
  @Builder
  pageHead() {
    Column({ space: 6 }) {
      Text('搜索')
        .fontSize(C.fsMasthead)
        .fontWeight(800)
        .letterSpacing(T.mastheadTrack)
        .fontColor(C.paper)
        .maxLines(1)

      Row({ space: 7 }) {
        Text('SEARCH')
          .fontSize(C.fsKicker)
          .fontWeight(700)
          .letterSpacing(T.trackMeta)
          .fontColor(C.flame)
          .maxLines(1)
        Text('·')
          .fontSize(C.fsKicker)
          .fontWeight(700)
          .letterSpacing(T.trackMeta)
          .fontColor(C.faint)
          .maxLines(1)
        Text('标题 / 作者 / 频道')
          .fontSize(C.fsKicker)
          .fontWeight(700)
          .letterSpacing(T.trackMeta)
          .fontColor(C.faint)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: 2 + this.topInset(), left: C.pageH, right: C.pageH })
  }

  /**
   * 搜索框：54 高、胶囊、raised 底 + line 描边。
   * 外边距 16/10 是给「刊头 → 输入 → 榜单」三段留呼吸，不再加额外分割线。
   */
  @Builder
  searchField() {
    Column() {
      Search({ value: this.query, placeholder: '输入关键词 / 作者 / 频道' })
        .width('100%')
        .height(54)
        .backgroundColor(C.raised)
        .border({ width: 1, color: C.line })
        .borderRadius(C.pill)
        .fontColor(C.paper)
        .placeholderColor(C.faint)
        .placeholderFont({ size: C.fsSub })
        .textFont({ size: C.fsSub })
        .caretStyle({ color: C.flame })
        .searchIcon({ size: 19, color: C.faint })
        // 清除键只在有输入时出现；空框上常驻一个 × 会像多余的控件
        .cancelButton({ style: CancelButtonStyle.INPUT, icon: { size: 18, color: C.faint } })
        .searchButton('搜索', { fontSize: C.fsSub, fontColor: C.flame })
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
    .padding({ left: C.pageH, right: C.pageH })
    .margin({ top: 16, bottom: 10 })
  }

  /**
   * 小分节头：左「标题 17/800 + 副标 9/700 字距 1.3」两行，右侧一个低层级文字动作。
   * clickable 为 false 时只当标签用（如「完整榜单」没有落地页，不做假点击）。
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
        Text(sub)
          .fontSize(C.fsMicro)
          .fontWeight(700)
          .letterSpacing(T.trackKicker)
          .fontColor(C.faint)
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (link.length > 0) {
        Text(link)
          .fontSize(C.fsKicker)
          .fontWeight(700)
          .fontColor(C.muted)
          .maxLines(1)
          // 只在左侧加内边距：文字右缘仍贴页边距，但点击区更宽、不难点
          .padding({ left: 14 })
          .onClick(() => {
            if (clickable) {
              action();
            }
          })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Bottom)
    .padding({ top: 20, left: C.pageH, right: C.pageH, bottom: 10 })
  }

  /** 热门榜：一张 list-card，行高 45，行间 1vp 半透明白线（末行不画） */
  @Builder
  hotCard() {
    Column() {
      Column() {
        ForEach(this.hotWords(), (w: string, index: number) => {
          Row({ space: 11 }) {
            Text(Fmt.pad2(index + 1))
              .fontSize(C.fsKicker)
              .fontWeight(800)
              .fontColor(index < 3 ? C.flame : C.faint)
              .width(20)
              .maxLines(1)

            Text(w)
              .fontSize(C.fsRowTitle)
              .fontWeight(600)
              .fontColor(C.paper)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            // 热度条：64×3 的轨道 + 按名次收窄的填充；用 Stack 让填充从左侧起步
            Stack({ alignContent: Alignment.Start }) {
              Row()
                .width(64)
                .height(3)
                .borderRadius(2)
                .backgroundColor('#2B2B32')
              Row()
                .width(this.heatWidth(index))
                .height(3)
                .borderRadius(2)
                .backgroundColor(index < 3 ? C.flame : '#615C54')
            }
            .width(64)
            .height(3)
          }
          .width('100%')
          .height(45)
          .border({
            width: { bottom: index === this.hotCount() - 1 ? 0 : 1 },
            color: { bottom: '#14FFFFFF' }
          })
          .accessibilityText('热门第 ' + (index + 1).toString() + ' 名 ' + w)
          .onClick(() => {
            this.submit(w);
          })
        }, (w: string) => w)
      }
      .width('100%')
      .padding({ top: 2, bottom: 2, left: 14, right: 14 })
      .backgroundColor(C.surface)
      .border({ width: 1, color: C.line })
      .borderRadius(C.radiusL)
    }
    .width('100%')
    .padding({ left: C.pageH, right: C.pageH })
  }

  /** 最近搜索：可换行胶囊，高 34，间距 8；空历史时整块不渲染（由调用处判断） */
  @Builder
  historyChips() {
    Column() {
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.history, (w: string) => {
          Row() {
            Text(w)
              .fontSize(12)
              .fontColor(C.muted)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .height(34)
          .padding({ left: 13, right: 13 })
          .backgroundColor(C.surface)
          .border({ width: 1, color: C.line })
          .borderRadius(C.pill)
          .margin({ right: 8, bottom: 8 })
          .onClick(() => {
            this.submit(w);
          })
        }, (w: string) => w)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: C.pageH, right: C.pageH })
  }

  /** 底部「按频道浏览」入口卡：主行 + 副行 + chevron，整卡可点 */
  @Builder
  discoverCard() {
    Column() {
      Row({ space: 12 }) {
        Column({ space: 3 }) {
          Text('按频道浏览')
            .fontSize(13.5)
            .fontWeight(700)
            .fontColor(C.paper)
            .maxLines(1)
          Text(SiteService.CATEGORIES.length.toString() + ' 个频道 · 按更新排序')
            .fontSize(C.fsKicker)
            .fontColor(C.faint)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        SymIcon({ glyph: $r('sys.symbol.chevron_right'), glyphSize: 18, glyphColor: C.muted, glyphWeight: 500 })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ top: 15, bottom: 15, left: 16, right: 16 })
      .backgroundColor(C.surface)
      .border({ width: 1, color: C.line })
      .borderRadius(C.radiusL)
      .accessibilityText('按频道浏览')
      .onClick(() => {
        this.onOpenChannels();
      })
    }
    .width('100%')
    .padding({ left: C.pageH, right: C.pageH })
    .margin({ top: 18 })
  }

  private suggestions(): string[] {
    const q: string = this.query.trim().toLowerCase();
    const out: string[] = [];
    const pool: string[] = this.hotWords().concat(this.history);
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
            color: { bottom: '#14FFFFFF' }
          })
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
      .padding({ top: 2, bottom: 2, left: 14, right: 14 })
      .backgroundColor(C.surface)
      .border({ width: 1, color: C.line })
      .borderRadius(C.radiusL)
    }
    .width('100%')
    .padding({ left: C.pageH, right: C.pageH })
  }

  /** 发现面板：热门榜 → 最近搜索 → 按频道浏览，整块可滚动 */
  @Builder
  discoverPanel() {
    Scroll() {
      Column() {
        // 「完整榜单」在设计里只是标签：没有落地页就不挂点击，避免假入口
        this.sectionHeadSm('热门搜索', 'TRENDING · 近 24 小时', '完整榜单', false, () => {})
        this.hotCard()

        // 无历史时不渲染「最近搜索」，避免出现一个空标题加一条空行
        if (this.history.length > 0) {
          this.sectionHeadSm('最近搜索', 'RECENT', '清空', true, () => {
            this.clearHistory();
          })
          this.historyChips()
        }

        this.discoverCard()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ bottom: 44 + Light.tabFloatClearance })
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
    .align(Alignment.TopStart)
  }
}
