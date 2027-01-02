/**
 * 每日大赛 HarmonyOS 客户端 · 设计令牌 v5（ARENA / NIGHT EDITION）
 *
 * 设计来源：每日大赛鸿蒙 UI 设计（index.html / 7 屏，412×915）。
 * - 近黑底色三层：ground #0A0A0C / surface #141418 / raised #1C1C21，靠面色分层
 * - 暖白文字 paper #F4F0E8，两档次级 muted / faint
 * - 唯一强调色朱砂橙 flame #F4502F，一屏不超过两处
 * - 卡片 16 / 浮层 22–24 / 胶囊 999；8vp 栅格，页边距 20，分组间距 24，列表行高 54–64
 * - 字阶：大标题 30 / 区块 17–21 / 正文 16 / 次要 13–15 / 最小功能文字 12
 *   功能文字不设 maxFontScale 上限，跟随系统字号完整放大；仅纯装饰字可例外。
 *
 * 旧字段名（bg / ink2 / ink3 / dim / rule / ember …）全部保留并映射到 v5 值，
 * 未改造页面也会落到新视觉上，不再出现 v4 的系统蓝。
 */
export class C {
  // ---- 色板（设计令牌原值）----
  /** 页面底 */
  static readonly ground: string = '#0A0A0C';
  /** 卡片 / 面 */
  static readonly surface: string = '#141418';
  /** 抬起面：输入框、圆形辅助按钮、图标底 */
  static readonly raised: string = '#1C1C21';
  /** 1px 装饰/分隔描边（不用于需要被识别的交互边界） */
  static readonly line: string = '#2A2A30';
  /** 交互边界：在 ground / surface / raised 上均 ≥3:1，用于输入框、可选控件 */
  static readonly lineStrong: string = '#6B6B76';
  /** 主文字（暖白） */
  static readonly paper: string = '#F4F0E8';
  /** 正文次级暖白 */
  static readonly paperSoft: string = '#E7E3DA';
  /** 次级文字 */
  static readonly muted: string = '#A8A196';
  /** 三级 / 占位 / kicker：在所有承载面上 ≥4.5:1（#958E84） */
  static readonly faint: string = '#958E84';
  /** 强调色：朱砂橙 */
  static readonly flame: string = '#F4502F';
  /** 强调色浅档（浅字、描边） */
  static readonly flameSoft: string = '#FF8A6E';
  /** 朱砂实心上的墨色文字 */
  static readonly onFlame: string = '#160B08';
  /** 牌面高光（封面底部大号序号） */
  static readonly ghost: string = '#1F1F24';
  static readonly ok: string = '#57B98A';
  static readonly warn: string = '#E0A23F';
  /** 危险动作：与强调色同源，只做文字层级 */
  static readonly danger: string = '#F4502F';

  // ---- 兼容别名（旧页面仍在使用，值已对齐 v5）----
  static readonly bg: string = '#0A0A0C';
  static readonly ink2: string = '#141418';
  static readonly ink3: string = '#1C1C21';
  static readonly text: string = '#F4F0E8';
  static readonly textSub: string = '#A8A196';
  static readonly textDim: string = '#958E84';
  static readonly ember: string = '#F4502F';
  static readonly emberDim: string = '#C13218';
  static readonly accent: string = '#F4502F';
  static readonly accentSoft: string = '#FF8A6E';
  static readonly accentDeep: string = '#C13218';
  static readonly surfaceHigh: string = '#1C1C21';
  static readonly rule: string = '#2A2A30';
  static readonly ruleSoft: string = '#232328';
  static readonly dim: string = '#958E84';
  static readonly success: string = '#57B98A';

  // ---- 尺寸（vp）----
  /** 页边距 */
  static readonly pageH: number = 20;
  /** 分组间距 */
  static readonly groupGap: number = 24;
  /** 列表行高（设置行 / 分组行） */
  static readonly rowH: number = 54;
  static readonly rowHTall: number = 64;
  /** 底部页签栏高度 */
  static readonly tabBarH: number = 56;

  // ---- 圆角（vp）----
  static readonly radiusS: number = 10;
  static readonly radiusM: number = 12;
  static readonly radiusL: number = 16;
  /** 浮层 / 大圆角 */
  static readonly radiusXL: number = 22;
  static readonly radiusSheet: number = 22;
  /** 胶囊 */
  static readonly pill: number = 999;

  // ---- 间距（8vp 栅格 + 4vp 半步）----
  static readonly sp1: number = 4;
  static readonly sp2: number = 8;
  static readonly sp3: number = 12;
  static readonly sp4: number = 16;
  static readonly sp5: number = 20;
  static readonly sp6: number = 24;
  static readonly sp8: number = 32;
  static readonly sp10: number = 40;

  // ---- 动效（ms）：按压 120 / 退场 140 / 进场 200 / 翻页 300 ----
  static readonly durPress: number = 120;
  static readonly durExit: number = 140;
  static readonly durEnter: number = 200;
  static readonly durPage: number = 300;
  static readonly durFast: number = 140;
  static readonly durBase: number = 200;
  static readonly durSlow: number = 300;

