# HarmonyOS 官方口径审查报告 · MrdsApp（API 26）

> 审查人：harmony-docs（Team task-1）
> 审查对象：`E:\workspace\mrds\MrdsApp`（ArkTS/ArkUI，`targetSdkVersion 26.0.0` / `compatibleSdkVersion 6.1.0(23)`）
> 审查方式：静态读源码 + 官方文档/官方示例逐条对照；**未修改任何 App 源码**，未安装/卸载应用，未做 git commit。
> 只写了本文件：`docs/review/harmony-api.md`

## 0. 证据来源与方法

| 维度 | 说明 |
| --- | --- |
| 本地鸿蒙知识库 | `devecocli docs search <kw>` / `devecocli docs read <docId>`（KB 版本 1.3.9，提示 1.3.10 可升级） |
| 在线官方文档 | 引用文档正文中给出的 `developer.huawei.com/consumer/cn/doc/...` 原始链接 |
| 版本核对 | `devecocli check compat versions` 输出的可用 SDK 清单（含 `HarmonyOS_26.0.0_Release`、`HarmonyOS_6.1.0(23)_Release`） |
| 结论约束 | 每条结论都附「文档 ID 或 URL」；凡文档未明确写的，一律标 `置信度：中/低` 并写明需真机验证 |

**分级定义**

- **P0**：与官方口径直接冲突且导致核心功能 100% 失效 / 行为明显错误，必须先修。
- **P1**：与官方推荐写法不一致，产生可观测的资源泄漏、废弃 API、体验缺陷或文档误导。
- **P2**：口径对齐、健壮性、性能、可维护性建议；不修不影响功能正确性。

**结论摘要**

| 级别 | 数量 |
| --- | --- |
| P0 | 2 |
| P1 | 7 |
| P2 | 8 |

整体判断：`HdsNavigation + HdsNavDestination + routerMap + NavPathStack` 的迁移方向、`AVPlayer` 状态机顺序、`preferences/cacheDir` 目录选型、`metadata ohos.arkui.UIMaterial.state`、`target/compatible` 版本写法均已与官方口径对齐（见 §4「不建议改动」）。**主要缺口集中在两处：HiAppEvent 订阅写法（PB0-1）与音频焦点分支处理（PB0-2），以及一批 API 18 起废弃的接口仍在用（PB1-2）。**

---

## 1. P0

### PB0-1 HiAppEvent 崩溃/卡顿订阅实际永不回调（onTrigger 未配 triggerCondition，也未轮询 holder）

- **文件:行**：`MrdsApp/entry/src/main/ets/entryability/EntryAbility.ets:29-56`（`registerCrashWatcher`），关键在 `:39-50`（`onTrigger`）与 `:52`（`addWatcher` 返回值被丢弃）
- **现状**

```ts
const watcher: hiAppEvent.Watcher = {
  name: 'mrds_crash',
  appEventFilters: [{ domain: hiAppEvent.domain.OS,
    names: [hiAppEvent.event.APP_CRASH, hiAppEvent.event.APP_FREEZE] }],
  onTrigger: (curRow, curSize, holder) => { /* 只 takeNext 一次，写 Diag */ }
};
hiAppEvent.addWatcher(watcher);   // 返回值 AppEventPackageHolder 未接收
```

- **官方要求/示例**：文档 ID `harmonyos-references/harmonyos-references/API参考/系统/调测调优/Performance_Analysis_Kit（性能分析服务）/ArkTS_API/@ohos.hiviewdfx.hiAppEvent_(应用事件打点)/@ohos.hiviewdfx.hiAppEvent_(应用事件打点)`
  - `Watcher.triggerCondition` 字段说明原文：**「订阅回调触发条件，需要与回调函数 `onTrigger` 一同传入才会生效。默认不触发。」**
  - 示例原文分两种用法：
    - 「方法一：设置回调条件 `triggerCondition`，实现 `onTrigger()` 回调。当满足回调条件时，系统将自动触发回调。」
    - 「方法二：**未设置回调条件参数，使用事件订阅返回的 `holder` 对象主动获取**监听的事件。」
  - 同一文档另注：崩溃/冻屏维测日志「典型情况下 30s 内完成，极端情况下 2min 左右完成」，方法二要求「在进程启动后**延时重试**调用 `takeNext()`」。
  - 官方示例中 `onTrigger` 内是 `while ((eventPkg = holder.takeNext()) != null)` 循环取空，而本项目只 `takeNext()` 一次。
- **影响**：`onTrigger` 永不触发 + `holder` 未被轮询 = `Diag` 的「最近崩溃/卡顿」永远为空，`Diag.setCrashNote` 是死代码；同时订阅事件在系统侧无人消费。这是「功能静默失效」而不是「偶发不灵」。
- **建议改法**（择一，推荐 ①）
  1. 补 `triggerCondition: { row: 1, size: 0, timeOut: 1 }`，并把 `onTrigger` 内的 `takeNext()` 改成 `while` 循环直到 `null`。
  2. 保留无 `triggerCondition` 的写法，接收 `addWatcher` 返回值，在 `onCreate` 后延时（如 30s，必要时 120s）轮询 `holder.takeNext()`。
  - 附带：`Watcher.name` 唯一，后续若新增 watcher 不要复用 `mrds_crash`；文档亦明确「不建议在回调函数中执行 `removeWatcher`」。
- **置信度**：高（文档字段说明为明确措辞，无需推测）

---

### PB0-2 音频焦点只做「无脑暂停」：不区分 hintType，被打断后不会恢复，DUCK 场景误暂停

- **文件:行**：`media/PlayerEngine.ets:82-84`（注册回调，丢弃 `InterruptEvent` 参数）、`pages/PlayerPage.ets:170-174`、`view/VideoPlayer.ets:83-87`（两个页面的 `onInterrupt` 都是「在播就 pause」）
- **现状**

```ts
p.on('audioInterrupt', () => { this.events.onInterrupt(); });   // ← 参数被丢掉
// PlayerPage
onInterrupt: () => { if (this.playing && engineRef !== null) { engineRef.pause(); } }
```

- **官方要求/示例**
  - `Interface (AVPlayer)`（docId `harmonyos-references/harmonyos-references/API参考/媒体/Media_Kit（媒体服务）/ArkTS_API/@ohos.multimedia.media_(媒体服务)/Interface_(AVPlayer)/Interface_(AVPlayer)`，`on('audioInterrupt')` 章节）：签名是 **`callback: Callback<audio.InterruptEvent>`**，即回调必带 `eventType / forceType / hintType`。
  - `guides/harmonyos-guides/指南/媒体/Audio_Kit（音频服务）/音频焦点和音频会话管理/音频焦点介绍/音频焦点介绍`：
    - 「必选：读取 `interruptEvent.hintType` 的类型，做出相应的处理」，并给出 `INTERRUPT_HINT_PAUSE / STOP / DUCK` 的 switch 示例。
    - 场景表明确写视频场景：「**视频 `STREAM_USAGE_MOVIE` × 闹铃 `STREAM_USAGE_ALARM`** → 闹铃响起后视频暂停，闹钟结束后视频继续播放。视频应用注册焦点事件监听。接收到 `INTERRUPT_HINT_PAUSE` 时暂停视频，**当闹铃结束后接收到 `INTERRUPT_HINT_RESUME` 事件，重新启动播放**。」
    - `INTERRUPT_HINT_DUCK` 的语义是「降低音量播放，而不停止」。
  - 相关 Code Linter 规则：`@correctness/audio-interrupt-check`（docId `guides/harmonyos-guides/开发工具/DevEco_Studio（Windows_macOS版）/编写与调试应用/代码编辑/代码检查/Code_Linter代码检查规则/正确性规则@correctness/@correctness_audio/interrupt/check/check`）：「建议应用在播放或录制音频的场景中，监听音频焦点中断回调事件，并响应。」
