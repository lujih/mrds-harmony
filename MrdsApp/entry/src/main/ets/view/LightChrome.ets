import { C, Light } from '../common/Theme';
import { SymIcon } from './SymIcon';
import { hdsMaterial } from '@kit.UIDesignKit';

/**
 * 沉浸材质等级（官方建议先检测设备能力）：设备支持 IMMERSIVE 时随系统策略（ADAPTIVE），
 * 不支持则降级 SMOOTH，避免在弱设备上强制精细材质导致卡顿发热。结果缓存，只查一次。
 */
let cachedImmersiveLevel: hdsMaterial.MaterialLevel | undefined = undefined;

export function immersiveLevel(): hdsMaterial.MaterialLevel {
  if (cachedImmersiveLevel === undefined) {
    const types: hdsMaterial.MaterialType[] = hdsMaterial.getSystemMaterialTypes();
    cachedImmersiveLevel = types.indexOf(hdsMaterial.MaterialType.IMMERSIVE) >= 0 ?
      hdsMaterial.MaterialLevel.ADAPTIVE : hdsMaterial.MaterialLevel.SMOOTH;
  }
  return cachedImmersiveLevel;
}

/**
 * 沉浸光感共享件（鸿蒙7 光感语言的本仓实现）：
 *
 * 1. AmbientGlow — 环境光层：页面底色之上，两团品牌色晕（朱砂主光在右上、
 *    琥珀辅光在左上）以组件模糊融边，下半屏用透明→底色的线性渐隐收回
 *    纯色地面，保证长列表下半截安静可读。光晕只在页面顶部出现，符合
 *    「光从上方来」的沉浸式取向；不穿透点击（hitTest None）。
 * 2. GlassPanel — 玻璃浮卡：半透明面 + 系统背景模糊（COMPONENT_THICK）
 *    + 四边描边，其中上沿是更亮的高光边，
 *    模拟光源扫过卡面顶边；26 半径大柔影只压一层。裁切圆角防行底色溢出。
 * 3. RoundBackButton — 玻璃浮钮：顶栏返回键，半透明圆底 + 描边 + 按压覆膜。
 *
 * 所有颜色只取 Theme.Light，本文件不写散落色值。
 */

/** 环境光：铺满父容器，放页面内容下层即可 */
@Component
export struct AmbientGlow {
  build() {
    Stack() {
      // 朱砂主光（右上）：34% 朱砂大圆面经 120 模糊融边——模糊半径必须大于
      // 圆面在屏内的可见弧长，否则会露出圆盘边界（真机 64 时可见盘边）
      Row()
        .width(380)
        .height(380)
        .borderRadius(190)
        .backgroundColor(Light.glowFlame)
        .blur(120)
        .opacity(0.5)
        .position({ x: '58%', y: -280 })

      // 琥珀辅光（左上）：与主光同暖色系，只作光照方向的第二提示
      Row()
        .width(280)
        .height(280)
        .borderRadius(140)
        .backgroundColor(Light.glowAmber)
        .blur(110)
        .opacity(0.6)
        .position({ x: -170, y: -170 })

      // 下半屏渐隐：把光晕收回地面色，长列表下半截不漂浮
      Column()
        .width('100%')
        .height('60%')
        .linearGradient({
          angle: 180,
          colors: [[0x00000000, 0.0], [0xFF0A0A0C, 1.0]]
        })
        .position({ x: 0, y: '40%' })
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.None)
  }
}

/** 玻璃浮卡：包裹一组行或一个内容块，内边距由内容自己排 */
@Component
export struct GlassPanel {
  @Prop radius: number = 24;

  @Builder
  noContent() {
  }

  @BuilderParam content: () => void = this.noContent;

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .backgroundColor(Light.glass)
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
    .border({
      width: { top: 1, right: 1, bottom: 1, left: 1 },
      color: { top: Light.specLine, right: Light.glassLine, bottom: Light.glassLine, left: Light.glassLine }
    })
    .borderRadius(this.radius)
    .shadow({ radius: 26, color: Light.cardShadow, offsetX: 0, offsetY: 10 })
    .clip(true)
  }
}

/** 玻璃浮钮（返回）：40 圆钮，按压时白 10% 覆膜 */
@Component
export struct RoundBackButton {
  onTap: () => void = () => {
  };

  build() {
    Stack({ alignContent: Alignment.Center }) {
      SymIcon({ glyph: $r('sys.symbol.chevron_left'), glyphSize: 20, glyphColor: C.paper, glyphWeight: 600 })
    }
    .width(40)
    .height(40)
    .borderRadius(20)
    .backgroundColor(Light.chipBg)
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
    .border({ width: 1, color: Light.glassLine })
    .stateStyles({
      pressed: {
        .backgroundColor(Light.pressed)
      }
    })
    .accessibilityText('返回')
    .onClick(() => {
      this.onTap();
    })
  }
}
