# 第三方组件与许可声明

本项目整体采用 GNU General Public License v3.0（见仓库根 `LICENSE`）。以下第三方组件、参考实现与系统能力按各自许可以及相关方式说明。

## 1. 自研播放器与历史 vendor 模块

- 自 **v1.8.0** 起，视频播放器由本项目自行实现：`MrdsApp/entry/src/main/ets/player/PlayerEngine.ets`、`PlayerOptions.ets`，播控界面位于 `pages/PlayerPage.ets` 与 `view/player/`。它直接使用 HarmonyOS 系统提供的 `@kit.MediaKit`（AVPlayer）、`@kit.AudioKit`（音频焦点类型）、`XComponent` 与系统符号；相关系统 SDK 不随本仓库再分发。
- 自 v1.8.0 起已从源码树和构建模块中**移除**早期版本使用的 `@hw-agconnect/ui-video` 与 `@hw-agconnect/ui-base`（ISC）vendored 源码目录及其包依赖，当前树不再包含这两个模块的代码、构建产物或私有修改。
- 历史 tag `v1.7.1` 及之前仍保留当时分发的 `ui_video`/`ui_base` 快照及其各自 ISC `LICENSE`；如需使用旧 tag，请一并保留该 tag 内的许可文本。本文件对当前 v1.8.0 工作树不再声明包含它们。

## 2. 参考实现

- [LoMoCatAp/Bika-HarmonyOS](https://github.com/LoMoCatAp/Bika-HarmonyOS)，GNU GPL-3.0。本项目参考了其应用内更新检查的 GitHub Releases API 口径、RCP/HTTP 兜底、错误分类与测试组织方式，以及发布仓库的 README/资产呈现形式；相关适配代码在本项目 GPL-3.0 下发布。
- 新播放器未复制该参考项目的播放器源码；其视觉与交互按本项目 ARENA v5（暖白/朱砂/夜间光感）重新设计，播放与播控均调用当前 SDK 的公开 API。

## 3. 系统能力

HarmonyOS / ArkTS / ArkUI、`@kit.RemoteCommunicationKit`、`@kit.NetworkKit`、`@kit.MediaKit`、`@kit.AudioKit`、`@kit.ArkUI`、`@kit.AbilityKit`、`@kit.UIDesignKit`、`@kit.BasicServicesKit`、`@kit.PerformanceAnalysisKit` 等为设备系统提供的能力，不随本仓库再分发其 SDK 实现。

## 4. 测试数据

`tests/fixtures/` 下的 HTML/JSON 由 `tests/fixture_factory.mjs` 确定性生成；`tests/player-options.test.mjs` 与 `tests/update-check.test.mjs` 的模拟数据均由测试脚本构造。它们属于合成数据，不包含真实站点内容、用户信息或成人材料。
