# 重构设计 02：播放器宿主、窗口所有权与 vendor 治理

> 范围：`pages/PlayerPage.ets`、`ui_video/**`、`ui_base/**` 中播放实际使用的部分，以及 `DetailPage.ets` 进入播放页的参数/续播约定。
> 目标基线：HarmonyOS 7 / API 26.0.0。本文是设计文档，不改动运行代码。
> 关联发现：主报告 R-02～R-04、R-18。

## 1. 当前链路为什么不能靠再打一针补丁维持

当前只有一个 172 行的宿主页，但真正的播放逻辑分散在 2,303 行 vendored 代码里，UI 状态、AVPlayer 状态、窗口系统状态、全局 `AppStorage`/`GlobalContext` 四者相互穿透。

### 1.0 起播入口与 API 26 文档冲突（最高优先级）

`PlayPlayer.ets:64-74` 只把 `XComponent` 的 `onLoad` 接到 `getXComponentSurfaceId()` + `firstPlay(videoList, surfaceID)`；构造参数只传 `id/type/controller`，没有 `libraryname`，`PlayConstants.PLAYER_TYPE` 是字符串 `'surface'`（`ui_video/src/main/ets/common/constants/PlayConstants.ets:30-31`）。用 `devecocli docs read 'harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI_方舟UI框架/ArkTS组件/渲染绘制/XComponent/ts-basic-components-xcomponent'` 查到的 API 参考写明：**`onLoad` 仅当 XComponent 设置了 `libraryname` 时触发；未设置时请使用 `onSurfaceCreated` 等回调**。`onSurfaceCreated(surfaceId)` 才是未设置 `libraryname` 时获取 surfaceId 的正确入口。

按受控源码和 API 26 文档静态判断：`firstPlay` 依赖的 `onLoad` 不会触发，控制器的 `surfaceId/url` 不会下发，播放会停在创建后状态。这与 git 提交说明中的“真机复验竖屏出画”相矛盾，需核对那个真机包是否来自当前 commit/构建配置、并抓取 `onLoad/onSurfaceCreated` 触发日志；在矛盾解除前不得把“真机已通过”当基线。修复至少包括：改用 `onSurfaceCreated(surfaceId)` 创建/绑定播放器；`onSurfaceDestroyed` 标记 surface 失效并暂停/解绑；Surface 重建后重绑同一 session；不要让状态机的唯一入口是 vendor 的旧事件。

### 1.1 窗口所有权冲突（必须先修）

- 应用基线在 `EntryAbility.applyImmersiveLayout`：`setWindowLayoutFullScreen(true)`、透明系统栏、窗口底色 `#0A0A0C`，并通过 `avoidAreaChange` 维护 `topAvoid` 等（`entryability/EntryAbility.ets:99-156`）。这是**全应用窗口策略**。
- 播放器退页时 `PlayerPage.restoreWindowState` 却执行 `setWindowLayoutFullScreen(false)`、显示系统栏、`setPreferredOrientation(PORTRAIT)`（`pages/PlayerPage.ets:78-89`），且调用发生在 `setTimeout(..., 120)`（`PlayerPage.ets:71-75`）。这是**页面级临时样式写入全局状态**：返回详情/首页后，窗口全屏状态被改成非全屏，与 EntryAbility 的基线不再一致；120ms 定时器在快速重入播放器/离开页面时还可能作用到新页面。
- vendored `UIVideo.getWindowSizeChange` 在非横屏时同样调用 `setWindowLayoutFullScreen(false)`、恢复系统栏；退出全屏的控件也各自重复写窗口（`ui_video/src/main/ets/components/UIVideo.ets:102-141, 266-273`、`view/PlayProgress.ets:174-190`、`view/PlayControl.ets:90-106`）。`UIVideo.aboutToDisappear` 又 `setOrientation(AUTO_ROTATION)`（`UIVideo.ets:174-179`）。宿主和组件对同一个 `window.Window` 各写一套“退出恢复”，顺序不确定，和全局沉浸基线冲突。

**正确所有权**：只有宿主里的一个 `WindowModeController` 可以改变 `window` 状态；组件只上报“请求全屏/退出全屏”。进入播放前捕获快照（layoutFullScreen、system bar enable、preferredOrientation、系统栏颜色等），退出时按快照还原到 EntryAbility 基线，不前硬编码 `false/PORTRAIT`。不再用 `setTimeout` 猜测组件异步完成时间。

### 1.2 播放生命周期与资源状态