- **影响**
  - 闹铃/来电打断结束 → 收到 `RESUME` 时 `this.playing` 已是 `false`，条件不成立 → **永不自动恢复播放**（官方要求的核心行为缺失）。
  - 导航播报（`INTERRUPT_HINT_DUCK`）→ 视频被**直接暂停**，而官方语义是只降低音量。
- **建议改法**
  1. `PlayerEvents` 增加 `onInterrupt(event: audio.InterruptEvent)`（或拆成 `onInterruptPause / onInterruptResume / onInterruptDuck / onInterruptUnduck`）。
  2. `AvPlayerEngine`：`p.on('audioInterrupt', (e: audio.InterruptEvent) => this.events.onInterrupt(e));`
  3. `PlayerPage`：`PAUSE`/`STOP` → `pause()` 并记录 `pausedByInterrupt = true`；`RESUME` → 仅当 `pausedByInterrupt` 时 `play()`；`DUCK`/`UNDUCK` → `setVolume()`（Duck 至 20%）而不 pause。
  4. 两个播放器（`PlayerPage`、`VideoPlayer`）都要改，逻辑可提到 `PlayerEngine` 层。
- **置信度**：高

---

## 2. P1

### PB1-1 `ImageSource` / `PixelMap` 全程未 `release()`，LRU 淘汰只删 Map 不释放像素内存

- **文件:行**：`service/ImageLoader.ets:130-146`（`decode`：`createImageSource` → `getImageInfo` → `createPixelMap`，全程无 `release`）、`:202-213`（`putMem`：`ImageLoader.mem.delete(old)` 后未 `old.release()`）
- **现状**

```ts
const src: image.ImageSource = image.createImageSource(buffer);
const info: image.ImageInfo = await src.getImageInfo();
const pm: image.PixelMap = await src.createPixelMap(opts);
ImageLoader.putMem(url, pm);      // src 未 release
...
while (lru.length > MAX_MEM) { ImageLoader.mem.delete(lru.shift()); }  // PixelMap 未 release
```

- **官方要求/示例**：文档 ID `harmonyos-references/harmonyos-references/API参考/媒体/Image_Kit（图片处理服务）/ArkTS_API/@ohos.multimedia.image_(图片处理)/Interface_(ImageSource)/Interface_(ImageSource)`
  - 开头原文：「**由于图片占用内存较大，所以当 ImageSource 实例使用完成后，应主动调用 `release` 方法及时释放内存。释放时应确保该实例的所有异步方法均执行完成，且后续不再使用该实例。**」
  - `createPixelMap` 章节注：「**由于 PixelMap 对象使用完成后，应主动调用 `release` 的 release7 章节方法，及时释放内存。**」
  - PixelMap release 章节：<https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/arkts-apis-image-pixelmap.md>
- **影响**：`MAX_MEM = 36` 张图，每张按 `targetWidth` 1080/1440 解码，单张可占数 MB 原生内存；LRU 只丢 Java/ArkTS 侧引用，`PixelMap` 的原生像素缓冲要等 GC 才回收，滚动信息流时内存峰值与 GC 抖动明显，长时会触发系统内存管控退出。
- **建议改法**
  1. `decode()` 中 `createPixelMap` 成功后立即 `src.release()`（或 `src.release().catch(...)`）。
  2. `putMem` 淘汰时：若该 `PixelMap` 仍被某个 `Image` 组件持有，则先移出 LRU 待其 `onComplete`/组件销毁后再 `release`；最简可行版本是「淘汰即 `pm.release()`，并接受极小概率的已显示节点重绘失败」——两者都要在注释里写清取舍。
  3. 页面/Ability 退出时清空 `mem` 并逐个 `release`。
  4. 注意官方同时要求「释放后不再使用该实例」，不要在 `Image` 仍在渲染时 release。
- **置信度**：高（文档为强制措辞「应主动调用」）／改法取舍为工程判断

---

### PB1-2 仍在用 API 18 起已废弃的 `getContext` 与模块级 `promptAction.showToast/showDialog`

- **文件:行**
  - `pages/Index.ets:196`（`getContext(this)`）、`pages/DetailPage.ets:110`、`pages/PlayerPage.ets:97`、`pages/SettingsPage.ets:359`
  - `pages/SettingsPage.ets:32,41,46,49,56,228,258,343,346,350,362,367,375,383,397`（共 15 处 `promptAction.showToast` / `showDialog`）
  - `service/Feedback.ets:17`（`HdsSnackBar` 不可用时的回退分支同样是 `promptAction.showToast`）
- **官方要求/示例**
  - `getContext`（docId `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS_API/UI界面/getContext/getContext`）：标题即 `getContext(deprecated)`，「从 API version 9 开始支持，**从 API version 18 开始废弃**，建议使用 **`getHostContext`** 的 gethostcontext12 章节替代……需先通过 `getUIContext()` 获取 `UIContext` 实例后再调用」（<https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/arkts-apis-uicontext-uicontext.md>）。
  - `@ohos.promptAction`（docId `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS_API/UI界面/@ohos.promptAction_(弹窗)/@ohos.promptAction_(弹窗)`）：`showToast`、`showDialog`、`showActionMenu`、`openCustomDialog`、`closeCustomDialog` 全部标注「**从 API version 18 开始废弃，建议使用 `UIContext` 中的同名方法替代**」；模块说明另写「本模块功能依赖 UI 的执行上下文，**建议使用 UIContext 中的弹窗方法**」（<https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/arkts-apis-uicontext-promptaction.md>）。
- **影响**：target 26 下持续编译告警；跨窗口/多实例（平板分屏、应用内多窗）时模块级 `promptAction` 取上下文不明确，弹窗可能弹到错误窗口或不显示——官方「UI 上下文不明确」章节正是描述这类问题（<https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/arkts-global-interface.md>）。项目 `module.json5` 的 `deviceTypes` 含 `tablet`，该风险真实存在。
- **建议改法**
  1. 统一封装：`Feedback.toast(ctx: UIContext, msg)` 已存在，扩展 `Feedback.dialog/dialogConfirm`，内部一律走 `ctx.getPromptAction().showToast()/showDialog()`；`SettingsPage` 里 15 处调用替换为 `Feedback.*`，删掉 `import { promptAction }`。
  2. `getContext(this) as common.UIAbilityContext` → `this.getUIContext().getHostContext() as common.UIAbilityContext`（`PlayerPage.initWindow`、`DetailPage.openBrowser`、`SettingsPage.checkUpdate`、`Index.ageGate` 的 `terminateSelf` 均是同一改法）。
- **置信度**：高

---

### PB1-3 详情页内联播放器在进入全屏播放器后只 `pause()` 不 `release()` → 双 AVPlayer + 双 Surface 并存

