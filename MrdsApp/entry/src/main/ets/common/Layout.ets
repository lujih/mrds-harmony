import { C } from './Theme';

/**
 * 响应式断点（按窗口/容器 vp 宽度，单位与 onAreaChange 返回的 width 一致）：
 * - compact（< 720vp）：手机、窄分屏，内容即视口宽度（页边距 20）；
 * - medium（720–1080vp）：竖屏平板、折叠展开，内容收在 800vp 居中；
 * - wide（≥ 1080vp）：横屏平板/大窗，内容放宽到 1040vp 居中，供横向头条卡、4 列频道等使用。
 *
 * 所有页面的左右留白都从 sidePad 派生，因此改这一处即可让全站（信息流、搜索、我的、设置、
 * 离线、诊断、关于、隐私、详情、列表）同步落在同一套内容宽里。
 */
export class Layout {
  /** 手机阅读宽（compact 档不再使用居中，仅保留旧常量供分区逻辑引用） */
  static readonly contentMaxWidth: number = 680;
  /** compact / medium 分界 */
  static readonly compactMax: number = 720;
  /** medium / wide 分界 */
  static readonly wideMin: number = 1080;
  /** medium 档内容宽（含 pageH 页边距） */
  static readonly mediumWidth: number = 800;
  /** wide 档内容宽（含 pageH 页边距） */
  static readonly wideWidth: number = 1040;
  /** 短视频流在平板上的居中竖列宽（≥ medium 生效） */
  static readonly shortVideoWidth: number = 600;
  /** 宽屏左侧导航栏宽度（HdsTabs 纵向页签默认 96vp，与官方默认对齐） */
  static readonly navRailWidth: number = 96;
  /** 阅读/设置类页面在平板上的最大行宽（含两侧页边距）：保持舒适行长，不随宽屏拉到 1040 */
  static readonly readWidth: number = 800;
  /** 宽屏横向头条卡高度（封面 6/11 宽 ≈ 545 × 340，约 16:10） */
  static readonly heroWideHeight: number = 340;

  /** 目标内容宽（含两侧 pageH），不超过视口宽度。 */
  static contentWidthFor(width: number): number {
    if (width <= 0) {
      return Layout.contentMaxWidth;
    }
    if (width < Layout.compactMax) {
      return width;
    }
    if (width < Layout.wideMin) {
      return Math.min(width, Layout.mediumWidth);
    }
    return Math.min(width, Layout.wideWidth);
  }

  /** 组件实际宽度 ≥720vp 时，返回额外左右留白；手机/窄分屏返回 0。 */
  static sidePad(width: number): number {
    if (width < Layout.compactMax) {
      return 0;
    }
    return Math.max(0, (width - Layout.contentWidthFor(width)) / 2);
  }

  /** 页边距 + 宽屏附加留白。 */
  static pagePad(width: number): number {
    return C.pageH + Layout.sidePad(width);
  }

  /**
   * 阅读型页面（详情、设置、离线、诊断、关于、隐私、收藏列表）的左右留白：
   * 手机 0；平板及以上按 readWidth（800vp）居中，宽屏下不再继续拉宽。
   */
  static readSidePad(width: number): number {
    if (width < Layout.compactMax) {
      return 0;
    }
    return Math.max(0, (width - Math.min(width, Layout.readWidth)) / 2);
  }

  /**
   * 头条封面高度：手机沿用 16:9 的 208vp；竖屏平板按内容内宽保持 16:9；
   * 横屏宽屏走横向头条卡，固定 340vp。
   */
  static heroHeight(width: number): number {
    if (width > 0 && Layout.isWide(width)) {
      return Layout.heroWideHeight;
    }
    if (width > 0 && Layout.isMedium(width)) {
      const inner: number = Math.max(0, Layout.contentWidthFor(width) - 2 * C.pageH);
      return Math.round(inner * 9 / 16);
    }
    return 208;
  }

  /** 介质断点：平板竖屏及以上（≥720vp） */
  static isMedium(width: number): boolean {
    return width >= Layout.compactMax;
  }

  /** 宽屏断点：横屏平板/大窗（≥1080vp），启用横向头条卡、4 列频道等宽屏形态 */
  static isWide(width: number): boolean {
    return width >= Layout.wideMin;
  }
}
