import { C } from './Theme';

/**
 * 后台隐私遮罩：由 EntryAbility 在直接上滑进多任务（PAUSED）或切后台（HIDDEN）时打开，
 * 回到前台 SHOWN/RESUMED 立即关闭。同时临时开启系统隐私窗口模式，由系统保证最近任务卡片
 * 不显示内容；前台立即关闭隐私窗口模式，因此截图/录屏保持正常。本组件作为遮罩兜底。
 */
@Component
export struct PrivacyMask {
  @StorageProp('showPrivacyMask') showPrivacyMask: boolean = false;

  build() {
    if (this.showPrivacyMask) {
      Column({ space: 0 }) {
        Image($r('app.media.startIcon'))
          .width(88)
          .height(88)
          .borderRadius(C.radiusXL)
          .objectFit(ImageFit.Cover)
          .accessibilityLevel('no')

        Text('内容已受保护')
          .fontSize(C.fsTitle)
          .fontWeight(700)
          .fontColor(C.paper)
          .margin({ top: 20 })

        Text('切回应用继续浏览')
          .fontSize(C.fsSub)
          .fontColor(C.muted)
          .margin({ top: 8 })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .backgroundColor(C.bg)
      .accessibilityText('内容已受保护')
    }
  }
}