- **文件:行**：`pages/DetailPage.ets:56-64`（`openPlayer()` 置 `inlinePaused = true` 后 `Nav.push('player', …)`）、`:205-212`（`VideoPlayer` 组件）、`view/VideoPlayer.ets:27-31`（`onPausedFlag` 仅 `engine.pause()`）、`:33-35`（只有 `aboutToDisappear` 才 `teardown`）
- **官方要求/示例**：`Interface (AVPlayer)`（同 PB0-2 的 docId）
  - 文档开头：「应用需要控制 AVPlayer 实例数量，**播放结束后应及时调用 `release()` 释放资源**。建议同时持有的 AVPlayer 实例数量不超过合理范围，避免内存消耗过大触发系统保护机制终止应用。」
  - `release()` 章节：「**按需创建并及时释放，避免持有过多 AVPlayer 实例导致内存消耗过大，否则可能导致系统终止应用。**」
  - `guides/…/使用AVPlayer播放视频(ArkTS)/使用AVPlayer播放视频(ArkTS)`（docId `guides/harmonyos-guides/指南/媒体/Media_Kit（媒体服务）/媒体开发指导(ArkTS)/播放/使用AVPlayer播放视频(ArkTS)/使用AVPlayer播放视频(ArkTS)`）：「当播放处于 **prepared / playing / paused / completed** 状态时，播放引擎处于工作状态，这需要占用系统较多的运行内存。**当客户端暂时不使用播放器时，调用 `reset()` 或 `release()` 回收内存资源**。」
- **影响**：`HdsNavigation` 的 `push` 不会销毁下层页面，`DetailPage` 的 `aboutToDisappear` 不触发 → 内联播放器停在 `paused`（仍占解码器与 Surface），同时 `PlayerPage` 新建第二个 `AVPlayer`。两个 Surface 同时存在，在低端机上表现为起播慢、掉帧，极端情况被系统内存管控杀掉。
- **建议改法**：`openPlayer()` 里显式先 `release` 内联引擎再 `Nav.push`（把 `VideoPlayer.teardown()` 提升为对外的 `onFullscreen` 前置动作，或用 `@Prop` 传入 `release` 语义的 `disabled` 标志，由 `VideoPlayer` 内部在 `disabled` 变 true 时 `teardown`)；返回详情页（`onShown`）时按需重建。不要只 `pause`。
- **置信度**：高

---

### PB1-4 首帧状态竞态：`ageAccepted` / `topAvoid` / `bottomAvoid` 都在首帧之后才被写入 → 18+ 遮罩与布局跳动

- **文件:行**
  - `entryability/EntryAbility.ets:22`（`onCreate` 只写 `baseUrl`）、`:58-76`（`Store.init` 为异步且**未 await**；`applyImmersiveLayout` 在 `loadContent` 回调里才执行）、`:95-99`（避让区写入 `AppStorage`）
  - `pages/Index.ets:19-21`（`@StorageProp('ageAccepted')`/`topAvoid`/`bottomAvoid` 默认 `false`/`0`）、`:86`（`padding({ top: this.topVp(), bottom: this.bottomVp() })`）、`:95-97`（`if (!this.ageAccepted) this.ageGate()`）
  - `service/Store.ets:21-56`（`preferences.getPreferences` 之后才 `AppStorage.setOrCreate('ageAccepted', …)`）
- **现官方要求/示例**
  - `guides/harmonyos-guides/开发工具/DevEco_Studio（Windows_macOS版）/编写与调试应用/开发自测试/应用与元服务体检/附录/体检规则/启动加载完成快/启动加载完成快`：冷启动首帧完成时延体检口径为「**≤1100ms**；时间终点：**应用首页铺满全屏并且所有占位符加载完成**；检测启动过程中的广告页面和加载完成页面」。
  - `best-practices/best-practices/应用质量/性能/性能场景优化案例/应用启动与响应优化/应用冷启动时延优化/应用冷启动时延优化`：冷启动 = 「从用户点击桌面图标开始，至应用首页**首帧渲染完成、数据完全展示**」。
  - `guides/harmonyos-guides/指南/应用框架/ArkUI（方舟UI框架）/窗口管理/应用启动页的配置与使用/配置应用启动页/配置应用启动页`：启动页（`startWindowIcon/Background`，或 API 19+ 的增强启动页 `startWindow`）的职责就是覆盖「首帧前的空白/不完整状态」。
- **影响**
  1. 每次冷启动，`Index` 首帧的 `ageAccepted` 都是 `false` → **已同意过 18+ 的用户会看到一次 18+ 遮罩闪现**，随后被 `Store.init` 的异步回调翻掉。
  2. `topAvoid/bottomAvoid` 初值 0，`applyImmersiveLayout` 在 `loadContent` 回调里才跑 → 内容先顶到状态栏，再「跳下来」一次。
  3. `Diag.setColdStart`（`:72-74`）测的是 `onCreate → loadContent 回调`，与官方口径（点击图标 → 首帧铺满）不是同一区间，数值偏小，不能用于对照 1100ms 基线。
- **建议改法**
  1. 把「首帧必需」的极少量状态改成同步可得：`onCreate` 里用 `preferences.getPreferencesSync` + `getSync` 读 `ageAccepted`（只有 1 个 bool，开销可忽略），先写 `AppStorage` 再 `loadContent`。
  2. 或反向处理：`ageAccepted` 用三态（未知/已同意/未同意），未知时**既不给遮罩也不给内容**，用启动页或纯背景色顶住到读取完成，避免「闪一下」。
  3. 避让区：`onCreate` 里同步取一次 `getWindowAvoidArea` 或改成 `expandSafeArea`/`safeAreaPadding` 让系统负责，`applyImmersiveLayout` 里只保留 `avoidAreaChange` 监听做后续更新。
  4. 冷启动埋点改到 `onWindowStageCreate` 的 `windowStage.loadContent` 之后的首帧回调（如 `Index` 的 `aboutToAppear` 或 `onDraw` 首帧），否则不要对外声称是「冷启动耗时」。
- **置信度**：高（时序由代码顺序可直接推出）／具体改法取舍为中

---

### PB1-5 播放页锁定态未拦截系统返回，锁定后一划/一按就退出播放

- **文件:行**：`pages/PlayerPage.ets:553-572`（`locked` 只用来隐藏控制条、显示解锁按钮）、`:455-579`（`HdsNavDestination` 上**没有** `onBackPressed`）、`:589-591 / 780-782`（返回都靠 `Nav.pop()`）
- **官方要求/示例**：`HdsNavDestination`（docId `harmonyos-references/harmonyos-references/API参考/应用框架/UI_Design_Kit（UI设计套件）/ArkTS组件/HdsNavDestination_(导航子页面容器)/HdsNavDestination_(导航子页面容器)`）`onBackPressed` 章节：
  - `onBackPressed(callback: Callback<void, boolean>)`，起始 6.0.0(20)：**「返回值为 `true` 时，表示重写返回键逻辑，返回值为 `false` 时，表示回退到上一个页面。」**
  - 同文档「生命周期」章节即说明目的页应由 `onBackPressed` 接管返回（<https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/ui-design-hdsnavdestination.md>）。
- **影响**：锁定是「防误触」语义，当前实现下系统返回手势/返回键仍会 pop 播放页，锁定形同虚设；且 `aboutToDisappear` 会顺带把方向重置为 `PORTRAIT`（`PlayerPage.ets:89-91`），用户观感是「锁屏后被踢出全屏」。
- **建议改法**

```ts
.onBackPressed((): boolean => {
  if (this.locked) { this.osd = '已锁定，先点右侧解锁'; return true; }  // 拦截
  return false;                                                        // 交给默认返回
})
```

  - 注意文档同章提示「**不推荐同时设置返回键自定义事件与 `onBackPressed` 回调**」——本项目标题栏是 `hideTitleBar(true)` 自绘 `topBar`，没有用 `backIcon.action`，符合这条约束。
- **置信度**：高

---

### PB1-6 `XComponent` 只用了 `onLoad` + `getXComponentSurfaceId`，缺 `onSurfaceCreated/onSurfaceDestroyed`，Surface 重建后无人更新 `surfaceId`