`VideoController` 同时是 UI 状态对象和 AVPlayer 控制器（`@ObservedV2`，573 行）：

- 构造函数直接 `void createAVPlayer()`（`ui_video/src/main/ets/controller/VideoController.ets:40-52`）；如果组件在 `createAVPlayer()` Promise resolve 前就被销毁，`release()` 看到的 `avPlayer === null` 什么也不做，稍后 resolve 的 AVPlayer 会被绑定监听但无人释放。
- `STATE_CHANGE` 的 `RELEASED` 分支再次调用 `release()`（`VideoController.ets:118-123`），`release()` 没有清空 `avPlayer`、没有 `off(...)` 监听、没有一次性 release 守卫（`VideoController.ets:163-167`），重复释放/迟到回调没有确定语义。
- 只监听 `stateChange/timeUpdate/error`（`VideoController.ets:57-137`）。没有 `audioInterrupt`、没有前后台生命周期处理，也没有等待完成的 `seek` 与错误状态恢复；`playError()` 只弹 Toast（`VideoController.ets:566-572`）。官方 API 26 文档明确要求注册 `audioInterrupt` 并根据焦点变化处理（`arkts-apis-media-avplayer` 的 `on('audioInterrupt')`；音频并发实践指南）。在来电、其他应用抢占音频、锁屏/后台切换时，行为完全依赖系统默认，而不是可验证的产品行为。
- `PLAYING` 分支调用 `setVolume` 后调用 `setBright`（`VideoController.ets:88-93`）。`setBright` 每次播放都调用 `window.setWindowBrightness(bright)`（`VideoController.ets:322-337`），但窗口实例、屏幕宽高是 `UIVideo.aboutToAppear` 里异步调用 `ScreenUtil.setScreenSize()` 才写入 `GlobalContext` 的（`ui_video/src/main/ets/common/util/ScreenUtil.ets:5-18`）。若 setScreenSize 尚未完成或失败，`setBright/watchStatus` 会把 `undefined` 当 `window.Window` 调用；即便成功，1) 也是多个异步初始化的竞态，2) 播放器退出/与其他页面并存时改窗口亮度没有恢复所有者。`ScreenUtil` 还用 `px2fp` 转换窗口宽高（`ScreenUtil.ets:9-10`）——像素到字体 fp 的单位语义不对，手势计算依赖默认字体缩放；应通过 `UIContext.px2vp` 并传入实际窗口对象/区域。

### 1.3 续播模型建立在展示字符串和整数百分比上

`PlayerPage.startTick` 每秒读 `playerModel.totalTime`（展示字符串）并用 `parseTimeMs` 折回毫秒；首次大于 0 后把 `startMs/totalMs` 换成 0–99 的整数百分比调用 `setSeekTime(pct, Click)`（`PlayerPage.ets:107-134`）。组件侧 `initProgress` 也是把 AVPlayer 的毫秒四舍五入到整数秒后 `Math.floor(nowSeconds * 100 / totalSeconds)`（`VideoController.ets:392-398`）。这带来：

- 断点精度被展示层格式限制（总时长秒级截断 + 进度整数百分比）；API 26 的 `avPlayer.currentTime`/`duration` 本身就是毫秒（`arkts-apis-media-avplayer` 文档），没有理由经过格式化字符串往返。
- 每秒 `Store.saveResume` 都 `put + flush`（`PlayerPage.ets:127-133`）。XML 模式下 `flush()` 是落盘操作（官方 preferences 文档：`put` 仅写缓存，`flush` 才异步持久化），1Hz 全量写会带来无意义 I/O，和收藏/历史的并发写相互放大。
- 退出时保存没有“接近结尾/已完成”的判断（`PlayerPage.ets:61-70` 只判断 `>1000`）。`VideoController.COMPLETED` 也不会把完成状态反馈给宿主用于清理续播点。用户看完后退出，下次打开可能从 99% 恢复，而不是重播；这需要在真机上按“看完/快进到结尾/暂停退出/横屏退出/来电中断”验证并固化。
- `setSeekTime` 立即 `seek` 后同步 `play`（`VideoController.ets:281-317`），没有等待 `seekDone`；`initProgress` 在 `duration=0` 时会得到除零（`VideoController.ets:392-398`，`progressVal=NaN`）。这两个是应在单测/真机回归中覆盖的状态机边界。

### 1.4 功能声明与真实组件不一致

