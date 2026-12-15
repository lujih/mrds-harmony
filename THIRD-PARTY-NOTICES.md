# 第三方组件与许可声明

本项目整体采用 GNU General Public License v3.0（见仓库根 `LICENSE`）。以下第三方组件按其各自许可包含在源码或发行包中；如与 GPL-3.0 无冲突，GPL-3.0 不限制这些组件原有许可赋予的权利。

## 1. `@hw-agconnect/ui-video` 与 `@hw-agconnect/ui-base`（vendored 源码）

- 位置：`MrdsApp/ui_video/`、`MrdsApp/ui_base/`
- 包内自述：名称 `@hw-agconnect/ui-video`、`@hw-agconnect/ui-base`，版本 `1.0.2`，作者 `hms`，许可 `ISC`；随目录附带的 `LICENSE` 为 ISC 式授权，版权行仍为上游模板形式 `Copyright <2025> <Huawei Technologies Co., Ltd>`。
- 实际用途：`ui_video` 通过系统 `media.AVPlayer` 提供播放画面/控制层，`ui_base` 在本项目播放链路中仅使用 `Logger`。
- 本地修改：在原始 vendored 快照基础上，本项目修改了 `ui_video` 中的 Surface 接入（`XComponentType.SURFACE` / `onSurfaceCreated`）、画面可用区适配（扣除 32vp 留白）、窗口/方向/亮度/生命周期所有权（改由宿主注入窗口并回调）。修改后的源码同样受 GPL-3.0 约束；原始第三方部分仍保留其 ISC 许可。
- 许可文本（各模块目录 `LICENSE` 原文）：

```text
Copyright <2025> <Huawei Technologies Co., Ltd>

Permission to use, copy, modify, and/or distribute this software for any purpose with or without fee is hereby granted, provided that the above copyright notice and this permission notice appear in all copies.

THE SOFTWARE IS PROVIDED “AS IS” AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
```

> 说明：仓库未独立验证上游发布渠道或完整来源链；上述名称、版本与许可为本地模块自带元数据。分发时请同时保留各模块目录中的 `LICENSE` 原文。

## 2. 参考实现

- [LoMoCatAp/Bika-HarmonyOS](https://github.com/LoMoCatAp/Bika-HarmonyOS)，GNU GPL-3.0。本项目参考了其应用内更新检查的 GitHub Releases API 口径、RCP/HTTP 兜底、错误分类与测试组织方式，以及发布仓库的 README/资产呈现形式；相关适配代码在本项目 GPL-3.0 下发布。

## 3. 系统能力

HarmonyOS / ArkTS / ArkUI、`@kit.RemoteCommunicationKit`、`@kit.NetworkKit`、`@kit.MediaKit`、`@kit.ArkUI`、`@kit.AbilityKit`、`@kit.UIDesignKit` 等为设备系统提供的能力，不随本仓库再分发其 SDK 实现。

## 4. 测试数据

`tests/fixtures/` 下的 HTML/JSON 由 `tests/fixture_factory.mjs` 确定性生成，属于合成数据，不包含真实站点内容、用户信息或成人材料。