- **文件:行**：`pages/PlayerPage.ets:457-463`、`view/VideoPlayer.ets:138-144`（两处都是 `XComponent({ id, type: SURFACE, controller })` + `.onLoad(() => this.surfaceId = xCtl.getXComponentSurfaceId())`）；`media/PlayerEngine.ets:43-45`（`attach()` 只把 surfaceId 存字段，`load()` 里 `:55` 一次性 `p.surfaceId = this.surfaceId`）
- **官方要求/示例**：`XComponent`（docId `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/渲染绘制/XComponent/XComponent`，<https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/ts-basic-components-xcomponent.md>）
  - `onLoad` 章节注：「**仅当 XComponent 设置了 `libraryname` 参数时，会触发该回调；当未设置 `libraryname` 参数时，请使用 `onSurfaceCreated` 等相关回调。**」本项目 `XComponent` 未设 `libraryname`。
  - `getXComponentSurfaceId` 章节注：「使用自定义组件节点创建 XComponent 组件时，因为 `onLoad` 回调触发时机早于 `onSurfaceCreated`，所以在 `onLoad` 回调中调用 `getXComponentSurfaceId` 获取 surfaceId **会失败**，建议在 `onSurfaceCreated` 回调中获取。」
  - `onDestroy` 章节注：「`onDestroy` 适用于设置 `libraryname` 的场景，回调无参数；**`onSurfaceDestroyed` 适用于未设置 `libraryname` 的场景，回调参数为 surfaceId**。」
  - `AVPlayer.surfaceId` 属性（`Interface (AVPlayer)` docId）：「初始化后可以在 **prepared / playing / paused / completed / stopped** 状态下**重新设置**，重新设置后视频播放将在新的窗口渲染。」
- **影响**：现有代码在真机上能出画面（说明 `onLoad` 实际会触发，或首个 surface 与取到的 id 恰好一致），但**没有 surface 销毁/重建的兜底**：横竖屏切换、进后台再回前台、平板分屏、画中画等场景下 Surface 可能被重建，而 `PlayerPage.setup()`（`:118`）因 `this.engine !== null` 直接 return，`surfaceId` 永远停留在旧值 → 黑屏/花屏且无法自愈。
- **建议改法**

```ts
XComponent({ id: 'player_surface', type: XComponentType.SURFACE, controller: this.xCtl })
  .onSurfaceCreated((id: string) => { this.surfaceId = id; this.setup(); })
  .onSurfaceChanged((id: string, rect: SurfaceRect) => { /* 需要时重设 engine.surfaceId */ })
  .onSurfaceDestroyed(() => { this.engine?.detach(); this.surfaceId = ''; })
```

  - `PlayerEngine` 增加 `detach()`（把 `player.surfaceId` 置空或 `reset()`），`AvPlayerEngine` 在 prepared 之后可用 `p.surfaceId = newId` 热切换（官方允许）。
  - 官方 `onLoad` 在 12+ 仍可用，但不是「未设 `libraryname`」场景的推荐回调；两条路都可，重点是补上销毁/重建分支。
- **置信度**：中（`onLoad` 实际触发行为与文档措辞存在偏差，需真机核对；「缺 surface 重建分支」这一结论与具体回调选择无关，为高）

---

### PB1-7 `docs/distribution.md` 的分发/签名路径与官方模型不符（侧载假定「允许安装未知来源」）

- **文件:行**：`docs/distribution.md:4`（结论段）、`:12-16`（渠道表）、`:20-34`（签名状态与 release 签名）、`:58-80`（安装与升级引导，尤其 `:77`「设置 → 安全 → 更多安全设置 → 允许安装未知来源应用」）
- **现状**：文档给出的主路径是「官网/网盘侧载 HAP + 用户手动允许安装未知来源」，并称「生成 release 签名即可正式分发」，`dist/download.html` 让用户用系统浏览器下载 HAP 直接安装。
- **官方口径**
  - `faq/faq/工具问题/DevEco_Studio/应用调试/如何让HAP能够安装到其他手机上/如何让HAP能够安装到其他手机上`：把 HAP 装到**其他手机**的官方方案只有三条：
    1. 「获取**关联手机**的**手动签名（调试签名）**，并配置」后 `hdc install`（即目标设备必须先注册/关联）；
    2. DevEco Testing 安装；
    3. 「**通过应用市场能力安装：指定设备发布**……将应用发布上传至您的服务器或者第三方云上，团队参与测试的人员可以将应用下载到**授权的设备**上测试」。
  - `faq/faq/工具问题/DevEco_Studio/应用调试/HarmonyOS应用指定设备发布hdc应用安装失败/HarmonyOS应用指定设备发布hdc应用安装失败`：指定设备发布必须「使用发布证书 + 把调试设备 **UDID 注册到 AGC 设备列表** + 申请**指定设备发布的 Profile**」，「检查 Profile 文件中是否存在对应设备的 UDID……查找 `device-ids`」，且「**指定设备发布的包不支持在模拟器安装**」。
  - 签名模型说明：<https://developer.huawei.com/consumer/cn/doc/doccenter-deveco-studio/ide-signing.md>；AGC 指定设备发布：<https://developer.huawei.com/consumer/cn/doc/app/agc-help-internal-test-0000002270709477>
- **影响**：文档会让用户/后续维护者误以为「普通 release HAP 丢到网盘就能装」。实际未带目标设备 UDID 的 Profile 装机必失败（`9568263` / sign info inconsistent 一类错误），§5 里的「允许安装未知来源应用」也不是 HarmonyOS 的既有开关。这会直接导致发布当天用户装不上、投诉集中在下载页。
- **建议改法**
  1. 在 §1/§2 明确「**本项目只能通过 `指定设备发布`（发布证书 + 含 UDID 的 Profile）或调试签名分发**」，把「允许未知来源安装」一段删掉或替换为 AGC 指定设备发布的实际操作步骤（建应用 → 发布证书 → 注册设备 UDID → 申请指定设备发布 Profile → 打包上传自有存储 → 下载页校验 SHA-256）。
  2. 补一条「设备数/Profile 配额的运维成本」说明（每次新增受众设备都要回 AGC 改 Profile 并重签），以及「不支持模拟器」。
  3. 若确认走 AGC 内部测试（邀请测试）通道，把 §8 的 GitHub 直连更新源与「覆盖安装」描述改成与之匹配的现实路径。
- **置信度**：高（两条 FAQ 为明确措辞）

---

## 3. P2

### PB2-1 `HdsTabs.barBackgroundStyle` 缺 `barOverlap(true)` 等前置条件，渐变蒙层不生效

- **文件:行**：`pages/Index.ets:71-78`（`.barHeight(56)` / `.barBackgroundStyle({ maskColor, maskHeight })` / `.scrollable(false)`）
- **官方要求**：`guides/harmonyos-guides/指南/应用框架/UI_Design_Kit（UI设计套件）/底部页签/设置页签栏的模糊样式/设置页签栏的模糊样式` 的「约束条件」三条：① `barPosition` 为 `BarPosition.End`、`vertical` 为 `false`；② **「TabBar 叠加在 TabContent 之上，`barOverlap` 设置为 `true`」**；③ 去掉 TabBar 节点默认 `barBackgroundBlurStyle`（设为 `BlurStyle.NONE`）。`HdsTabs`（docId `harmonyos-references/harmonyos-references/API参考/应用框架/UI_Design_Kit（UI设计套件）/ArkTS组件/HdsTabs_(底部页签)/HdsTabs_(底部页签)`）`barBackgroundStyle` 章节：「设置模糊的颜色和高度」。
- **建议**：补 `.barOverlap(true)`，并按需 `.barBackgroundBlurStyle(BlurStyle.NONE)`；否则 `maskColor/maskHeight` 只表现为普通底色，达不到设计意图。**置信度：高**