- 代码里 `setSpeed` 仅在 `VideoController` 定义（`VideoController.ets:190-207`），全仓 grep 无任何调用；`CommonConstants.SPEED_ARRAY` 没有渲染入口，`PlayProgress`/`PlayControl` 只有播放/暂停、进度条、全屏/退出和“下一个”按钮（`PlayProgress.ets` 全文、`PlayControl.ets:44-113`）。但 README/DESIGN/CHANGELOG 写“内置倍速”，—**倍速能力当前没有 UI 入口，不能算交付**。此外“下一条”只有单条网络视频时永远无效，按钮应隐藏/禁用。
- 组件没有实现错误后自动恢复；`playError()` 只提示。文档宣称“组件自带所有交互”不能替代本应用的错误恢复、音频焦点、生命周期和可达性验收。
- `UIVideo` 的 `@BuilderParam customTopRegion/customBottomRegion` 没有默认初始化（`UIVideo.ets:34-35`），宿主也没有传自定义 builder；当前 `if (this.customTopRegion)` 做了保护但这是 vendor 对调用方未声明的条件契约，升级时易坏。

### 1.5 “唯一补丁”的前提与官方文档不符

最近提交的说明（`746be1f`）把黑屏归因于官方 `vp2px(...) + 'px'` 拼出浮点字符串非法，随后把 `PlayPlayer` 的 XComponent 宽高改成 `playerWidth()/playerHeight()` 返回 vp 数值（`ui_video/src/main/ets/view/PlayPlayer.ets:29-56` 及 `build` 第 75-76 行）。

必须区分**结果**与**归因**：

- 用 `devecocli docs read .../ts-pixel-units` 查到的官方《像素单位》文档，示例本身就写着 `.width(this.getUIContext().vp2px(220) + 'px')`；也就是说“`number + 'px'` 是非法 ArkUI 尺寸”不是文档结论，更不能证明“官方示例错误”。
- 该文档同时说明：直接使用全局 `vp2px/px2vp` 从 API 18 起废弃，推荐通过 `getUIContext()` 的实例方法；未创建 UI 实例或上下文不明确时结果可能不同。`devecocli check arkts` 对 `PlayPlayer.ets:24,59`、`UIVideo.ets:119,120,162,192,211,220,546`、`VideoController.ets:35-36` 报 `vp2px/px2vp deprecated`，另有 `getContext`, `showToast` 等废弃告警。
- 因此在没有 `ui-video.zip` 原始哈希/上游仓库链接/issue 记录、也没有最小复现对比（原表达式 vs `getUIContext` 版本）的情况下，“官方组件在 API 26 有 bug，所以我们必须热补 vendor”是不能审计的结论。尺寸补丁可以保留为**产品级 contain 适配策略**，但应作为独立的自有渲染层改动记录：输入/单位（vp vs px）、可用区域、旋转/分屏/安全区、0 尺寸首帧行为；不要以“修官方 bug”写进事实基线。
- **确定回归：漏掉外层 32vp 留白。** `UIVideo` 外层 Stack 竖屏宽 `calc(100% - 32vp)`、横屏宽 `vp2px(xComponentWidth - 32)+'px'`（`UIVideo.ets:546-548`），旧控制器也把 videoWidth 限制到 `xComponentWidth - 32`（`UIVideo.ets:146-153,224-230`）。补丁的 `playerWidth()`/`playerHeight()` 重新使用完整 `xComponentWidth`/`xComponentHeight`（`PlayPlayer.ets:35-56`），未减 32。例：360×800vp、16:9 源时 `min(360, 800×16/9)=360vp`，而父容器只有 328vp，XComponent 横向溢出被裁切。正数输入下补丁宽高比一致，数学上可称“contain 于全窗口”，但它不是“contain 于可用区”；应使用 `xComponentWidth - 32` 或直接使用官方经 `getVideoSize()` 限幅后的值，并把这一 32vp 约束写入测试。
- 兼容来源注记：`ui_video` 与 `ui_base` 的 `oh-package.json5` 自报 `@hw-agconnect/ui-video`/`ui-base` 1.0.2、author hms、license ISC，两目录有 ISC 风格 LICENSE（版权行仍是带尖括号的模板）；源码确为 AVPlayer 内核（`VideoController.ets:48-52`）。但本地锁仅记 `file:../…`，没有上游 URL/版本指纹/原制品哈希；`ui_base` 的其余组件实际未被播放链路使用（仅 `Logger` 被 import）。因此只能说“本地 vendor 自述”，不能把“官方维护/API 26 认证/逐字节一致”当已验证事实。

