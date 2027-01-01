import { C, T } from '../common/Theme';
import {
  PRIVACY_POLICY_CHAPTERS,
  PRIVACY_POLICY_UPDATED_AT,
  PRIVACY_POLICY_VERSION,
  PrivacyPolicyChapter,
  PrivacyPolicyClause
} from '../common/PrivacyPolicy';

/**
 * 首次启动/政策版本变化时的完整离线隐私选择页。
 * 独立于主界面与 HDS 导航，不依赖网络和业务 Store。
 */
@Component
export struct PrivacyGate {
  @Prop privacyBusy: boolean = false;
  @Prop privacyError: string = '';
  @StorageProp('topAvoid') topAvoid: number = 0;
  @StorageProp('bottomAvoid') bottomAvoid: number = 0;
  onAccept: () => void = () => {
  };
  onDecline: () => void = () => {
  };

  private topVp(): number {
    return this.getUIContext().px2vp(this.topAvoid);
  }

  private bottomVp(): number {
    return this.getUIContext().px2vp(this.bottomAvoid);
  }

  build() {
    Column() {
      Scroll() {
        Column() {
          Text('隐私与合规')
            .width('100%')
            .fontSize(C.fsMasthead)
            .fontWeight(FontWeight.Bold)
            .fontColor(C.paper)
            .margin({ top: 12 })
          Text('开始使用前，请阅读以下完整说明并作出选择。')
            .width('100%')
            .fontSize(C.fsBody)
            .lineHeight(T.bodyLine)
            .fontColor(C.paperSoft)
            .margin({ top: 12 })
          Text('政策版本 ' + PRIVACY_POLICY_VERSION + ' · 更新于 ' + PRIVACY_POLICY_UPDATED_AT)
            .width('100%')
            .fontSize(C.fsCaption)
            .fontColor(C.muted)
            .margin({ top: 8, bottom: 20 })

          ForEach(PRIVACY_POLICY_CHAPTERS, (chapter: PrivacyPolicyChapter) => {
            Column({ space: 10 }) {
              Text(chapter.no + ' · ' + chapter.title)
                .width('100%')
                .fontSize(C.fsTitle)
                .fontWeight(FontWeight.Bold)
                .fontColor(C.paper)

              ForEach(chapter.clauses, (clause: PrivacyPolicyClause) => {
                Column({ space: 6 }) {
                  Text(clause.title)
                    .width('100%')
                    .fontSize(C.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(C.paperSoft)
                  Text(clause.body)
                    .width('100%')
                    .fontSize(C.fsBodySm)
                    .lineHeight(T.bodyLine)
                    .fontColor(C.paperSoft)
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }, (clause: PrivacyPolicyClause) => clause.title)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .margin({ bottom: 22 })
          }, (chapter: PrivacyPolicyChapter) => chapter.no)
        }
        .width('100%')
        .padding({ left: C.pageH, right: C.pageH, top: this.topVp() + 12, bottom: 16 })
        .alignItems(HorizontalAlign.Start)
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      Column({ space: 8 }) {
        if (this.privacyError.length > 0) {
          Text(this.privacyError)
            .width('100%')
            .fontSize(C.fsSub)
            .fontColor(C.danger)
            .textAlign(TextAlign.Center)
        }

        Text(this.privacyBusy ? '正在保存选择…' : '我已阅读并同意上述说明')
          .width('100%')
          .constraintSize({ minHeight: 52 })
          .fontSize(C.fsBody)
          .fontWeight(FontWeight.Bold)
          .fontColor(C.onFlame)
          .textAlign(TextAlign.Center)
          .padding({ top: 12, bottom: 12 })
          .backgroundColor(C.flame)
          .borderRadius(C.pill)
          .enabled(!this.privacyBusy)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('同意隐私说明并继续')
          .onClick(() => {
            this.onAccept();
          })

        Text('不同意并退出')
          .width('100%')
          .constraintSize({ minHeight: 48 })
          .fontSize(C.fsSub)
          .fontColor(C.muted)
          .textAlign(TextAlign.Center)
          .padding({ top: 12, bottom: 12 })
          .enabled(!this.privacyBusy)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('不同意并退出应用')
          .onClick(() => {
            this.onDecline();
          })
      }
      .width('100%')
      .padding({
        left: C.pageH,
        right: C.pageH,
        top: 12,
        bottom: this.bottomVp() + 12
      })
      .backgroundColor(C.ground)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.ground)
  }
}
