import { promptAction, UIContext } from '@kit.ArkUI';
import { HdsSnackBar, SnackBarIconOptions, SnackBarMessageOptions, SnackBarOperationOptions } from '@kit.UIDesignKit';

/**
 * 轻反馈：优先走官方 UI Design Kit 的 HdsSnackBar（SystemCapability.UIDesign.HDSPattern.Standard），
 * 若设备/版本不提供该能力则回退到 promptAction.showToast。
 */
export class Feedback {
  static toast(ctx: UIContext, msg: string): void {
    try {
      const bar: HdsSnackBar = new HdsSnackBar(ctx);
      const icon: SnackBarIconOptions = {};
      const message: SnackBarMessageOptions = { content: msg };
      const operation: SnackBarOperationOptions = {};
      bar.show(icon, message, operation);
    } catch (e) {
      try {
        ctx.getPromptAction().showToast({ message: msg, duration: 1800 });
      } catch (ignored) {
      }
    }
  }
}