### PB2-2 三个 Scroll 页面未 `bindToScrollable`，`style.scrollEffectStyle` 永远不生效

- **文件:行**：`pages/SettingsPage.ets:79-82`（`Scroll`）+ `:304-338`（`titleBar.style.originalStyle/scrollEffectStyle`）；`pages/PrivacyPage.ets:71-74` + `:127-142`；`pages/DetailPage.ets:203` + `:416-431`
- **官方要求**：`HdsNavigation`（docId `harmonyos-references/harmonyos-references/API参考/应用框架/UI_Design_Kit（UI设计套件）/ArkTS组件/HdsNavigation_(导航根视图容器)/HdsNavigation_(导航根视图容器)`）开篇：「6.0.0(20) 及以上版本，**推荐使用 `bindToScrollable`、`bindToNestedScrollable` 属性绑定导航组件和可滚动容器组件后**，再使用导航组件滚动相关的功能，从而获得更优的体验。如滚动生效动态模糊样式，标题栏随内容区滚动动态显隐功能等。」`HdsNavDestination` 同款表述（<https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/ui-design-hdsnavdestination.md>）。
- **影响**：当前 `originalStyle` 与 `scrollEffectStyle` 颜色完全相同（都用 `C.bg`），所以**视觉上无差异**，属「配置了但没生效」的隐性死配置；一旦后续想把滚动后的标题栏换成模糊/半透明，会调不出效果并误判为组件 bug。
- **建议**：给 `Scroll` 配 `Scroller` 并加 `.bindToScrollable([this.scroller])`；或删掉 `scrollEffectStyle` 以免误导。**置信度：高**

### PB2-3 `maxRedirects: 5` 与手写跟随 3xx 循环互相打架；`2300047` 被误判为「连接被重置」

- **文件:行**：`net/HttpClient.ets:173-183`（`maxRedirects: 5`）、`:65-73`（手写跟随 `3xx`）、`:56`（最多 6 跳）、`service/Diag.ets:36-46`（`netFail`：`2300047` 归入 `netBlocked`「连接被重置」）、`:35` 注释「2300999 / 2300060 等 TLS/连接被重置」
- **官方要求**：`@ohos.net.http`（docId `harmonyos-references/harmonyos-references/API参考/系统/网络/Network_Kit（网络服务）/ArkTS_API/@ohos.net.http_(数据请求)/@ohos.net.http_(数据请求)`）
  - `maxRedirects`（API 23+）：「默认值为 30 次……**设置 0 即为关闭重定向**，当服务器的重定向次数超过设置的最大重定向次数时会返回**错误码 2300047**」。
  - 错误码表：`2300028 Operation timeout`；`2300047 **The number of redirections reaches the maximum allowed**`；`2300060 **Invalid SSL peer certificate or SSH remote key**`；`2300999 **Internal error**`。
- **影响**：开启自动重定向后 `responseCode` 基本不会是 3xx，手写那套跟随逻辑只在 `maxRedirects` 用尽时才「被迫」工作，而那时拿到的是异常而非 3xx；`2300047` 被统计进「连接被重置」，诊断数据会长期失真（用户看到的「连接被重置 N 次」可能全是重定向超限）。`2300999 = Internal error` 是通用错误，把所有含 `Internal error` 的失败都当 TLS 重置快速失败（`:95-98`），会把真正可重试的错误也短路掉。
- **建议**：若要自己跟随跳转，设 `maxRedirects: 0`（官方支持关闭）并把手写跟随作为唯一路径；否则删掉手写跟随、依赖 `maxRedirects: 30`。`Diag.netFail` 按官方错误码表重新分类，`2300999` 单独归类为「未知/内部错误」并保留重试。**置信度：高**

### PB2-4 强制 `addressFamily: ONLY_V4`

- **文件:行**：`net/HttpClient.ets:181-182`、`:267`；`service/ImageLoader.ets:164`
- **官方要求**：`AddressFamily`（同 `@ohos.net.http` docId）：`DEFAULT`「系统将自行选择目标域名的 IPv4 或 IPv6 地址」；`ONLY_V4`「**仅解析**目标域名的 IPv4 地址，**忽略 IPv6 地址**」。
- **影响**：把「某些网络下 CloudFront TLS 重置」的经验性规避写成了全局策略：在纯 IPv6 / IPv6-only（部分运营商、部分企业 Wi-Fi）环境下所有请求会直接解析失败，且图片加载同样受影响；也放弃了 IPv6 的握手成功率优势。
- **建议**：默认 `DEFAULT`；把 `ONLY_V4` 降级为「连续 N 次 TLS 重置后对该主机临时切换」的运行时策略（保留注释里的成因），或做成设置项。**置信度：高（语义）／中（是否真的需要回退，需真机网络验证）**

### PB2-5 代理只支持裸 HTTP 代理；未用 API 26 新增的 `usingSocks5Proxy`，也不支持代理认证

- **文件:行**：`net/HttpClient.ets:184-191`、`:269-276`；`service/ImageLoader.ets:166-173`；`pages/SettingsPage.ets:185-230`（只收 host + port）
- **官方要求**：`usingProxy`（同 `@ohos.net.http` docId）：「当 `usingProxy` 为 `HttpProxy` 类型时，使用指定网络代理。**从 API version 22 开始，`HttpProxy` 支持指定 `username` 和 `password` 字段**。**从 API version 26.0.0 开始，当 `usingSocks5Proxy` 被正确配置时，`usingProxy` 项不生效**」；`usingSocks5Proxy`（起始 26.0.0，Stage 模型）。
- **影响**：常见本地代理（Clash 的 7890 是 mixed 端口，SOCKS5 亦在 7891/7890）与需要认证的代理均无法覆盖；代理失败时用户只会看到「直连被重置」。
- **建议**：target 已是 26.0.0，可增加「代理协议」选择（HTTP / SOCKS5），SOCKS5 走 `options.usingSocks5Proxy = { host, port, username?, password? }`；HTTP 代理补 `username/password` 可选字段。**置信度：高**

### PB2-6 播放进度每 10s 一次 `put + flush`；`Diag` 亦是小步高频写

- **文件:行**：`pages/PlayerPage.ets:154-160`（`onTime` 每 10s `Store.saveResume`）、`:213-217`（`persistPosition`）；`service/Store.ets:246-252`（`put` + `flush`）；`service/Diag.ets:88-93, 95-111`
- **官方要求**：`guides/harmonyos-guides/指南/应用框架/ArkData（方舟数据管理）/应用数据持久化/通过用户首选项实现数据持久化_(ArkTS)/通过用户首选项实现数据持久化_(ArkTS)`：「首选项对数据的操作主要发生在内存中，**开发者可以在需要的时候再调用 `flush`** 接口进行数据持久化」；「存储的数据量应该是轻量级的……**数据量较大时，在使用同步接口创建 Preferences 对象和持久化数据时会成为耗时操作，不建议在主线程中使用，否则可能会出现 appfreeze 问题**」。`@ohos.data.preferences`（docId `harmonyos-references/harmonyos-references/API参考/应用框架/ArkData（方舟数据管理）/ArkTS_API/@ohos.data.preferences_(用户首选项)/@ohos.data.preferences_(用户首选项)`）：`MAX_KEY_LENGTH` 1024 字节、`MAX_VALUE_LENGTH` 16MB（容量本身不是问题）。
- **影响**：XML 存储模式下 `flush` 是整文件重写；长视频播放时每 10s 一次磁盘写 + 每 4 跳一次 `Diag.flush`（6 个 `put` + 1 次 `flush`），在低端机上会与解码抢 I/O，也是「后台/前台切换」时的抖动源。
- **建议**：播放进度改为「内存累积 + 关键时机落盘」：暂停/切后台（`onBackground`）/页面销毁/每 60s 一次；`Diag` 改为聚合写（如 30s 或 20 次失败后一次）。**置信度**：中（官方未给硬阈值，属推荐写法对齐）

