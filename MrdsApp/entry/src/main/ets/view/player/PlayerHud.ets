import { C } from '../../common/Theme';
import { SymIcon } from '../SymIcon';
import { clampNumber } from '../../player/PlayerOptions';

/**
 * 轻量手势 HUD：音量、亮度、滑动 seek、双击快退/快进、长按临时倍速。
 * 单行紧凑胶囊，只展示关键图标/数值，不遮挡大片画面，不参与命中测试。
 */
@Component
export struct PlayerHud {
  /** volume | brightness | seek | forward | backward | speed */
  @Prop kind: string = 'volume';
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop percent: number = 0;

  @Builder
  iconBlock() {
    if (this.kind === 'volume') {
      SymIcon({
        glyph: this.percent <= 0.5 ? $r('sys.symbol.speaker_slash_fill') : $r('sys.symbol.speaker_wave_2_fill'),
        glyphSize: 18,
        glyphColor: C.paper,
        glyphWeight: 600
      })
    } else if (this.kind === 'brightness') {
      SymIcon({ glyph: $r('sys.symbol.sun_max_fill'), glyphSize: 18, glyphColor: C.paper, glyphWeight: 600 })
    } else if (this.kind === 'forward') {
      SymIcon({ glyph: $r('sys.symbol.goforward_10'), glyphSize: 18, glyphColor: C.flameSoft, glyphWeight: 600 })
    } else if (this.kind === 'backward') {
      SymIcon({ glyph: $r('sys.symbol.gobackward_10'), glyphSize: 18, glyphColor: C.flameSoft, glyphWeight: 600 })
    } else {
      SymIcon({ glyph: $r('sys.symbol.timer'), glyphSize: 17, glyphColor: C.paperSoft, glyphWeight: 600 })
    }
  }

  build() {
    Row({ space: 7 }) {
      this.iconBlock()
      if (this.kind === 'volume' || this.kind === 'brightness') {
        Text(this.subtitle.length > 0 ? this.subtitle : (this.kind === 'volume' ? '音量' : '亮度'))
          .fontSize(C.fsSub)
          .fontWeight(500)
          .fontColor(C.paperSoft)
        Text(Math.round(clampNumber(this.percent, 0, 100)).toString() + '%')
          .fontSize(C.fsSub)
          .fontWeight(700)
          .fontColor(C.paper)
          .fontFeature('"tnum" 1')
      } else {
        Text(this.title)
          .fontSize(this.kind === 'seek' ? C.fsBody : C.fsSub)
          .fontWeight(this.kind === 'seek' ? 700 : 600)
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
    .padding({ left: 13, right: 13, top: 8, bottom: 8 })
    .borderRadius(C.pill)
    .backgroundColor(0xD916161A)
    .border({ width: 1, color: 0x24FFFFFF })
    .shadow({ radius: 14, color: 0x4D000000, offsetX: 0, offsetY: 4 })
    .hitTestBehavior(HitTestMode.None)
  }
}
