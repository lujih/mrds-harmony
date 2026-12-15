import { C, Light } from '../../common/Theme';
import { SymIcon } from '../SymIcon';
import {
  PLAYER_SCALE_OPTIONS,
  PLAYER_SPEED_OPTIONS,
  PlayerScaleOption,
  PlayerSpeedOption
} from '../../player/PlayerOptions';

/**
 * 播放设置面板：倍速与画面比例。底部抽屉形态，深色玻璃 + 朱砂选中态。
 * 所有选项来自 API 26 枚举映射；点击后即时应用，不关闭面板便于对比。
 */
@Component
export struct PlayerSettingsSheet {
  @Prop speedIndex: number = 2;
  @Prop scaleIndex: number = 0;
  @Prop sourceInfo: string = '';
  onSpeedSelect: (index: number) => void = (index: number): void => {
  };
  onScaleSelect: (index: number) => void = (index: number): void => {
  };
  onClose: () => void = (): void => {
  };

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(0x8C000000)
        .onClick(() => {
          this.onClose();
        })

      Column({ space: 0 }) {
        Row() {
          Row()
            .width(36)
            .height(4)
            .backgroundColor(0x40FFFFFF)
            .borderRadius(C.pill)
        }
        .width('100%')
        .height(22)
        .justifyContent(FlexAlign.Center)

        Row({ space: 12 }) {
          Column({ space: 2 }) {
            Text('播放设置')
              .fontSize(C.fsTitle)
              .fontWeight(700)
              .fontColor(C.paper)
            Text('倍速与画面缩放即时生效')
              .fontSize(C.fsSub)
              .fontColor(C.muted)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Stack() {
            SymIcon({ glyph: $r('sys.symbol.xmark'), glyphSize: C.iconM, glyphColor: C.paper, glyphWeight: 600 })
          }
          .width(44)
          .height(44)
          .borderRadius(C.pill)
          .backgroundColor(0x1AFFFFFF)
          .accessibilityText('关闭播放设置')
          .onClick(() => {
            this.onClose();
          })
        }
        .width('100%')
        .padding({ left: 20, right: 16, bottom: 14 })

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
        .padding({ left: 20, right: 20, bottom: 10 })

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
              .accessibilityText('倍速 ' + option.label + (index === this.speedIndex ? '，已选中' : ''))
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
        .height(108)
        .padding({ left: 20, right: 20 })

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
        .padding({ left: 20, right: 20, top: 18, bottom: 10 })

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
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .height(58)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(index === this.scaleIndex ? Light.flameTintBg : 0x14FFFFFF)
            .borderRadius(C.radiusM)
            .border({ width: 1, color: index === this.scaleIndex ? C.flame : 0x1FFFFFFF })
            .accessibilityText(option.label + '，' + option.hint + (index === this.scaleIndex ? '，已选中' : ''))
            .onClick(() => {
              this.onScaleSelect(index);
            })
          }, (option: PlayerScaleOption) => option.label)
        }
        .width('100%')
        .padding({ left: 20, right: 20 })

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
          .padding({ left: 20, right: 20, top: 16, bottom: 4 })
        }

        Row() {
          Text('手势：左侧上下滑调亮度 · 右侧上下滑调音量 · 横滑快进/快退 · 双击两侧 ±10 秒')
            .fontSize(C.fsMicro)
            .fontColor(C.faint)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 8, bottom: 18 })
      }
      .width('100%')
      .constraintSize({ maxWidth: 680 })
      .backgroundColor(0xF51A1A1F)
      .borderRadius({ topLeft: C.radiusSheet, topRight: C.radiusSheet })
      .border({ width: { top: 1 }, color: { top: 0x24FFFFFF } })
      .shadow({ radius: 30, color: 0x99000000, offsetX: 0, offsetY: -8 })
    }
    .width('100%')
    .height('100%')
  }
}
