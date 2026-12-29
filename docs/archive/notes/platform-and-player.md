# 平台适配与播放器

> API 26 升级、沉浸式布局、播放器增强、mpv 调研。

## 5. API 26（HarmonyOS 7.0.0）升级适配

### 5.1 配置变更

| 项 | 升级前 | 升级后 |
| --- | --- | --- |
| `targetSdkVersion` | `6.1.0(23)` | **`26.0.0`** |
| `compatibleSdkVersion` | `6.1.0(23)` | `6.1.0(23)`（保持不变） |
| `compileSdkVersion` | 未显式配置 | 随 DevEco 26 默认 SDK（`26.0.0.105`） |
| DevEco Studio | — | `26.0.0.851` |
| hvigor | — | `6.26.8` |

> 注意版本字符串格式：API ≥ 26 时 hvigor 只接受 `26.0.0`（`getHosCompileVersion()` 在 API 号 ≥26 时省略括号），写成 `7.0.0(26)` 会报 `00303082 targetSdkVersion is not supported`。

### 5.2 行为变更核对（对照官方 26.0.0 行为变更汇总）

| 变更项 | 是否涉及 | 说明 |
| --- | --- | --- |
| `shadow` 模糊半径为 0 的语义 | 否 | 应用未使用 `shadow` |
| `LayoutPolicy.matchParent` 父容器测量 | 否 | 未使用 matchParent |
| `WithTheme` / 弹窗主题跟随 | 否 | 使用固定深色主题，无 WithTheme |
| `NodeAdapter` 回调时机 | 否 | 未使用 NodeAdapter |
| 鼠标 `rawDeltaX/Y` 单位 | 否 | 手机端无鼠标事件 |
| 属性字符串段落样式 | 否 | 未使用 StyledString |
| ArkWeb Chromium 144 升级 | 否 | 无 Web 组件 |
| JSVM async 函数类型判定 | 否 | 未使用 `util.types.isAsyncFunction` |
| 媒体库云图库权限范围 | 否 | 不访问相册 |
| Network `getUidRxBytes` 权限 | 否 | 未调用流量统计接口 |
| KernelPermission / bin 权限 | 否 | 纯 ArkTS，无独立 bin |
| Ability 公共事件管控 | 否 | 未订阅包变更事件 |
| **HTTP 重定向行为** | **是** | target 26 下 `maxRedirects: 0` 会直接抛 `2300047`；改为 `maxRedirects: 5` + 手动网关跟随，并对 HTML 请求加 3 次退避重试 |

### 5.3 验证结果（真机 HUAWEI Mate 60 Pro / HarmonyOS 7.0.0.111 / API 26）

- 首页信息流、封面解密、频道切换正常
- 详情页正文、图集、HLS 播放（00:09/00:15 实测出画）正常
- 搜索「吃瓜」结果列表正常
- 设置页「立即同步」→ 自动切换到 `adviser.spgpwavbd.cc`，当前线路展示正确
- 状态栏、底部 Tab、弹窗、Toast 在 API 26 下无样式回退

## 6. 沉浸式布局与沉浸光感

> 官方文档：[开发应用沉浸式效果](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-develop-apply-immersive-effects)、[沉浸光感简介](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-immersive-light-sense-overview)、[开启沉浸光感](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-immersive-light-sense-enable)、[沉浸光感典型场景](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-immersive-light-sample)、[功耗优化](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-immersive-light-sense-constraints)

### 6.1 沉浸式布局（窗口全屏 + 安全区避让）

官方两种方案中选用「窗口全屏布局方案」，因为底部悬浮页签需要单独布局到导航条区域：

```ts
// EntryAbility.ets
const win = windowStage.getMainWindowSync();
win.setWindowLayoutFullScreen(true);
win.setWindowSystemBarProperties({
  statusBarColor: '#00000000',        // 透明状态栏，内容延伸至顶部
  navigationBarColor: '#00000000',
  statusBarContentColor: '#FFFFFF',
  navigationBarContentColor: '#FFFFFF'
});
// 避让区高度下发到页面（px）
AppStorage.setOrCreate('topAvoid', win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height);
AppStorage.setOrCreate('bottomAvoid',
  win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height);
// 折叠/分屏/旋转时动态更新
win.on('avoidAreaChange', (data: window.AvoidAreaOptions) => { /* 更新 AppStorage */ });
```

页面侧统一用 `@StorageProp('topAvoid'/'bottomAvoid')` + `px2vp()` 做内边距避让：

- `Index`：根容器 `padding({ top: topVp })`，`Tabs` 与 `TabContent` 增加 `expandSafeArea([SafeAreaType.SYSTEM], [TOP/BOTTOM])`，让封面/频道网格延伸到状态栏与导航条下方；
- `DetailPage / CategoryPage / ListPage / SettingsPage`：根容器上下按避让区留白；
- 信息流、频道宫格、我的页底部留白加大到 106–112vp，避免被悬浮页签遮挡。

### 6.2 沉浸光感（API 26 系统材质）

1. **应用级开启**：`module.json5` 增加 metadata

```json5
"metadata": [{ "name": "ohos.arkui.UIMaterial.state", "value": "enable" }]
```

开启后 `AlertDialog / ActionSheet / CustomDialog / PromptAction / 菜单 / 半模态` 等弹窗类组件与 `Slider / Toggle / Select` 默认获得沉浸式系统材质（本应用的确认弹窗、播放器进度条、设置开关因此生效）。

