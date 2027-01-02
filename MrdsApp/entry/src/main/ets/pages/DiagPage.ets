import { HdsNavDestination } from '@kit.UIDesignKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { C, Light, T } from '../common/Theme';
import { Layout } from '../common/Layout';
import { AmbientGlow, GlassPanel, RoundBackButton } from '../view/LightChrome';
import { SymIcon } from '../view/SymIcon';
import { Nav } from '../service/Nav';
import { Diag, DiagEvent } from '../service/Diag';

/**
 * 诊断信息页：概览计数、首内容耗时、可折叠性能样本与最近事件环形缓冲。
 * 数据只来自本机 Diag（无账号、无第三方上报）；复制摘要、清空均在本机完成，
 * 清空需要二次确认。
 */
@Component
export struct DiagPage {
  @StorageProp('topAvoid') topAvoid: number = 0;
  @State events: DiagEvent[] = [];
  @State summaryText: string = '';
  @State perfText: string = '';
  @State perfExpanded: boolean = false;
  @State sidePad: number = 0;

  private perfMarker: string = '性能样本（累计，清空诊断可重置）';

  aboutToAppear(): void {
    this.reload();
  }

  private reload(): void {
    const raw: string = Diag.summary();
    const idx: number = raw.indexOf(this.perfMarker);
    if (idx >= 0) {
      this.summaryText = raw.substring(0, idx).trim();
      this.perfText = raw.substring(idx + this.perfMarker.length).trim();
    } else {
      this.summaryText = raw;
      this.perfText = '';
    }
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
    let text: string = 'MrdsApp 诊断摘要\n' + this.summaryText + '\n';
    if (this.perfText.length > 0) {
      text += '\n' + this.perfMarker + '\n' + this.perfText + '\n';
    }
    text += '\n最近事件：\n';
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

  /** 清空诊断是先不可恢复操作，必须明确确认。 */
  private async confirmClear(): Promise<void> {
    try {
      const res = await this.getUIContext().getPromptAction().showDialog({
        title: '清空诊断信息',
        message: '将清除本机累计的失败计数、启动耗时、性能样本与最近事件，不可恢复。',
        buttons: [
          { text: '取消', color: C.muted },
          { text: '清空', color: C.flame }
        ]
      });
      if (res.index !== 1) {
        return;
      }
    } catch (e) {
      return;
    }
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
      line += ' ' + ev.durationMs.toString() + ' ms';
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
        .fontSize(C.fsBodySm)
        .fontWeight(700)
        .fontColor(ev.ok ? C.muted : Light.warnInk)
        .maxLines(1)
      Text(this.eventText(ev))
        .fontSize(C.fsSub)
        .fontColor(C.muted)
        .maxLines(4)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .lineHeight(20)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .border({ width: { top: 1 }, color: { top: Light.hairline } })
  }

  @Builder
  actionButton(label: string, danger: boolean, onTap: () => void) {
    Text(label)
      .fontSize(C.fsSub)
      .fontWeight(700)
      .fontColor(danger ? Light.warnInk : C.paper)
      .constraintSize({ minHeight: 48 })
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })
      .textAlign(TextAlign.Center)
      .backgroundColor(Light.glass)
      .border({ width: 1, color: Light.glassLineStrong })
      .borderRadius(C.pill)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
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
          .padding({ left: 16 + this.sidePad, right: C.pageH + this.sidePad, top: this.topInset() })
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
                .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: 18, bottom: 10 })
              Column() {
                GlassPanel({ radius: 24 }) {
                  Text(this.summaryText)
                    .fontSize(C.fsSub)
                    .fontColor(C.paperSoft)
                    .lineHeight(24)
                    .width('100%')
                    .padding(16)
                }

                if (this.perfText.length > 0) {
                  Row({ space: 8 }) {
                    Text('性能样本（累计）')
                      .fontSize(C.fsBodySm)
                      .fontWeight(700)
                      .fontColor(C.paper)
                      .layoutWeight(1)
                      .maxLines(1)
                    Text(this.perfExpanded ? '收起' : '展开')
                      .fontSize(C.fsSub)
                      .fontColor(C.muted)
                      .maxLines(1)
                    SymIcon({
                      glyph: this.perfExpanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'),
                      glyphSize: 16,
                      glyphColor: C.muted,
                      glyphWeight: 500
                    })
                  }
                  .width('100%')
                  .constraintSize({ minHeight: 48 })
                  .padding({ left: 16, right: 16, top: 12, bottom: 12 })
                  .backgroundColor(C.surface)
                  .border({ width: 1, color: C.line })
                  .borderRadius(C.radiusM)
                  .margin({ top: 8 })
                  .accessibilityRole(AccessibilityRoleType.BUTTON)
                  .accessibilityText((this.perfExpanded ? '收起' : '展开') + '性能样本')
                  .onClick(() => {
                    this.perfExpanded = !this.perfExpanded;
                  })

                  if (this.perfExpanded) {
                    Column() {
                      GlassPanel({ radius: 24 }) {
                        Text(this.perfText)
                          .fontSize(C.fsSub)
                          .fontColor(C.muted)
                          .lineHeight(24)
                          .width('100%')
                          .padding(16)
                      }
                    }
                    .width('100%')
                    .margin({ top: 8 })
                  }
                }
              }
              .width('100%')
              .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })

              Row({ space: 10 }) {
                this.actionButton('复制诊断信息', false, () => {
                  this.copySummary();
                })
                this.actionButton('清空诊断', true, () => {
                  this.confirmClear();
                })
              }
              .width('100%')
              .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: 14 })

              Text('最近事件 · ' + this.events.length.toString() + ' 条')
                .fontSize(C.fsLead)
                .fontWeight(700)
                .fontColor(C.paper)
                .width('100%')
                .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: 24, bottom: 10 })

              if (this.events.length === 0) {
                Text('暂无事件。网络请求、解析、播放与评论失败会自动记录在这里，最多保留最近 200 条。')
                  .fontSize(C.fsSub)
                  .fontColor(C.muted)
                  .lineHeight(22)
                  .width('100%')
                  .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, bottom: 20 })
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
                .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, bottom: 32 })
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
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const width: number = Number(newArea.width);
        if (width > 0) {
          this.sidePad = Layout.readSidePad(width);
        }
      })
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
