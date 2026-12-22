import { uiMaterial } from '@kit.ArkUI';
import { C } from '../common/Theme';
import { MaterialPolicy } from '../common/MaterialPolicy';

/** 开关关态：深灰轨道 + 暖灰圆点；开态使用品牌朱砂与白点。 */
const SETTINGS_SWITCH_TRACK_OFF: string = '#3A3A42';
const SETTINGS_SWITCH_KNOB_OFF: string = '#B9B2A6';

/**
 * 设置类页面开关（沉浸光感）：48×28 胶囊 + 22 圆点，系统设置同款尺寸。
 * 支持设备用原生 Toggle + systemMaterial；旧设备保留品牌色自绘，不退回系统蓝。
 * 开关只作视觉呈现，点击由父行统一处理。
 */
@Component
export struct SettingsSwitchPill {
  @Prop isOn: boolean = false;
  private toggleMaterialObj: uiMaterial.Material | undefined = MaterialPolicy.toggleMaterial();

  build() {
    if (this.toggleMaterialObj !== undefined) {
      Toggle({ type: ToggleType.Switch, isOn: this.isOn })
        .systemMaterial(this.toggleMaterialObj)
        .selectedColor(C.flame)
        .switchPointColor('#FFFFFF')
        .width(48)
        .height(28)
        .hitTestBehavior(HitTestMode.None)
        .accessibilityLevel('no')
    } else {
      Row() {
        Row()
          .width(22)
          .height(22)
          .borderRadius(C.pill)
          .backgroundColor(this.isOn ? '#FFFFFF' : SETTINGS_SWITCH_KNOB_OFF)
      }
      .width(48)
      .height(28)
      .padding(3)
      .borderRadius(C.pill)
      .backgroundColor(this.isOn ? C.flame : SETTINGS_SWITCH_TRACK_OFF)
      .justifyContent(this.isOn ? FlexAlign.End : FlexAlign.Start)
      .animation({ duration: C.durPress, curve: Curve.EaseOut })
      .hitTestBehavior(HitTestMode.None)
      .accessibilityLevel('no')
    }
  }
}