### PB2-7 全局静态 `Nav.stack` 与官方「`onReady` 取 `ctx.pathStack`」双轨并存

- **文件:行**：`service/Nav.ets:6-28`（`static stack` + `bind/push/pop/size`）、`pages/Index.ets:23-27`（`aboutToAppear` 里 `Nav.bind`）；同时 `pages/DetailPage.ets:435-450` 又用 `onReady(ctx)` 拿参数
- **官方要求**：`HdsNavigation`（docId 同上）「通过 onReady 获取栈」示例明确：「`NavPathStack` 的 navpathstack10 章节**无需声明为状态变量**，也可以实现路由栈操作功能」；`HdsNavDestination` 通过 `onReady` 「能够拿到对应的 `NavPathInfo` 和所属的 `NavPathStack`」。
- **影响**：静态句柄在 `Index` 重建（配置变更、分屏尺寸变化、`@Entry` 重挂载）时会重新 `bind`，旧栈上的页面状态与 `Nav.stack` 可能短暂不一致；深层组件（`PostCard`、`MineTab`）× 多窗口场景下也更易指向错误实例。
- **建议**：保留 `Nav` 作为便捷封装可以（对深层组件确实免 @Provide/@Consume 传递），但把 `bind` 时机改成 `HdsNavigation` 的 `onNavBarStateChange`/首帧后一次性绑定并加空判；或统一改为「页面内 `onReady` 拿 `ctx.pathStack`，需要跨层时再 `@Provide`」。**置信度**：中

### PB2-8 业务层日志用 `console.*` 而非 `hilog`，`devecocli log` 抓不到

- **文件:行**：`service/Diag.ets:31,44,50,56,62,109`、`net/HttpClient.ets:92,142`、`media/PlayerEngine.ets:155`、`service/HttpCache.ets:37,86,103`、`service/ImageLoader.ets:35,105,143,183,270`、`pages/PlayerPage.ets:87,101,113,307,418,427` 等大量 `console.warn/info/error`；对照 `entryability/EntryAbility.ets:20,25,49,63,68,83,92,100,111,117` 已统一用 `hilog`
- **官方口径**：`@kit.PerformanceAnalysisKit` 的 `hilog` 才是面向发布版本的日志能力（域名/标签/级别可过滤、可被 `hdc hilog` 与 `devecocli log --level` 直接消费）；项目自身的 `EntryAbility` 与 `docs/distribution.md:139`（`devecocli check arkts`）/`:141`（`devecocli run` → Smoke）流程也都以 hilog 为准。
- **影响**：`console` 输出在正式包里不可靠（易被裁剪/无级别/无域名），`devecocli log --level E --bundle-name com.mrds.app` 抓不到这些关键失败信息，等于线上问题只能靠用户口述。
- **建议**：统一包一层 `Log.w/i/e(tag, msg)`（内部 `hilog`），把上述 `console.*` 替换；`Diag` 的计数保留在内存，落盘与打点分离。**置信度**：中

---

## 4. 官方示例对照清单

> ✅ = 与官方示例/文档一致；⚠️ = 部分对齐；❌ = 需改（对应上面的 P 编号）