## 2. 目标设计

### 2.1 分层

```
PlayerPage (ArkUI 页面)
  ├─ 注入 WindowModeController（应用级单例，唯一写窗口）
  ├─ 渲染 PlayerSurface（只负责 XComponent/surfaceId + 画面布局，不含控制逻辑）
  └─ 渲染 PlayerControls（可选：由需求决定是否保留 vendor 控件）
PlaybackSession（Observed/或带监听器）
  ├─ 拥有 AVPlayer 的唯一生命周期
  ├─ 状态：Idle → Creating → Preparing → Ready → Playing/Paused → Ended/Error → Released
  ├─ 命令：prepare(url, surfaceId)、play、pause、seekTo(ms)、setSpeed、release()
  ├─ 事件：stateChanged、positionChanged(ms)、durationChanged(ms)、buffering、interrupted、error
  └─ 把快照写入 ResumeStore（节流，见 2.3）
```

### 2.2 状态机与生命周期（必须显式解决异步竞态）

```ts
class PlaybackSession {
  private generation = 0;
  private player: media.AVPlayer | null = null;

  async prepare(url: string, surfaceId: string): Promise<void> {
    const gen = ++this.generation;
    const p = await media.createAVPlayer();
    if (gen !== this.generation) { await p.release(); return; } // 取消/重入
    this.player = p;
    // 绑定 stateChange / timeUpdate / durationUpdate / error / audioInterrupt
    // initialized 时设置 surfaceId 并 prepare；释放时先 off 再 release 并置空
  }

  async release(): Promise<void> {
    const p = this.player;
    this.generation++;
    this.player = null;
    if (p !== null) {
      p.off('stateChange'); p.off('timeUpdate'); p.off('durationUpdate'); p.off('error'); p.off('audioInterrupt');
      try { await p.release(); } catch (e) { /* 记录归一化错误 */ }
    }
  }
}
```

- 所有命令在发往 AVPlayer 前检查合法状态（如 seek 只在 prepared/playing/paused/completed，setSpeed 只在允许状态），并 catch `BusinessError` 映射到可展示错误；`error` 事件不得只弹 Toast。
- 注册/反注册必须成对，释放后迟到的事件仅打忽略日志；不在 `RELEASED` 回调里递归 release。
- 明确 `surfaceId` 生命周期：未设置 `libraryname` 时由 `XComponentController.onSurfaceCreated(surfaceId)` 把 surfaceId 给 session（不是 `onLoad`）；`onSurfaceDestroyed` 标记失效，surface 销毁/重建（旋转、全屏、分屏）按状态机重绑 surface，不把 surfaceId 作为静态字符串永久持有；不把“黑屏”作为正常恢复态。
- `audioInterrupt`：按 `InterruptEvent` 处理暂停/恢复提示/停止策略（来电、其他媒体抢占）；`on Background/Foreground`（ArkUI 生命周期或 Ability 生命周期事件）决定暂停/恢复并保留或释放；使用官方 API 26 的 `avPlayer.audioInterruptMode`（默认需求下显式选择）而不是让系统默认漂移。
- 错误恢复策略产品化：`error → 清理/重建一次 → 仍失败展示错误态与重试/浏览器；结束 → Ended，不自动循环除非产品明确。`
- 不把音频焦点/窗口控制器塞进 `ui_video` 控制器；vendor 若保留，只作为可替换视图，不拥有全局单例。

### 2.3 窗口模式：快照 + 请求

```ts
interface WindowBaseline {
  layoutFullScreen: boolean;              // EntryAbility 基线 true
  statusBarColor: string;                 // transparent
  navigationBarColor: string;
  systemBarEnable: string[];
  preferredOrientation: number;
  windowBrightness?: number;
}
class WindowModeController {
  captureBaseline(win: window.Window): WindowBaseline;
  enterImmersiveVideo(win: window.Window): Promise<void>; // 只改必要的隐藏系统栏/方向
  exitVideo(win: window.Window): Promise<void>;           // 回到 baseline，而不是 false/PORTRAIT
  restoreBrightness(win: window.Window): Promise<void>;
}
```