  // ---- 字号 / 行高 ----
  /** 刊头（页面主标题）29–30 / 800 */
  static readonly fsMasthead: number = 30;
  /** 平板宽屏刊头 38 / 800（横屏平板 1040vp 内容宽时放大刊头，建立刊物感） */
  static readonly fsMastheadWide: number = 38;
  /** 头条 / 详情标题 21 / 700 */
  static readonly fsHero: number = 21;
  /** 平板宽屏横向头条标题 26 / 700 */
  static readonly fsHeroWide: number = 26;
  /** 应用身份卡等展示型大标题 24 */
  static readonly fsDisplay: number = 24;
  /** 大号强调（浮层标题、线路地址） */
  static readonly fsLg: number = 20;
  /** 分节标题 17 / 800 */
  static readonly fsTitle: number = 17;
  /** 正文 16 */
  static readonly fsBody: number = 16;
  /** 正文次级 */
  static readonly fsBodySm: number = 15;
  /** 辅助文字 / 按钮 14 */
  static readonly fsSub: number = 14;
  /** 行卡标题 15 */
  static readonly fsRowTitle: number = 15;
  /** kicker / 元信息 12（最小功能文字） */
  static readonly fsKicker: number = 12;
  /** 最小功能文字 12；不再用于长正文 */
  static readonly fsMicro: number = 12;
  /** 说明/副标 13 */
  static readonly fsCaption: number = 13;
  /** 导语 */
  static readonly fsLead: number = 18;
  /** 统计大数字 */
  static readonly fsStat: number = 23;
  /** 平板宽屏事实数字 28 / 700 */
  static readonly fsStatWide: number = 28;
  /** 封面幽灵序号（纯装饰） */
  static readonly fsGhost: number = 58;

  // ---- 图标尺寸 / 字重 ----
  static readonly iconS: number = 13;
  static readonly iconM: number = 18;
  static readonly iconL: number = 24;
  static readonly iconWeight: number = 500;
}

/** 排版常量：字距（vp）与行高 */
export class T {
  /** 刊头字距：30 × -0.045 */
  static readonly mastheadTrack: number = -1.2;
  /** 宽屏刊头字距：38 × -0.045 */
  static readonly mastheadTrackWide: number = -1.7;
  /** kicker 字距：10 × 0.13 */
  static readonly trackKicker: number = 1.3;
  /** mast-meta 字距：10 × 0.12 */
  static readonly trackMeta: number = 1.1;
  /** 标题收紧：21 × -0.03 */
  static readonly trackTitle: number = -0.6;
  /** 标题行高 */
  static readonly titleLine: number = 24;
  /** 行卡标题行高（14–15sp 两行标题） */
  static readonly rowTitleLine: number = 22;
  /** 详情页图下主标题行高（fsDisplay 24 / 800，行高 32） */
  static readonly displayLine: number = 32;
  /** 头条标题行高：21 × 1.36 */
  static readonly heroLine: number = 29;
  /** 宽屏头条标题行高：26 × 1.36 */
  static readonly heroLineWide: number = 36;
  /** 正文行高：15 × 1.72 */
  static readonly bodyLine: number = 26;
}

/**
 * 沉浸光感令牌（鸿蒙7 光感设计语言，v6 追加，不改任何旧令牌值）：
 * - 环境层：朱砂/琥珀两团模糊色晕染页面顶部，取自品牌色 flame，本页系唯一暖色来源
 * - 材质层：半透明面 + 系统背景模糊（backgroundBlurStyle）+ 白 17% 描边 + 顶部 24% 高光边
 * - 按压层：行内白 10% 覆膜，只在触摸瞬间出现
 * 颜色均为 #AARRGGBB；面色与 C.surface/raised 同色相，仅alpha不同。
 */
