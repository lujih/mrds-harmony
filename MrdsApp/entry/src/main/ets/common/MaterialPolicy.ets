import { uiMaterial } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { ApiCapabilities } from './ApiCapabilities';

/**
 * ArkUI 沉浸光感（HarmonyOS 7 / API 26）能力策略。
 *
 * - 应用级：entry/module.json5 已配置 ohos.arkui.UIMaterial.state=enable，targetSdkVersion=26.0.0。
 * - 组件级：只有明确支持的组件/位置才调用 systemMaterial；不支持设备返回 undefined 保持普通样式。
 * - 功耗：材质只用于小面积原生控件/官方 HDS 底部页签，不叠加到自绘 GlassPanel 的 blur，也不放在视频层上。
 */
export class MaterialPolicy {
  private static supportCached: boolean | null = null;
  private static hdsFloatingCached: boolean | null = null;
  private static toggleMaterialCached: uiMaterial.Material | null = null;

  static isImmersiveSupported(): boolean {
    if (MaterialPolicy.supportCached !== null) {
      return MaterialPolicy.supportCached;
    }
    // API 20~25 旧设备：先按系统版本隔离，绝不调用不存在的 API 26 uiMaterial 符号。
    if (!ApiCapabilities.isApi26Available()) {
      MaterialPolicy.supportCached = false;
      return false;
    }
    try {
      MaterialPolicy.supportCached = uiMaterial.isImmersiveMaterialSupported();
    } catch (e) {
      MaterialPolicy.supportCached = false;
    }
    return MaterialPolicy.supportCached;
  }

  /**
   * Toggle 的材质对象仅作为原生开关注入系统预设光感的标记；不支持设备返回 undefined 走自定义品牌回退。
   * 只在支持时创建并缓存，避免每帧重建 Material。
   */
  static toggleMaterial(): uiMaterial.Material | undefined {
    if (!MaterialPolicy.isImmersiveSupported()) {
      return undefined;
    }
    if (MaterialPolicy.toggleMaterialCached === null) {
      try {
        MaterialPolicy.toggleMaterialCached = new uiMaterial.Material();
      } catch (e) {
        MaterialPolicy.toggleMaterialCached = null;
        return undefined;
      }
    }
    return MaterialPolicy.toggleMaterialCached;
  }

  /** HdsTabs.barFloatingStyle 与 hdsMaterial 从 API 23（HarmonyOS 6.1.0）起提供。 */
  static isHdsFloatingMaterialSupported(): boolean {
    if (MaterialPolicy.hdsFloatingCached !== null) {
      return MaterialPolicy.hdsFloatingCached;
    }
    try {
      MaterialPolicy.hdsFloatingCached = deviceInfo.sdkApiVersion >= 23;
    } catch (e) {
      MaterialPolicy.hdsFloatingCached = false;
    }
    return MaterialPolicy.hdsFloatingCached;
  }

  /** 启动时记录设备材质档位，便于真机核对分级表现（不参与业务判断）。 */
  static logStatus(): void {
    let level: string = 'unknown';
    if (MaterialPolicy.isImmersiveSupported()) {
      try {
        level = uiMaterial.getGlobalMaterialLevel().toString();
      } catch (e) {
        level = 'unavailable';
      }
    }
    console.info('[MrdsMaterial] immersiveSupported=' + String(MaterialPolicy.isImmersiveSupported()) +
      ' hdsFloatingSupported=' + String(MaterialPolicy.isHdsFloatingMaterialSupported()) +
      ' globalLevel=' + level + ' appMetadata=enable');
  }
}
