import { C } from './Theme';

/** 宽屏阅读宽约束：与 FeedList 现有 680vp 规则保持一致，供其它页面/页头复用。 */
export class Layout {
  static readonly contentMaxWidth: number = 680;

  /** 组件实际宽度 ≥720vp 时，返回额外左右留白；手机/窄分屏返回 0。 */
  static sidePad(width: number): number {
    if (width < 720) {
      return 0;
    }
    return Math.max(0, (width - Layout.contentMaxWidth) / 2);
  }

  /** 页边距 + 宽屏附加留白。 */
  static pagePad(width: number): number {
    return C.pageH + Layout.sidePad(width);
  }
}
