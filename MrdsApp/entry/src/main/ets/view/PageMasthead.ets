import { C, T } from '../common/Theme';

/**
 * 统一刊头（ARENA v5）：四个主页面共用同一套排版。
 *
 * 结构固定为：
 *   1. 刊头 30/800 字距 -1.2（每日大赛 / 频道 / 搜索 / 我的）
 *   2. kicker 行：朱砂英文标记 · 灰色补充说明（10/700，全大写语义，单行省略）
 *   3. 可选 @BuilderParam：页面专属的第三行（频道胶囊等）
 *
 * 刊头只负责标题区，右侧动作（搜索键等）由页面放进同一个 Row；
 * 上下留白收在组件里，页面只补左右页边距，避免四页各写一套。
 */
@Component
export struct PageMasthead {
  @Prop title: string = '';
  @Prop en: string = '';
  @Prop sub: string = '';
  /** 横屏平板宽屏：刊头放大到 38，跟随 1040vp 内容宽 */
  @Prop wide: boolean = false;
  /** 状态栏避让：沉浸式出血后刊头自己补状态栏高度（EntryAbility 下发 px） */
  @StorageProp('topAvoid') topAvoid: number = 0;

  private topInset(): number {
    return this.getUIContext().px2vp(this.topAvoid);
  }

  @Builder
  noKicker() {
  }

  /** 可选：kicker 下方的页面专属行 */
  @BuilderParam kicker: () => void = this.noKicker;

  build() {
    Column({ space: 6 }) {
      Text(this.title)
        .fontSize(this.wide ? C.fsMastheadWide : C.fsMasthead)
        .fontWeight(FontWeight.Bold)
        .letterSpacing(this.wide ? T.mastheadTrackWide : T.mastheadTrack)
        .fontColor(C.paper)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      if (this.en.length > 0 || this.sub.length > 0) {
        Row({ space: 6 }) {
          if (this.en.length > 0) {
            Text(this.en.toUpperCase())
              .fontSize(C.fsKicker)
              .fontWeight(FontWeight.Bold)
              .letterSpacing(T.trackKicker)
              .fontColor(C.flame)
              .maxLines(1)
          }
          if (this.en.length > 0 && this.sub.length > 0) {
            Text('·')
              .fontSize(C.fsKicker)
              .fontColor(C.faint)
          }
          if (this.sub.length > 0) {
            Text(this.sub)
              .fontSize(C.fsKicker)
              .fontWeight(FontWeight.Bold)
              .letterSpacing(T.trackMeta)
              .fontColor(C.faint)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
        }
        .width('100%')
      }

      this.kicker()
    }
    .width('100%')
    .padding({ top: 10 + this.topInset(), bottom: 2 })
    .alignItems(HorizontalAlign.Start)
  }
}
