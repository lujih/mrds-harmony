import { C } from './Theme';

/**
 * 后台隐私遮罩：只在窗口失去可见性（切后台/锁屏）时由 EntryAbility 的
 * windowStageLifecycleEvent HIDDEN 打开，回到前台 SHOWN 立即关闭。
 * 前台不渲染任何遮罩，也不启用窗口隐私模式，因此截图/录屏保持正常。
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