- 进入播放器前捕获 baseline；退出使用 `try/finally` 在同一 UI 执行序列中恢复，避免 `setTimeout(120)`；若页面被系统销毁，在 Ability 生命周期保底恢复。
- 方向策略由 manifest/产品决定：竖屏播放可要求 PORTRAIT；退出全屏时恢复到进入前的期望方向，而不是写死 `AUTO_ROTATION` 或 `PORTRAIT` 二选一。旋转触发窗口尺寸变化只更新布局，不改全屏标志。
- 屏幕亮度归播放器所有时，进入前保存、退出恢复（如产品要求“播放器内调亮度”）；否则不要全局改亮度。手势使用 UIContext 的 vp 尺寸/`onAreaChange` 的窗口区域，不使用被弃用的全局 `px2fp` 与 `getContext(this)`。

### 2.4 断点续播（基于真实毫秒）

```ts
interface ResumePolicy {
  minSaveMs: number;        // 例如 3000
  nearEndMarginMs: number;  // 例如 3000 或 max(5s, 2%)
  autoResume: boolean;      // 进入详情自动播放开关可影响是否自动 seek；手动播放仍可续播
}
```

- 唯一时间源：AVPlayer 的 `currentTime`/`duration` 或 `timeUpdate(time)` 毫秒；用回调缓存最近位置，**不在 UI 线程轮询展示字符串**。
- 保存节流：`timeUpdate` 约每 100ms 一次（依系统），内存缓存即可；只在暂停、seek 完成、退后台、页面 aboutToDisappear 时写持久化；如要定时落盘，≥5s 一次且合并写。
- 恢复：`duration>0` 且 `startMs` 距结尾超过 `nearEndMarginMs` 且未完成 → `seek(startMs, ACCURATE/CLOSEST按产品)`，等待 `seekDone` 后再 `play`；否则从 0 开始/重播。完成后清除该条旧断点或记录“已看完”，不可用 99% 恢复。
- `ResumeStore` 接口与 `LibraryRepository` 更新串行队列共用（见架构文档）；不在 `aboutToDisappear` 同步拼 Store 字符串，不跨页面用 `AppStorage(playerClosed)` 做隐式时序；返回详情页时用 `onShown`/路由回调显式刷新续播条，或订阅该 item 的 resume 变更。

### 2.5 控件能力清单（先决定要做，再谈 vendor）

| 能力 | 当前事实 | 目标建议 |
| --- | --- | --- |
| 播放/暂停 | 有（但初始状态/错误态判断不完全一致） | 由 session 状态驱动按钮，不在控件内手改 `status` |
| 进度拖拽/点击 | 有，`SLIDER_CHANGE` 用整百分比 | 直接用 ms；拖动期间 UI 本地值、结束时 seek；`seekDone` 后同步 |
| 倍速 | 控制器有方法、无 UI 调用 | 要交付则做枚举入口（以 `media.PlaybackSpeed` 合法值为准）并显示当前倍速；不交付就删文档声明 |
| 锁定 | 有 UI 切换，但 `showBar`/可见性逻辑与自动隐藏混在一起 | 锁定只禁手势/隐藏控件，不阻断正常暂停语义；状态单源 |
| 音量/亮度手势 | 依赖全局 Context 注入与异步初始化 | 使用窗口/UIContext 注入；若不保留就删，别让“文案有、实测无” |
| 横屏/全屏/退出 | vendor 与宿主双写窗口 | 统一经 WindowModeController；方向与安全区用真实窗口区域 |
| 音频焦点/后台 | 缺失 | P1 必做；来电/其他媒体/退后台验收 |
| 错误/重试 | 只看 Toast | 状态页 + 有限重试 + 返回/浏览器兜底（按产品决定） |
| 多条视频 | 控制器的 next/previous 由 `ipd` 列表支持，但宿主只传一条 | 详情多段视频是否应为播放列表需产品定案；若只播一段删除 next 按钮 |
| 画中画/播控中心 | 已删 | 当前不作为必须项；若产品恢复需重新按 API 26 设计并列入验收 |

## 3. vendor 治理选项

现状：`ui_video` 1.0.2 + `ui_base` 1.0.2 本地 HAR（本地 `oh-package.json5` license ISC、目录有 LICENSE；没有再分发上游仓库 URL/版本/SHA 的可验证清单；`ui-video.zip` 不在工作区）。代码混有 `@Provider/@Consumer` 共享状态、`GlobalContext`、异步初始化、日志/废弃 API；`devecocli check lint` 对 vendor 报出高频日志与自定义组件告警，`check arkts` 报出多项废弃 API。

### 选项 A（推荐短期）：保留源码但**降级为纯视图适配器**