2. **底部悬浮页签**：`Tabs` 只承载内容（`barHeight(0)`），胶囊页签用 `Stack` 叠加在内容之上：

```ts
Stack({ alignContent: Alignment.Bottom }) {
  Column() {
    Tabs({ barPosition: BarPosition.End, index: this.currentIndex, controller: this.tabs }) { /* 4 个 TabContent */ }
      .barHeight(0)
      .layoutWeight(1)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])   // 内容延伸进导航条区域
  }
  .padding({ top: topVp })
  .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])

  this.floatingBar()   // 胶囊：backdropBlur(36) + 半透明底色 + 描边 + 阴影
}
```

- **为什么不用 `Tabs.barFloatingStyle` 的 `systemMaterial`**：实测 `barFloatingStyle` 会为页签预留布局空间，`barOverlap(true)` 只覆盖栏高、不覆盖 `barBottomMargin`，导致内容区提前结束、页签下方露出页面底色（即「内容未铺到底」）。改成 `barHeight(0)` + `Stack` 叠加后，内容区占满整屏并可延伸到导航条，胶囊用 `backdropBlur` 实现同等毛玻璃观感；
- 胶囊位置使用 `bottomAvoid` 避让手势条：`margin.bottom = 10 + px2vp(bottomAvoid)`；
- 沉浸光感仍保留在**弹窗类组件**（PromptAction 确认框、系统菜单）以及 `Slider / Toggle / Select` 上，由应用级开关统一生效，符合官方「材质作为稀缺资源、控制面积」的功耗建议。

### 6.3 实现效果

- 状态栏透明、内容延伸至顶部，白色状态栏图标在深色内容上可读；
- 信息流一直铺到屏幕底部，卡片从悬浮胶囊下方穿过（`backdropBlur` 实时模糊背景）；
- 弹窗为半透明系统材质，可透出下层设置页；
- 深色主题下材质自动适配，无额外配色分支。

## 7. 播放器（v1.6.11，官方 UIVideo）

播放组件为官方 `@hw-agconnect/ui-video`（源码模块 `ui_video`），宿主 `pages/PlayerPage.ets`（详见 [avplayer-checklist.md](../design-history/avplayer-checklist.md)）：

| 能力 | 实现 |
| --- | --- |
| 内置播控 | 进度条拖动/点击跳转、播放暂停、倍速、锁定、单击显隐（5s）、双击暂停、横滑调进度、左右竖滑调亮度/音量 |
| 横屏全屏 | 竖屏点全屏钮 → 横屏沉浸（组件自行隐藏系统栏并旋转）；横屏点退全屏 → 恢复竖屏与系统栏 |
| 断点续播 | 宿主每秒读 `playerModel.totalTime`，拿到后按百分比 `setSeekTime(..., Click)` 跳一次 |
| 进度回写 | 每秒按 `progressVal * totalMs / 100` 写 `Store.saveResume`，退出写 `playerLastId/Pos + playerClosed`，供详情页续播条 |
| 返回 | 组件 `componentController.onBack()`：横屏先退全屏并消费事件，竖屏才退出页面 |
| 沉浸 | 组件自行管理系统栏：竖屏保留、横屏隐藏；宿主不干预（保持官方行为） |

## 8. mpv（dex2oat/mpv）调研结论

- 仓库 `dex2oat/mpv` 是 **upstream mpv + HarmonyOS 视频输出后端**：新增 `video/out/ohos_common.c`、`video/out/opengl/context_ohos.c`、`video/out/vulkan/context_ohos.c`，README 注明被 HarmonyOS 播放器 **HosPlayer** 使用；
- 它不是一个可直接依赖的 ArkTS/HAR 库：要落地需交叉编译 FFmpeg + mpv 为 `libmpv.so`，再通过 NAPI 封装命令/事件，并用 `XComponent` 的 `OHNativeWindow` 作为 `--wid` 输出目标；
- 收益：格式/字幕/音轨/硬解更全（mkv、ass、多音轨等）；成本：工具链与构建流水线、包体增加、功耗与 HDR 适配、以及与现有 AVPlayer 播放页的引擎抽象；
- 结论（2026-12-14 最终）：播放内核为官方 **UIVideo**（@hw-agconnect/ui-video，AVPlayer 内核 + 完整播控）。mpv 不接（交叉编译成本不抵收益，见 [player-cores.md](../design-history/player-cores.md)）；GSY 已放弃（见 [player-gsy.md](../design-history/player-gsy.md)）；ijkplayer 因包体（59.6MB）与硬解黑帧已移除。

## 9. 播放器按官方示例全量重构（2026-12-12，取代 §7 实现口径）

§7 表格中的手势（单击显隐/双击/长按/竖滑音量亮度）、系统集成（画中画/AVSession/焦点分流/断点续播）、稳定性（setPlaybackStrategy/错误重试）、全屏适配（onVideoSize 回调切方向）已全部被官方示例 AVPlayerArkTSVideo 的实现取代并移除（`PlayerControlAutoHide`、`AvSessionPlayerService` 两文件删除）；最终形态见 [DESIGN.md](../../../DESIGN.md)「播放器按官方示例重构」增补节。§8 mpv 结论不变，但其依据由「对齐官方四篇实践文档」更新为示例工程本身。

