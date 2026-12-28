import { accessibility } from '@kit.AccessibilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';

/**
 * 动效策略：尊重系统“减弱动效”设置。
 * - API 23+：使用系统 animation reduce 开关；
 * - API 20–22：无对应查询接口，保持正常动效；
 * - 只影响自绘过渡/动画；HDS 原生组件由系统自行适配。
 */
export class Motion {
  static reduceEnabled(): boolean {
    try {
      if (deviceInfo.sdkApiVersion < 23) {
        return false;
      }
      return accessibility.isAnimationReduceEnabledSync();
    } catch (e) {
      return false;
    }
  }

  static duration(ms: number): number {
    return Motion.reduceEnabled() ? 0 : ms;
  }
}