| # | 能力点 | 本项目位置 | 官方示例/文档 | 判定 |
| --- | --- | --- | --- | --- |
| 1 | 路由根容器 | `pages/Index.ets:44` `HdsNavigation(this.pageStack)` | `HdsNavigation_(导航根视图容器)` 示例：`HdsNavigation(this.stack)`，`NavPathStack` 无需状态变量 | ✅ |
| 2 | 目的页注册 | `resources/base/profile/router_map.json:1-51` + `module.json5:14` `"routerMap": "$profile:router_map"` | `HdsNavigation` 示例「通过 onReady 获取栈」末尾给出的 `router_map.json` + `buildFunction` 结构 | ✅ |
| 3 | Builder 签名 | 各页 `export function XxxBuilder(name: string, param: Object)`（如 `DetailPage.ets:580-583`、`PlayerPage.ets:789-792`） | 示例 `export function PageOneBuilder(name: string, param: Object) { PageOne(); }` | ✅ |
| 4 | 取路由参数 | `DetailPage.ets:42-51`（`incoming`）+ `:435-450`（`onReady(ctx.pathInfo.param)`） | 示例在 `onReady` 里 `ctx.pathInfo.param as PageParam` 并 `this.stack = ctx.pathStack` | ⚠️ 双轨（PB2-7），`onReady` 一路完全正确 |
| 5 | 目的页标题栏 | `SettingsPage.ets:304-339`、`DetailPage.ets:395-434`、`PrivacyPage.ets:121-144`、`CategoryPage.ets:31-57`、`ListPage.ets:146-184` | `HdsNavDestination.titleBar({ enableComponentSafeArea, avoidLayoutSafeArea, content{title,menu}, style{originalStyle,scrollEffectStyle} })` + `.titleMode(HdsNavDestinationTitleMode.MINI)` | ✅ 结构与示例一致 |
| 6 | 菜单项文本型图标 | `SettingsPage.ets:310-319` `type: TextStyleMode.NORMAL` | `HdsNavigation` 示例「设置标题栏图标样式」：`{ label: 'CAPSULE', type: TextStyleMode.NORMAL }` | ✅ |
| 7 | 滚动联动模糊 | `SettingsPage/DetailPage/PrivacyPage` 未 `bindToScrollable` | 文档开篇「推荐使用 `bindToScrollable`…再使用滚动相关功能」 | ❌ PB2-2 |
| 8 | 底部页签 | `Index.ets:46-81` `HdsTabs({barPosition, index, controller})` + `HdsTabsController.changeIndex` | `HdsTabs` 文档：`HdsTabsOptions` 继承 `TabsOptions`；`changeIndex` 见示例与 `animationDuration` 章节 | ✅ |
| 9 | 页签背景模糊 | `Index.ets:72-76` 仅 `barBackgroundStyle` | 「设置页签栏的模糊样式」约束②：需 `barOverlap(true)` | ❌ PB2-1 |
| 10 | 沉浸光感应用级开关 | `module.json5:15-20` `{"name":"ohos.arkui.UIMaterial.state","value":"enable"}`；`build-profile.json5:22` `targetSdkVersion '26.0.0'` | `…/沉浸光感开发指导/开启沉浸光感/开启沉浸光感`：metadata 键值原样；且「**开启沉浸光感，要确保 `targetSdkVersion` 不低于 26.0.0**」 | ✅ 版本条件也满足 |
| 11 | AVPlayer 创建→设 url→设 surfaceId→prepare | `PlayerEngine.ets:51-90`（回调先注册，最后 `p.url = url`；`initialized` 里 `surfaceId` + `prepare()`） | `使用AVPlayer播放视频(ArkTS)` 步骤 3→4→5 顺序逐条一致 | ✅ |
| 12 | `surfaceId` 设置时机约束 | `PlayerEngine.ets:54-56` 在 `initialized` 设置 | `Interface (AVPlayer)`：`surfaceId`「仅支持在 **initialized** 状态下初始化」 | ✅ |
| 13 | 缩放模式时机 | `PlayerPage.ets:219-223`（`onPrepared` 里 `applyFit`） | `videoScaleType`「只允许在 **prepared** …」；`基于AVPlayer基础播控实践`：「未设置 XComponent 固定宽高时 `videoScaleType` 才生效」 | ✅（`XComponent` 均为 `100%` 非固定 px） |
| 14 | 缩放枚举语义 | `PlayerEngine.ets:129-140`：2→`SCALED_ASPECT`、1→`FIT_CROP`、0→`FIT`；`PlayerPage.ets:295` 标签「适应/填充裁切/拉伸铺满」 | `Enums`（docId `…/媒体/Media_Kit（媒体服务）/ArkTS_API/@ohos.multimedia.media_(媒体服务)/Enums/Enums`）：`FIT`=拉伸至与窗口等大、`FIT_CROP`=短边填满长边裁剪、`SCALED_ASPECT`=长边填满短边留黑 | ✅ 映射正确 |
| 15 | 倍速 | `PlayerEngine.ets:110-127` `media.PlaybackSpeed.*` | `基于AVPlayer基础播控实践` 倍速章节：`SPEED_FORWARD_0_50/1_00/1_25/1_50/2_00_X` | ✅ |
| 16 | 释放 | `PlayerEngine.ets:142-158` 逐个 `off` 后 `release()` | `Interface (AVPlayer)` `off('stateChange')` 示例 + `release()`「除 released 外均可调用」 | ✅ |
| 17 | 实例数量控制 | 详情页内联播放器仅 `pause()` | 同上：「建议同时持有的实例数量不超过合理范围」；`使用AVPlayer播放视频(ArkTS)`：「暂时不用时 `reset()`/`release()`」 | ❌ PB1-3 |
| 18 | 音频焦点 | `PlayerEngine.ets:82-84` 丢弃 `InterruptEvent` | `音频焦点介绍`：必须读 `hintType`；视频场景表 PAUSE→暂停、RESUME→恢复 | ❌ PB0-2 |
| 19 | XComponent 回调选择 | `PlayerPage.ets:460-463`、`VideoPlayer.ets:141-144` 用 `onLoad` | `XComponent`：未设 `libraryname` 时应用 `onSurfaceCreated`；`onSurfaceDestroyed` 承接销毁 | ❌ PB1-6 |
| 20 | http 条件请求 | `net/HttpClient.ets:121-137`（`If-None-Match` / `If-Modified-Since`，304 复用） | `@ohos.net.http`：`header` 自定义 + `responseCode` 判读；304 属正常响应码 | ✅ |
| 21 | http 重定向 | `HttpClient.ets:180` `maxRedirects: 5` + `:65-73` 手写跟随 | `maxRedirects` 默认 30、`0` 关闭、超限报 `2300047` | ⚠️ 双机制冲突（PB2-3） |
| 22 | http 代理 | `HttpClient.ets:184-191` `usingProxy: HttpProxy` | `usingProxy`：`boolean | HttpProxy`，`HttpProxy` 需 `exclusionList` | ✅ |
| 23 | http 地址族 | `HttpClient.ets:182` `ONLY_V4` | `AddressFamily.ONLY_V4`「仅解析 IPv4，忽略 IPv6」 | ⚠️ 语义正确但全局强制（PB2-4） |
| 24 | 请求对象生命周期 | `HttpClient.ets:192-196` `try/finally { request.destroy() }` | 官方示例：`createHttp()` → `request()` → `destroy()` | ✅ |
| 25 | 首选项实例 | `Store.ets:23-24`、`Diag.ets:21-22` `getPreferences(context, { name })` | `通过用户首选项实现数据持久化 (ArkTS)`：`getPreferences(context, options)` + `getSync/put/flush` | ✅ |
| 26 | 缓存目录选择 | `HttpCache.ets:31` `ctx.cacheDir + '/http'`；`ImageLoader.ets:29` `ctx.cacheDir + '/img'`，且读前 `accessSync` 判定 | `应用沙箱目录`（docId `guides/harmonyos-guides/指南/应用框架/Core_File_Kit（文件基础服务）/应用文件/应用沙箱目录/应用沙箱目录`）：`cache`=「缓存下载的文件或可重新生成的缓存文件……**超过配额或系统空间达到一定条件会自动触发清理**……应用需判断文件是否仍存在」 | ✅ 选型与「先判存在再重下」都正确 |
| 27 | 崩溃/卡顿订阅 | `EntryAbility.ets:31-52` | `hiAppEvent.addWatcher`：`onTrigger` 需 `triggerCondition`，否则须轮询 `holder` | ❌ PB0-1 |
| 28 | 冷启动埋点 | `EntryAbility.ets:72-74`（`onCreate`→`loadContent` 回调） | 官方冷启动口径「点击图标 → 首帧铺满/数据完全展示」，体检基线 ≤1100ms | ❌ PB1-4 |
| 29 | 权限声明 | `module.json5:21-28` 仅 `INTERNET` + `GET_NETWORK_INFO`，均 `system_grant` | 权限最小化；`reason`/`usedScene` 仅 `user_grant` 必需 | ✅ |
| 30 | 启动页 | `module.json5:36-37` `startWindowIcon` + `startWindowBackground` | `配置应用启动页`：简易启动页两字段即模板默认值；增强启动页 `startWindow` 为 API 19+ 可选项 | ✅ |
| 31 | 签名/分发 | `docs/distribution.md:74-80` | `如何让HAP能够安装到其他手机上` / `指定设备发布` FAQ | ❌ PB1-7 |

---

## 5. 不建议改动的部分（避免过度重构）

1. **`HdsNavigation + HdsNavDestination + routerMap` 的结构整体保留**。`pages/Index.ets:44-93`、`router_map.json`、各页 `XxxBuilder`、`.titleMode(HdsNavDestinationTitleMode.MINI)` 的写法与官方示例逐字对齐，且 `main_pages.json` 只留 `pages/Index`（目的页不进 `main_pages`）是正确做法。`docs/hds-navigation-migration.md` 的迁移结论成立，不要回退到 `router`。
2. **`AVPlayer` 状态机顺序不要动**：`register callbacks → p.url = url → on('initialized') 里 surfaceId + prepare() → on('prepared') 里 duration/videoScaleType/play()`。这正对应官方 1→8 步骤；改动顺序是常见事故源。
3. **`release()` 里先 `off(...)` 再 `release()` 的写法保留**（官方 `off('stateChange')` 示例即此）。只需按 PB1-3/PB1-6 补「何时 release」「surface 重建」两件事。
4. **`fitMode ↔ VideoScaleType` 的三档映射与中文标签是对的**（见对照表 #14），不要按直觉改成「适应=FIT」。
5. **`preferencesDir` 存偏好/收藏/进度、`cacheDir` 存页面与图片缓存**的划分符合官方目录语义（对照表 #26）；`HttpCache.read` 的 `accessSync` 存在性判断恰好满足官方「cache 可能被系统清理」的要求，不要为了「离线必命中」改去 `filesDir`。
6. **`metadata: ohos.arkui.UIMaterial.state = enable`** 是 API 26 官方键值，且 `targetSdkVersion: '26.0.0'` 已满足其前置条件，保留。
7. **`targetSdkVersion: '26.0.0'` + `compatibleSdkVersion: '6.1.0(23)'`** 与 `devecocli check compat versions` 给出的版本清单完全对得上（`HarmonyOS_26.0.0_Release`、`HarmonyOS_6.1.0(23)_Release`），不需要改成别的写法。唯一需留意：`maxRedirects` 起始 API 23，正好压在 compatible 下限上，未来若下调 compatible 必须同步处理。
8. **状态栏统一走 `window.setWindowSystemBarProperties`、不引入 `HdsNavigation.systemBarStyle`**：官方明确「**不建议混合使用** `systemBarStyle` 属性和 `window` 设置状态栏样式的相关接口」。当前是单一路径，属于「未违规」，不要为了「更官方」而改成混用。
9. **权限只留 `INTERNET` + `GET_NETWORK_INFO`**：两个都是 `system_grant`，无需 `reason`/`usedScene`，不要因为「看起来不完整」而补上。
10. **`Image` 组件 + 自建 `ImageLoader`** 的架构保留（AES 解密图床是站点特性，`Image`/`ImageSource` 无法直接吃密文）；只需按 PB1-1 补 release。