export class Light {
  /** 环境光晕：朱砂 14%（顶部右，低不透明度避免可见圆盘边界） */
  static readonly glowFlame: string = '#24F4502F';
  /** 环境光晕：琥珀 6%（顶部左辅光，与朱砂同色系） */
  static readonly glowAmber: string = '#10E0A23F';
  /** 玻璃卡面：surface 72% */
  static readonly glass: string = '#B8141418';
  /** 玻璃强面：raised 82%，顶栏/吸顶头用 */
  static readonly glassStrong: string = '#D11C1C21';
  /** 玻璃内输入面：raised 88% */
  static readonly glassInput: string = '#E01C1C21';
  /** 玻璃描边：白 17% */
  static readonly glassLine: string = '#2BFFFFFF';
  /** 短视频流沉浸播放面底色：纯黑 */
  static readonly videoGround: string = '#000000';
  /** 短视频流悬浮玻璃底：surface 40% */
  static readonly videoGlass: string = '#6616161A';
  /** 短视频流悬浮玻璃描边：白 18% */
  static readonly videoGlassLine: string = '#2EFFFFFF';
  /** 短视频流进度轨道：白 30% */
  static readonly videoProgressTrack: string = '#4DFFFFFF';
  /** 视频画面上的文字底衬：黑 70%（叠在任意亮度的视频帧上仍保证白字可读） */
  static readonly videoTextScrim: string = '#B3000000';
  /** 视频画面文字投影色：90% 黑（高亮视频帧上仍可读；radius/offset 由调用方按场景给） */
  static readonly videoTextShadowColor: string = '#E6000000';
  /** 全局环境光下半屏渐隐：起点透明（与 C.ground #0A0A0C 同色相，alpha 0） */
  static readonly glowFadeClear: string = '#000A0A0C';
  /** 全局环境光下半屏渐隐：收干到 C.ground #0A0A0C（alpha 100%） */
  static readonly glowFadeOpaque: string = '#FF0A0A0C';
  /** 交互边界的玻璃描边：白 35%，在玻璃面上 ≥3:1（仅用于按钮/输入边界） */
  static readonly glassLineStrong: string = '#59FFFFFF';
  /** 高光边：白 26%，只压卡片上沿，模拟光源在上 */
  static readonly specLine: string = '#42FFFFFF';
  /** 行分割细线：白 8% */
  static readonly hairline: string = '#14FFFFFF';
  /** 按压覆膜：白 10% */
  static readonly pressed: string = '#1AFFFFFF';
  /** 状态 pill 底：ok 绿深色 tint */
  static readonly okTintBg: string = '#1C3328';
  static readonly okTintInk: string = '#7BC9A3';
  /** 当前状态 pill：flame 深色 tint */
  static readonly flameTintBg: string = '#3A1D16';
  static readonly flameTintInk: string = '#FF9A7F';
  /** 危险文字在玻璃面上的可读档 */
  static readonly warnInk: string = '#F0B95E';
  /** 浮卡阴影色：静态卡片只用极轻重量，不再压一层重投影 */
  static readonly cardShadow: string = '#2E000000';
  /** 品牌主色柔影：仅用于身份图标等焦点元素，保持低存在感。 */
  static readonly flameShadow: string = '#4DF4502F';
  /** 玻璃浮钮底（返回钮等悬浮控件） */
  static readonly chipBg: string = '#26FFFFFF';
  /**
   * 悬浮底栏净空（vp）：官方悬浮栏高 56vp（barHeight 显式固定）
   * + 底部避让（barBottomMargin 直接取导航指示条/三键导航栏高度：手势条本机 28vp，
   * 三键导航约 48vp）+ 呼吸 12 ≈ 96~116，取 118 兼容避让更大的机型。
   * 只垫在各滚动列表的末尾（FeedList.bottomInset / 面板与页脚底边距），
   * 根容器不留 padding——否则栏后会是一片纯黑地面挡住内容。
   */
  static readonly tabFloatClearance: number = 118;
}

export class Fmt {
  /** 2026-10-25T19:07:00+00:00 -> 10-25 19:07 */
  static shortDate(iso: string, fallback: string): string {
    if (iso.length >= 16) {
      const d = iso.substring(0, 10);
      const t = iso.substring(11, 16);
      return d.substring(5) + ' ' + t;
    }
    return fallback;
  }

  /** 只取日期 10-25 */
  static dayOnly(iso: string, fallback: string): string {
    if (iso.length >= 10) {
      return iso.substring(5, 10);
    }
    return fallback;
  }

  /** PT10M15S -> 10:15 */
  static duration(v: string): string {
    if (v.length === 0) {
      return '';
    }
    const m = new RegExp('PT(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?').exec(v);
    if (m === null) {
      return '';
    }
    const h = m[1] !== undefined ? parseInt(m[1], 10) : 0;
    const mi = m[2] !== undefined ? parseInt(m[2], 10) : 0;
    const s = m[3] !== undefined ? parseInt(m[3], 10) : 0;
    const mm = h * 60 + mi;
    return mm.toString().padStart(2, '0') + ':' + s.toString().padStart(2, '0');
  }

  static compact(n: number): string {
    if (n >= 10000) {
      return (n / 10000).toFixed(1) + 'w';
    }
    return n.toString();
  }

  /** 今天 -> 11.03（刊头用） */
  static issueDate(): string {
    const d = new Date();
    const m = (d.getMonth() + 1).toString().padStart(2, '0');
    const day = d.getDate().toString().padStart(2, '0');
    return m + '.' + day;
  }

  /** 两位序号：1 -> 01 */
  static pad2(n: number): string {
    return n < 10 ? '0' + n.toString() : n.toString();
  }

  /** 1,293 -> 1,293（千分位，统计卡用） */
  static group(n: number): string {
    const s: string = Math.round(n).toString();
    let out: string = '';
    for (let i = 0; i < s.length; i++) {
      const fromEnd: number = s.length - i;
      out += s.charAt(i);
      if (fromEnd > 1 && (fromEnd - 1) % 3 === 0) {
        out += ',';
      }
    }
    return out;
  }
}

/** 时间：HH:mm（分节头「更新 23:12」用） */
export function clockNow(): string {
  const d = new Date();
  const h = d.getHours().toString().padStart(2, '0');
  const m = d.getMinutes().toString().padStart(2, '0');
  return h + ':' + m;
}
