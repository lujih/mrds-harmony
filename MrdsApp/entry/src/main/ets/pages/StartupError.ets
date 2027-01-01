import { common } from '@kit.AbilityKit';
import { C, T } from '../common/Theme';

/**
 * 启动失败兜底页：不依赖网络、业务 Store 或 HDS 导航。
 * 只提供重新加载当前入口与退出应用，避免 Index 加载失败后留在空白窗口。
 */
@Entry
@Component
struct StartupError {
  @State retrying: boolean = false;
  @State message: string = '启动没有完成，请重试或稍后重新打开应用。';

  private async retry(): Promise<void> {
    if (this.retrying) {
      return;
    }
    this.retrying = true;
    this.message = '正在重新加载…';
    try {
      await this.getUIContext().getRouter().replaceUrl({ url: 'pages/Index' });
    } catch (e) {
      this.message = '重新加载失败，请退出后重新打开应用。';
    } finally {
      this.retrying = false;
    }
  }

  private exit(): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      ctx.terminateSelf();
    } catch (e) {
    }
  }

  build() {
    Stack() {
      Column({ space: 12 }) {
        Text('应用启动失败')
          .fontSize(C.fsTitle)
          .fontWeight(FontWeight.Bold)
          .fontColor(C.paper)
        Text(this.message)
          .fontSize(C.fsBody)
          .lineHeight(T.bodyLine)
          .fontColor(C.muted)
          .textAlign(TextAlign.Center)

        Text(this.retrying ? '正在重新加载…' : '重新加载')
          .fontSize(C.fsBody)
          .fontWeight(FontWeight.Bold)
          .fontColor(C.onFlame)
          .textAlign(TextAlign.Center)
          .constraintSize({ minHeight: 48 })
          .width('100%')
          .padding({ top: 12, bottom: 12 })
          .backgroundColor(C.flame)
          .borderRadius(C.pill)
          .margin({ top: 20 })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('重新加载')
          .enabled(!this.retrying)
          .onClick(() => {
            this.retry();
          })

        Text('退出应用')
          .fontSize(C.fsSub)
          .fontColor(C.paperSoft)
          .constraintSize({ minHeight: 48 })
          .padding({ left: 18, right: 18, top: 12, bottom: 12 })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('退出应用')
          .onClick(() => {
            this.exit();
          })
      }
      .width('calc(100% - 48vp)')
      .constraintSize({ maxWidth: 320 })
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 24, right: 24, top: 48, bottom: 48 })
    .backgroundColor(C.ground)
  }
}
