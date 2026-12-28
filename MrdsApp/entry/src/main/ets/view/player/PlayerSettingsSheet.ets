import { C, Light } from '../../common/Theme';
import { SymIcon } from '../SymIcon';
import {
  PLAYER_SCALE_OPTIONS,
  PLAYER_SPEED_OPTIONS,
  PlayerScaleOption,
  PlayerSpeedOption
} from '../../player/PlayerOptions';

/**
 * 播放设置面板内容：倍速与画面比例。
 * 外层面板由 PlayerPage 的 bindSheet 承载：竖屏底部自适应高度、横屏侧边单列，
 * 背景不透明但遮罩透明，避免整块视频被压暗。点击选项即时生效，不关闭面板便于对比。
 */
@Component
export struct PlayerSettingsSheet {
  @Prop speedIndex: number = 2;
  @Prop scaleIndex: number = 0;
  @Prop sourceInfo: string = '';
  /** 横屏侧边面板空间有限：压缩纵向间距、隐藏底部手势提示，避免面板内容溢出。 */
  @Prop compact: boolean = false;
  onSpeedSelect: (index: number) => void = (index: number): void => {
  };
  onScaleSelect: (index: number) => void = (index: number): void => {
  };
  /** 打开完整手势说明（由 PlayerPage 展示首次引导层）。 */
  onShowGuide: () => void = () => {
  };

  build() {
    Column({ space: 0 }) {
      Row({ space: 8 }) {
        SymIcon({ glyph: $r('sys.symbol.video_speed'), glyphSize: C.iconM, glyphColor: C.flameSoft, glyphWeight: 600 })
        Text('播放速度')
          .fontSize(C.fsSub)
          .fontWeight(700)
          .fontColor(C.paper)
        Text('当前 ' + PLAYER_SPEED_OPTIONS[this.speedIndex].label)
          .fontSize(C.fsSub)
          .fontColor(C.muted)
      }
      .width('100%')
      .padding({ left: this.compact ? 18 : 20, right: this.compact ? 18 : 20, bottom: 8 })

      Grid() {
        ForEach(PLAYER_SPEED_OPTIONS, (option: PlayerSpeedOption, index: number) => {
          GridItem() {
            Row() {
              Text(option.label)
                .fontSize(C.fsBodySm)
                .fontWeight(index === this.speedIndex ? 700 : 500)
                .fontColor(index === this.speedIndex ? C.onFlame : C.paper)
                .fontFeature('"tnum" 1')
            }
            .width('100%')
            .height(48)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(index === this.speedIndex ? C.flame : 0x14FFFFFF)
            .borderRadius(C.radiusM)
            .border({ width: 1, color: index === this.speedIndex ? C.flame : 0x1FFFFFFF })
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityText('倍速 ' + option.label + (index === this.speedIndex ? '，已选中' : ''))
            .accessibilitySelected(index === this.speedIndex)
            .onClick(() => {
              this.onSpeedSelect(index);
            })
          }
        }, (option: PlayerSpeedOption) => option.label)
      }
      .columnsTemplate('1fr 1fr 1fr 1fr')
      .columnsGap(10)
      .rowsGap(10)
      .width('100%')
      .height(106)
      .padding({ left: this.compact ? 18 : 20, right: this.compact ? 18 : 20 })

      Row({ space: 8 }) {
        SymIcon({ glyph: $r('sys.symbol.display'), glyphSize: C.iconM, glyphColor: C.flameSoft, glyphWeight: 600 })
        Text('画面比例')
          .fontSize(C.fsSub)
          .fontWeight(700)
          .fontColor(C.paper)
        Text('当前 ' + PLAYER_SCALE_OPTIONS[this.scaleIndex].label)
          .fontSize(C.fsSub)
          .fontColor(C.muted)
      }
      .width('100%')
      .padding({
        left: this.compact ? 18 : 20,
        right: this.compact ? 18 : 20,
        top: this.compact ? 12 : 16,
        bottom: 8
      })

      Row({ space: 10 }) {
        ForEach(PLAYER_SCALE_OPTIONS, (option: PlayerScaleOption, index: number) => {
          Column({ space: 4 }) {
            Text(option.label)
              .fontSize(C.fsBodySm)
              .fontWeight(index === this.scaleIndex ? 700 : 500)
              .fontColor(index === this.scaleIndex ? C.flameSoft : C.paper)
            Text(option.hint)
              .fontSize(C.fsMicro)
              .fontColor(index === this.scaleIndex ? C.paperSoft : C.faint)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .constraintSize({ minHeight: 58 })
          .padding({ top: 8, bottom: 8 })
          .justifyContent(FlexAlign.Center)
          .backgroundColor(index === this.scaleIndex ? Light.flameTintBg : 0x14FFFFFF)
          .borderRadius(C.radiusM)
          .border({ width: 1, color: index === this.scaleIndex ? C.flame : 0x1FFFFFFF })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(option.label + '，' + option.hint + (index === this.scaleIndex ? '，已选中' : ''))
          .accessibilitySelected(index === this.scaleIndex)
          .onClick(() => {
            this.onScaleSelect(index);
          })
        }, (option: PlayerScaleOption) => option.label)
      }
      .width('100%')
      .padding({ left: this.compact ? 18 : 20, right: this.compact ? 18 : 20 })

      if (this.sourceInfo.length > 0) {
        Row({ space: 6 }) {
          Text('片源')
            .fontSize(C.fsMicro)
            .fontWeight(700)
            .fontColor(C.faint)
          Text(this.sourceInfo)
            .fontSize(C.fsSub)
            .fontColor(C.muted)
            .fontFeature('"tnum" 1')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .padding({
          left: this.compact ? 18 : 20,
          right: this.compact ? 18 : 20,
          top: this.compact ? 10 : 14,
          bottom: this.compact ? 0 : 2
        })
      }

      if (!this.compact) {
        Row() {
          Text('手势：左右竖滑调亮度/音量 · 横滑快进/快退 · 双击两侧 ±10 秒 · 长按 2× 临时倍速')
            .fontSize(C.fsCaption)
            .fontColor(C.muted)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 8, bottom: 4 })
      }

      Row() {
        Text('查看全部手势说明')
          .fontSize(C.fsSub)
          .fontWeight(600)
          .fontColor(C.paperSoft)
          .constraintSize({ minHeight: 48 })
          .padding({ left: 8, right: 8, top: 12, bottom: 12 })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('查看全部手势说明')
          .onClick(() => {
            this.onShowGuide();
          })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: this.compact ? 4 : 0, bottom: 4 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ bottom: this.compact ? 12 : 0 })
  }
}