- 把 `ui_video` 当第三方只读依赖的策略：固定上游来源（URL、tag/commit、zip SHA256、获取日期）、补 `THIRD-PARTY-NOTICES.md`、列清唯一/全部本地 patch（统一 diff 文件），升级流程可重放；
- 宿主不依赖 vendor 的全局面板/手势，如果保留其控件，先修窗口所有权、生命周期、废弃 API；将 `GlobalContext` 改为构造注入；新增自动化/真机回归清单；
- 优点：继续用已有进度/锁定/手势交互；成本中等。风险：仍然拥有 fork 的维护责任。

### 选项 B：自己实现薄 Media Kit 播放层

- 用系统 `AVPlayer + XComponent(SURFACE)` 实现自有 `PlaybackSession` + 简单控制条，不再维护 2,300 行 vendored 组件。
- 适合需求已经收敛为“单视频、播放/暂停、进度、倍速、全屏、断点续播、音频焦点”的当前范围；可直接使用官方文档示例与 API 26 新能力，省去 `GlobalContext` 与未知来源代码。
- 成本：需做一轮真实设备回归（至少 3 种屏幕/比例/竖横屏/后台/中断）。应与选项 A 的性能稳定性数据对比后拍板。

### 无论选哪个：

- 引用官方文档结论时保留原文标题与版本（`devecocli docs read ...` 的 documentId），不要把“官方示例”当免责声明；用真实设备/模拟器验证并记录设备、系统构建号、输入场景、日志（不记录敏感内容标题）。
- `devecocli check arkts` 新增警告不得增长；对 vendor 的现有 warning 建立 ratchet（先统计 baseline，再要求不增，逐步清零 deprecated）。
- 从代码中删掉失效的文档/注释（“组件自带倍速”“交互完整度高于自研”“只按官方公开 API”等与事实不符的宣言，见主报告）。

## 4. 迁移步骤与验收

| 步骤 | 内容 | 验收 |
| --- | --- | --- |
| P0-1 先隔离窗口 | 实现 WindowModeController；删除 PlayerPage 120ms timer 与 `false/PORTRAIT` 硬编码；vendor 退全屏事件改为回调宿主 | 从播放页横屏/竖屏/手势/返回键退出后，首页/详情仍保持应用沉浸基线（状态栏透明、避让高度、方向策略一致）；快速进出 10 次无窗口错乱 |
| P0-2 生命周期 | 引入 PlaybackSession/或先给 VideoController 加 generation、off、release 守卫、catch；补 audioInterrupt/前后台 | 播放中返回/切换/杀掉/来电/被其他 App 抢焦点：无崩溃、无后台声音残留、无重复实例；连续进出 20 次内存不增长（profiler） |
| P0-3 续播 | 改为 ms 数据源、节流落盘、结束重置；状态与按钮由状态机驱动 | 续播点误差在 1s 内（按 seek 精度验收）；看完不 99% 恢复；快速拖动/退后台/退出写入正确 |
| P1-1 功能对账 | 决定倍速/锁定/手势/多条视频交付矩阵；实现或删除 UI/文案 | 文档“功能表”与实际 UI 一一对应；单条视频无 next 按钮 |
| P1-2 尺寸与方向 | 用 UIContext/onAreaChange 替换全局废弃 API；把 contain 作为自有布局规则写清并测试 | 竖/横/无挖孔/挖孔/平板/分屏（声明支持则测）无裁剪拉伸、无 0 尺寸黑屏；日志无非法尺寸 |
| P1-3 vendor 治理 | 建立 provenance/patch/SHA 清单；评估选项 A/B | 可从干净 checkout 重放补丁；新依赖检查通过；无 `ui-video.zip` 也能解释当前文件来源；license/NOTICE 齐全 |
| P2 自动回归 | 可脚本化的真机/模拟器冒烟 + ArkTS 单测（状态机纯逻辑可脱离 AVPlayer mock） | 每次变更自动跑；状态机分支覆盖率/关键路径有报告 |

## 5. 明确不承诺的结论

- 仅凭静态阅读不能断言真机上一定黑屏/一定崩溃；本报告把“窗口基线被页面改写”“异步创建/释放竞态”“错误只 Toast”“无音频焦点处理”等列为代码级事实，具体触发概率与系统 UX 表现必须在 HarmonyOS 7 真机上验证并记录。
- 不把 `devecocli check arkts` 的 warning 等同运行错误；它说明使用的是废弃 API 或异常未显式处理，需排期清理，不是编译失败。
- 不因“大厂曾经有示例”或“本地 vendor 名带官方前缀”就认可其可维护性；当前仓库缺少可独立核验的上游清单，需补齐。
