import { HdsNavDestination } from '@kit.UIDesignKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { C, Light, T } from '../common/Theme';
import { AmbientGlow, GlassPanel, RoundBackButton } from '../view/LightChrome';
import { Nav } from '../service/Nav';
import { Diag, DiagEvent } from '../service/Diag';

/**
 * 诊断信息页：概览计数、首内容耗时与最近事件环形缓冲。
 * 数据只来自本机 Diag（无账号、无第三方上报）；支持复制摘要与清空。
 */
@Component
export struct DiagPage {
  @StorageProp('topAvoid') topAvoid: number = 0;
  @State events: DiagEvent[] = [];
  @State summaryText: string = '';

  aboutToAppear(): void {
    this.reload();
  }

  private reload(): void {
    this.summaryText = Diag.summary();
    this.events = Diag.eventList().reverse();
  }

  private topInset(): number {
    return this.getUIContext().px2vp(this.topAvoid);
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 1600 });
    } catch (e) {
    }
  }

  private copySummary(): void {
    let text: string = 'MrdsApp 诊断摘要\n' + this.summaryText + '\n\n最近事件：\n';
    for (let i = 0; i < this.events.length && i < 40; i++) {
      text += this.eventText(this.events[i]) + '\n';
    }
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    pasteboard.getSystemPasteboard().setData(data).then(() => {
      this.toast('诊断信息已复制');
    }).catch(() => {
      this.toast('复制失败');
    });
  }

  private async clearAll(): Promise<void> {
    await Diag.clearAll();
    this.reload();
    this.toast('本机诊断信息已清空');
  }

  private pad(value: number): string {
    return value < 10 ? '0' + value.toString() : value.toString();
  }

  private eventText(ev: DiagEvent): string {
    const d: Date = new Date(ev.ts);
    const time: string = this.pad(d.getHours()) + ':' + this.pad(d.getMinutes()) + ':' + this.pad(d.getSeconds());
    let line: string = time + ' ' + ev.kind + '/' + ev.stage + ' ' + (ev.ok ? 'OK' : 'FAIL');
    if (ev.durationMs > 0) {
      line += ' ' + ev.durationMs.toString() + 'ms';
    }
    if (ev.code !== 0) {
      line += ' code=' + ev.code.toString();
    }
    if (ev.host.length > 0) {
      line += ' host=' + ev.host;
    }
    if (ev.attempt > 0) {
      line += ' attempt=' + ev.attempt.toString();
    }
    if (ev.detail.length > 0) {
      line += ' · ' + ev.detail;
    }
    return line;
  }

  @Builder
  eventRow(ev: DiagEvent) {
    Column({ space: 4 }) {
      Text(ev.kind + ' / ' + ev.stage + '  ' + (ev.ok ? 'OK' : 'FAIL'))
        .fontSize(C.fsSub)
        .fontWeight(700)
        .fontColor(ev.ok ? C.muted : Light.warnInk)
        .maxLines(1)
        .maxFontScale(1.2)
      Text(this.eventText(ev))
        .fontSize(C.fsMicro)
        .fontColor(C.muted)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .maxFontScale(1.2)
        .lineHeight(18)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .border({ width: { top: 1 }, color: { top: Light.hairline } })
  }

  @Builder
  actionButton(label: string, danger: boolean, onTap: () => void) {
    Text(label)
      .fontSize(C.fsSub)
      .fontWeight(700)
      .fontColor(danger ? Light.warnInk : C.paper)
      .height(40)
      .padding({ left: 16, right: 16 })
      .textAlign(TextAlign.Center)
      .backgroundColor(Light.glass)
      .border({ width: 1, color: Light.glassLine })
      .borderRadius(C.pill)
      .accessibilityText(label)
      .onClick(() => {
        onTap();
      })
  }

  build() {
    HdsNavDestination() {
      Stack() {
        AmbientGlow()
        Column() {
          Row({ space: 12 }) {
            RoundBackButton({
              onTap: () => {
                Nav.pop();
              }
            })
            Text('诊断信息')
              .fontSize(C.fsHero)
              .fontWeight(800)
              .letterSpacing(T.trackTitle)
              .fontColor(C.paper)
              .maxLines(1)
              .layoutWeight(1)
            Text('仅本机')
              .fontSize(C.fsSub)
              .fontWeight(700)
              .fontColor(C.muted)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .backgroundColor(Light.glass)
              .border({ width: 1, color: Light.glassLine })
              .borderRadius(C.pill)
          }
          .width('100%')
          .height(60 + this.topInset())
          .padding({ left: 16, right: C.pageH, top: this.topInset() })
          .backgroundColor(Light.glassStrong)
          .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
          .border({ width: { bottom: 1 }, color: { bottom: Light.glassLine } })

          Scroll() {
            Column() {
              Text('概览')
                .fontSize(C.fsLead)
                .fontWeight(700)
                .fontColor(C.paper)
                .width('100%')
                .padding({ left: C.pageH, right: C.pageH, top: 18, bottom: 10 })
              Column() {
                GlassPanel({ radius: 24 }) {
                  Text(this.summaryText)
                    .fontSize(C.fsSub)
                    .fontColor(C.muted)
                    .lineHeight(22)
                    .width('100%')
                    .padding(16)
                }
              }
              .width('100%')
              .padding({ left: C.pageH, right: C.pageH })

              Row({ space: 10 }) {
                this.actionButton('复制诊断信息', false, () => {
                  this.copySummary();
                })
                this.actionButton('清空诊断', true, () => {
                  this.clearAll();
                })
              }
              .width('100%')
              .padding({ left: C.pageH, right: C.pageH, top: 14 })

              Text('最近事件 · ' + this.events.length.toString() + ' 条')
                .fontSize(C.fsLead)
                .fontWeight(700)
                .fontColor(C.paper)
                .width('100%')
                .padding({ left: C.pageH, right: C.pageH, top: 24, bottom: 10 })

              if (this.events.length === 0) {
                Text('暂无事件。网络请求、解析、播放与评论失败会自动记录在这里，最多保留最近 200 条。')
                  .fontSize(C.fsSub)
                  .fontColor(C.muted)
                  .lineHeight(20)
                  .width('100%')
                  .padding({ left: C.pageH, right: C.pageH, bottom: 20 })
              } else {
                Column() {
                  GlassPanel({ radius: 24 }) {
                    Column() {
                      ForEach(this.events, (ev: DiagEvent, index: number) => {
                        this.eventRow(ev)
                      }, (ev: DiagEvent, index: number) => ev.ts.toString() + ':' + index.toString())
                    }
                    .width('100%')
                  }
                }
                .width('100%')
                .padding({ left: C.pageH, right: C.pageH, bottom: 32 })
              }
            }
            .width('100%')
            .padding({ bottom: 24 })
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
    }
    .hideTitleBar(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
  }
}

/** routerMap 入口 */
@Builder
export function DiagBuilder(name: string, param: Object) {
  DiagPage()
}