---

## 6. 附：本次引用的文档 ID 索引

> 用 `devecocli docs read "<ID>"` 可复现全文。

**API 参考**

1. `harmonyos-references/harmonyos-references/API参考/应用框架/UI_Design_Kit（UI设计套件）/ArkTS组件/HdsNavigation_(导航根视图容器)/HdsNavigation_(导航根视图容器)`
2. `harmonyos-references/harmonyos-references/API参考/应用框架/UI_Design_Kit（UI设计套件）/ArkTS组件/HdsNavDestination_(导航子页面容器)/HdsNavDestination_(导航子页面容器)`
3. `harmonyos-references/harmonyos-references/API参考/应用框架/UI_Design_Kit（UI设计套件）/ArkTS组件/HdsTabs_(底部页签)/HdsTabs_(底部页签)`
4. `harmonyos-references/harmonyos-references/API参考/媒体/Media_Kit（媒体服务）/ArkTS_API/@ohos.multimedia.media_(媒体服务)/Interface_(AVPlayer)/Interface_(AVPlayer)`
5. `harmonyos-references/harmonyos-references/API参考/媒体/Media_Kit（媒体服务）/ArkTS_API/@ohos.multimedia.media_(媒体服务)/Enums/Enums`
6. `harmonyos-references/harmonyos-references/API参考/系统/网络/Network_Kit（网络服务）/ArkTS_API/@ohos.net.http_(数据请求)/@ohos.net.http_(数据请求)`
7. `harmonyos-references/harmonyos-references/API参考/应用框架/ArkData（方舟数据管理）/ArkTS_API/@ohos.data.preferences_(用户首选项)/@ohos.data.preferences_(用户首选项)`
8. `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS_API/UI界面/getContext/getContext`
9. `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS_API/UI界面/@ohos.promptAction_(弹窗)/@ohos.promptAction_(弹窗)`
10. `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/渲染绘制/XComponent/XComponent`
11. `harmonyos-references/harmonyos-references/API参考/媒体/Image_Kit（图片处理服务）/ArkTS_API/@ohos.multimedia.image_(图片处理)/Interface_(ImageSource)/Interface_(ImageSource)`
12. `harmonyos-references/harmonyos-references/API参考/系统/调测调优/Performance_Analysis_Kit（性能分析服务）/ArkTS_API/@ohos.hiviewdfx.hiAppEvent_(应用事件打点)/@ohos.hiviewdfx.hiAppEvent_(应用事件打点)`

**开发指南 / 最佳实践**

13. `guides/harmonyos-guides/指南/媒体/Media_Kit（媒体服务）/媒体开发指导(ArkTS)/播放/使用AVPlayer播放视频(ArkTS)/使用AVPlayer播放视频(ArkTS)`
14. `best-practices/best-practices/功能开发/媒体/音频和视频/基于AVPlayer播放视频系列开发实践/基于AVPlayer基础播控实践/基于AVPlayer基础播控实践`
15. `guides/harmonyos-guides/指南/媒体/Audio_Kit（音频服务）/音频焦点和音频会话管理/音频焦点介绍/音频焦点介绍`
16. `guides/harmonyos-guides/指南/应用框架/UI_Design_Kit（UI设计套件）/底部页签/设置页签栏的模糊样式/设置页签栏的模糊样式`
17. `guides/harmonyos-guides/指南/应用框架/ArkUI（方舟UI框架）/UI开发_(ArkTS声明式开发范式)/沉浸光感/沉浸光感开发指导/开启沉浸光感/开启沉浸光感`
18. `guides/harmonyos-guides/指南/应用框架/ArkUI（方舟UI框架）/窗口管理/应用启动页的配置与使用/配置应用启动页/配置应用启动页`
19. `guides/harmonyos-guides/指南/应用框架/Core_File_Kit（文件基础服务）/应用文件/应用沙箱目录/应用沙箱目录`
20. `guides/harmonyos-guides/指南/应用框架/ArkData（方舟数据管理）/应用数据持久化/通过用户首选项实现数据持久化_(ArkTS)/通过用户首选项实现数据持久化_(ArkTS)`
21. `guides/harmonyos-guides/开发工具/DevEco_Studio（Windows_macOS版）/编写与调试应用/开发自测试/应用与元服务体检/附录/体检规则/启动加载完成快/启动加载完成快`
22. `best-practices/best-practices/应用质量/性能/性能场景优化案例/应用启动与响应优化/应用冷启动时延优化/应用冷启动时延优化`

**FAQ（签名与安装）**

23. `faq/faq/工具问题/DevEco_Studio/应用调试/如何让HAP能够安装到其他手机上/如何让HAP能够安装到其他手机上`
24. `faq/faq/工具问题/DevEco_Studio/应用调试/HarmonyOS应用指定设备发布hdc应用安装失败/HarmonyOS应用指定设备发布hdc应用安装失败`

**在线链接（文档正文内给出）**

- HdsNavigation：<https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/ui-design-hdsnavigation.md>
- HdsNavDestination：<https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/ui-design-hdsnavdestination.md>
- AVPlayer：<https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/arkts-apis-media-avplayer.md>
- UIContext / getHostContext：<https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/arkts-apis-uicontext-uicontext.md>
- UIContext.PromptAction：<https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/arkts-apis-uicontext-promptaction.md>
- PixelMap.release：<https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/arkts-apis-image-pixelmap.md>
- XComponent：<https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/ts-basic-components-xcomponent.md>
- 应用沙箱目录：<https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/app-sandbox-directory.md>
- 首选项持久化：<https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/data-persistence-by-preferences.md>
- 沉浸光感开关：<https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/arkts-immersive-light-sense-enable.md>
- UI 上下文不明确：<https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/arkts-global-interface.md>
- 签名（DevEco）：<https://developer.huawei.com/consumer/cn/doc/doccenter-deveco-studio/ide-signing.md>
- AGC 指定设备发布：<https://developer.huawei.com/consumer/cn/doc/app/agc-help-internal-test-0000002270709477>

---

## 7. 建议的落地顺序（供 Lead 排期）

1. **PB0-1**（3 行改动，先让诊断数据真的产生）→ **PB0-2**（播放体验，涉及 2 个页面 + engine 抽象）。
2. **PB1-2**（废弃 API，机械替换，先做可减少后续改动面）→ **PB1-1**（内存）→ **PB1-3**（实例数）→ **PB1-5**（3 行）。
3. **PB1-4**（首帧竞态，需要调整 `EntryAbility` 初始化顺序，建议与 PB1-6 的真机验证一起做）。
4. **PB1-7**（文档重写，可与代码并行）。
5. P2 批量对齐（PB2-1/2/3 属低风险；PB2-4/5/6 需产品决策）。

> 说明：本报告只做官方口径对照，不含性能瓶颈定位与并发正确性审查（那部分在 `docs/review/code-quality.md`）。
