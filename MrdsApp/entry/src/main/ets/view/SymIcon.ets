import { C } from '../common/Theme';

/**
 * 系统符号图标（HarmonyOS Symbol）：用 SymbolGlyph 替代 PNG，
 * 颜色/字重/动效由系统符号渲染，不再需要多套位图。
 */
@Component
export struct SymIcon {
  @Prop glyph: Resource = $r('sys.symbol.heart');
  @Prop glyphSize: number = 18;
  @Prop glyphColor: string = C.paper;
  @Prop glyphWeight: number = 500;

  build() {
    SymbolGlyph(this.glyph)
      .fontSize(this.glyphSize)
      .fontColor([this.glyphColor])
      .fontWeight(this.glyphWeight)
  }
}
