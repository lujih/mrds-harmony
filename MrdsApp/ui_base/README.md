# UIBase

## 简介

UIBase是日历选择器组件(@hw-agconnect/ui-calendar-picker)、分类组件(@hw-agconnect/ui-category)等系列UI组件的基础能力。

## 快速开始

### 安装

```
ohpm install @hw-agconnect/ui-base
```

### 使用

```
// 在应用的入口文件进行初始化，比如说EntryAbility.ets
import { UIBase } from '@hw-agconnect/ui-base';

onWindowStageCreate(windowStage: window.WindowStage): void {
  UIBase.init(windowStage);
}
```

### 约束与限制

1. 本示例仅支持标准系统上运行，支持设备：华为手机。
2. HarmonyOS系统：HarmonyOS 5.0.0 Release及以上。
3. DevEco Studio版本：DevEco Studio 5.0.0 Release及以上。
4. HarmonyOS SDK版本：HarmonyOS 5.0.0 Release SDK及以上。
