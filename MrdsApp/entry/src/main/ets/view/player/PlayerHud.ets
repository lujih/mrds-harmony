import { C } from '../../common/Theme';
import { SymIcon } from '../SymIcon';
import { clampNumber } from '../../player/PlayerOptions';

/**
 * 手势/轻提示 HUD：音量、亮度、滑动 seek、双击快退/快进。
 * 纯展示、不参与命中测试，居中悬浮在画面上。
 */
@Component
export struct PlayerHud {
  /** volume | brightness | seek | forward | backward */
  @Prop kind: string = 'volume';
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop percent: number = 0;

  private barWidth(): string {
    return clampNumber(this.percent, 0, 100).toString() + '%';
  }

  @Builder
  iconBlock() {
    if (this.kind === 'volume') {
      SymIcon({
        glyph: this.percent <= 0.5 ? $r('sys.symbol.speaker_slash_fill') : $r('sys.symbol.speaker_wave_2_fill'),
        glyphSize: 26,
        glyphColor: C.paper,
        glyphWeight: 600
      })
    } else if (this.kind === 'brightness') {
      SymIcon({ glyph: $r('sys.symbol.sun_max_fill'), glyphSize: 26, glyphColor: C.paper, glyphWeight: 600 })
    } else if (this.kind === 'forward') {
      SymIcon({ glyph: $r('sys.symbol.goforward_10'), glyphSize: 30, glyphColor: C.paper, glyphWeight: 600 })
    } else if (this.kind === 'backward') {
      SymIcon({ glyph: $r('sys.symbol.gobackward_10'), glyphSize: 30, glyphColor: C.paper, glyphWeight: 600 })
    } else {
      SymIcon({ glyph: $r('sys.symbol.timer'), glyphSize: 26, glyphColor: C.paper, glyphWeight: 600 })
    }
  }

  build() {
    Column({ space: 6 }) {
      this.iconBlock()
      if (this.kind === 'volume' || this.kind === 'brightness') {
        Text(this.subtitle.length > 0 ? this.subtitle : (this.kind === 'volume' ? '音量' : '亮度'))
          .fontSize(C.fsSub)
          .fontWeight(500)
          .fontColor(C.muted)
        Text(Math.round(clampNumber(this.percent, 0, 100)).toString() + '%')
          .fontSize(C.fsLg)
          .fontWeight(700)
          .fontColor(C.paper)
          .fontFeature('"tnum" 1')
        Row() {
          Row()
            .width(this.barWidth())
            .height(4)
            .backgroundColor(C.flame)
            .borderRadius(C.pill)
        }
        .width(116)
        .height(4)
        .backgroundColor(0x33FFFFFF)
        .borderRadius(C.pill)
        .margin({ top: 2 })
      } else {
        Text(this.title)
          .fontSize(C.fsLg)
          .fontWeight(700)
          .fontColor(C.paper)
          .fontFeature('"tnum" 1')
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(C.fsSub)
            .fontWeight(500)
            .fontColor(C.muted)
            .fontFeature('"tnum" 1')
        }
      }
    }
    .constraintSize({ minWidth: 136 })
    .padding({ left: 18, right: 18, top: 14, bottom: 14 })
    .borderRadius(C.radiusXL)
    .backgroundColor(0xD916161A)
    .border({ width: 1, color: 0x26FFFFFF })
    .shadow({ radius: 24, color: 0x66000000, offsetX: 0, offsetY: 8 })
    .alignItems(HorizontalAlign.Center)
    .hitTestBehavior(HitTestMode.None)
  }
}
