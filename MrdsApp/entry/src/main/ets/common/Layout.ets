import { C } from './Theme';

/**
 * 响应式断点：
 * - 档位由**窗口**宽度决定（Index 根列 onAreaChange → AppStorage wideLayout / windowWidthVp）：
 *   compact < 720vp（手机、窄分屏）；medium 720–1079vp（竖屏平板、折叠展开）；
 *   wide ≥ 1080vp（横屏平板/大窗：主导航切换为 96vp 左侧栏，浏览类内容放宽到 1040vp）。
 * - 各页面/组件拿到的宽度是「扣除侧栏后的内容区宽度」，因此**不能**再用内容区宽度判断 wide：
 *   1080–1175vp 窗口会出现侧栏已出现而内容区 <1080vp 的混合态。
 *   浏览类页面统一用 `browseWidth(width, wideMode)` / `browseSidePad(width, wideMode)` /
 *   `heroHeightFor(width, wideMode)`，其中 wideMode 来自窗口级 `wideLayout`；
 *   width 只用于把内容居中。
 * - 阅读/设置类页面（详情、设置、离线、诊断、关于、隐私、列表）始终按 800vp 行宽居中。
 */
export class Layout {
  /** 旧版手机阅读宽：仅为兼容既有引用保留（compact 不再居中裁剪） */
  static readonly contentMaxWidth: number = 680;
  /** compact / medium 分界 */
  static readonly compactMax: number = 720;
  /** medium / wide 分界（按窗口宽度） */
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
  /** 侧栏模式下滚动末尾的底部净空（无底部悬浮栏，只留呼吸间距） */
  static readonly railBottomClearance: number = 24;

  /** 居中留白通用公式：容器宽 width 内把内容封顶到 maxWidth 后两侧平分剩余空间。 */
  static centeredPad(width: number, maxWidth: number): number {
    if (width <= 0) {
      return 0;
    }
    return Math.max(0, (width - Math.min(width, maxWidth)) / 2);
  }

  /**
   * 浏览类内容宽（含两侧 pageH）：wideMode 由窗口宽度决定；页面 width 是扣除侧栏后的内容区宽度。
   * - wide：min(width, 1040)（1080–1175vp 窗口下内容区 984–1079vp，直接铺满内容区，不再退回 800）；
   * - 非 wide 且 width ≥ 720：min(width, 800)；
   * - 其余：width。
   */
  static browseWidth(width: number, wideMode: boolean): number {
    if (width <= 0) {
      return wideMode ? Layout.wideWidth : Layout.mediumWidth;
    }
    if (wideMode) {
      return Math.min(width, Layout.wideWidth);
    }
    if (width < Layout.compactMax) {
      return width;
    }
    return Math.min(width, Layout.mediumWidth);
  }

  /** 浏览类页面左右留白 = (内容区宽度 − 浏览类内容宽) / 2。 */
  static browseSidePad(width: number, wideMode: boolean): number {
    if (width <= 0) {
      return 0;
    }
    return Math.max(0, (width - Layout.browseWidth(width, wideMode)) / 2);
  }

  /** 旧接口：按容器宽度自判 wide（只适用于整窗页面或非侧栏场景）。 */
  static contentWidthFor(width: number): number {
    return Layout.browseWidth(width, Layout.isWide(width));
  }

  /** 旧接口：按容器宽度自判 wide；侧栏内的浏览类页面请改用 browseSidePad(width, wideMode)。 */
  static sidePad(width: number): number {
    return Layout.browseSidePad(width, Layout.isWide(width));
  }

  /** 页边距 + 宽屏附加留白（旧接口）。 */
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
    return Layout.centeredPad(width, Layout.readWidth);
  }

  /**
   * 头条封面高度（窗口级 wideMode 口径）：
   * wide → 横向头条卡固定 340vp；竖屏平板（非 wide 且 width ≥ 720）按内容内宽保持 16:9；
   * 手机沿用 16:9 的 208vp。1080–1175vp 窗口（wideMode=true、内容区 984–1079vp）同样走 340vp。
   */
  static heroHeightFor(width: number, wideMode: boolean): number {
    if (wideMode) {
      return Layout.heroWideHeight;
    }
    if (width >= Layout.compactMax) {
      const inner: number = Math.max(0, Layout.browseWidth(width, false) - 2 * C.pageH);
      return Math.round(inner * 9 / 16);
    }
    return 208;
  }

  /** 旧接口：按容器宽度自判 wide；侧栏内浏览类页面请改用 heroHeightFor(width, wideMode)。 */
  static heroHeight(width: number): number {
    return Layout.heroHeightFor(width, width > 0 && Layout.isWide(width));
  }

  /** 介质断点：平板竖屏及以上（≥720vp） */
  static isMedium(width: number): boolean {
    return width >= Layout.compactMax;
  }

  /** 窗口级宽屏断点：横屏平板/大窗（≥1080vp） */
  static isWide(width: number): boolean {
    return width >= Layout.wideMin;
  }
}
