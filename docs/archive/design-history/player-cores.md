# 播放内核调研（历史）

> **收口结论（2026-12-12）：最终采用官方 **UIVideo**（@hw-agconnect/ui-video，AVPlayer 内核，源码模块 `ui_video`）；自研 AVPlayer 层、ijk、mpv、GSY 均不采用。** 本文以下为调研过程记录，其中 `PlayerEngine` 工厂、`IjkEngine`、`@ohos/gsyvideoplayer` 依赖等描述已作废（gsy 依赖曾加入又移除，HAP 一度膨胀到 129MB）。现行实现见 [avplayer-checklist.md](avplayer-checklist.md)。

# 播放器内核与播控 UI：选型与接入记录

## 目标

1. 双内核：**系统 AVPlayer**（硬解、省电、HLS 友好）+ **mpv**（格式最全的软解）；
2. 播控 UI 用成熟实现，不再手写。

## 一、mpv（dex2oat/mpv）

- 仓库：https://github.com/dex2oat/mpv —— mpv 主干的 OpenHarmony 适配分支，README 里写明被 **HosPlayer**（华为应用市场的播放器）使用。
- 形态：**纯源码**，没有预编译 `.so`，也没有现成的 ohpm 包；接入需要
  1. 用 OHOS NDK 交叉编译 mpv 及其依赖（ffmpeg、libass、freetype…）得到 `libmpv.so`；
  2. 写一层 NAPI 桥（`libmpvnative.so`）把 `mpv_create / mpv_command / mpv_set_property / mpv_render_context_*` 暴露给 ArkTS；
  3. 用 XComponent(SURFACE) 把 `OHNativeWindow` 交给 mpv（或走 render API + Texture）。
- 现成参考实现：SweetVideo（流心播放器）的 `libmpvnative`（私有仓库）+ `controller/MpvController.ets`（2695 行）。
  它的 `Index.d.ts` 已经把桥的接口列全了，可直接作为我们 NAPI 桥的蓝本：

  ```
  create(gpuCacheDirectory?) / destroy(handle)
  loadVideo(h, url, startPosition?) / play(id) / pause(id) / seek(h, seconds, exact)
  getCurrentPosition(h) / getDuration(h) / getCacheDuration(h) / setSpeed(h, speed)
  setOsdSurface(surfaceId, w, h) / command(h, args[])
  avPlayerCreate(cb) / avPlayerCommand(id, op, options)   // 它连 AVPlayer 也包进了同一个 .so
  硬件解码模式：0 = gpu-next + OpenGL ES/Vulkan（可后处理），1 = ohcodec zero-copy（性能最优）
  ```

- 许可证：mpv 主干是 **GPLv2+**；闭源分发需要 `--enable-lgpl` 构建 LGPL 版本（会去掉部分功能），这一点在决定打包形态前要先定。

## 二、系统 AVPlayer（官方内核）

- 已经在用：`media/PlayerEngine.ets` 的 `AvPlayerEngine`，本项目站点的 AES-128 HLS 实测可播，硬解省电。
- 是默认内核，也是所有离线/直接播放路径的兜底。

## 三、ijkplayer（已接入的第二内核）

- 包：`@ohos/ijkplayer@2.0.13`（Apache-2.0 封装 + FFmpeg 内核），随 GSYVideoPlayer 一起装进来的，已提升为直接依赖。
- 实现：`media/IjkEngine.ets`（实现 `PlayerEngine`），要点：
  - ijk 按 **XComponent 组件 id** 绑面，且 `setContext()` 传的必须是 XComponent `onLoad` 拿到的原生 context，不是 UIAbility context（踩过：传错会报 `_native_setup is not callable`）；
  - 没有 timeUpdate 回调，用 200ms 定时器读 `getCurrentPosition()` 驱动 `onTime`；
  - 事件（prepared/completion/buffering/error/info/videoSize）都映射到项目的 `PlayerEvents`。
- 工厂与回退：`media/PlayerEngineFactory.ets`
  - `preference()`：读 `AppStorage['playerCore']`，默认 `avplayer`；
  - `create(events, core)`：返回 `AvPlayerEngine` 或 `IjkEngine`；
  - `fallbackOf(core)`：另一条内核；
  - `PlayerPage` 里同内核重试耗尽后 **只切一次** 内核（实测日志：`switch core to avplayer`）。
- 现状：ijk 已能初始化，但这条 HLS 在 ijk 上 `duration=0`（未 prepare 成功），需要补 HLS 相关选项（`protocol_whitelist`、`headers`、AES 密钥的 HTTPS 校验）或换 ijk 构建；AVPlayer 仍是对该流的正确选择。

## 四、播控 UI（成熟组件）

- **GSYVideoPlayer（OpenHarmony TPC）** `@ohos/gsyvideoplayer@1.0.4`（Apache-2.0）：
  播放/暂停、进度拖动、单击显隐、双击、横滑进度、竖滑亮度音量、倍速、画面比例、锁定、全屏、封面与缓冲态，全部现成；
  已装、已建路由 `gsyplayer`、组件能正常渲染（播放键/标题栏可见），但它的内置起播管线（AvPlayerControl / IjkPlayerControl）喂不进本站 HLS —— 详见 `docs/player-gsy.md`。
- 结论：**控件层用 GSY，解码层用我们自己验证过的引擎**，通过 `IVideoPlayer` 适配器拼起来。

## 五、下一步（按顺序）

1. `IjkEngine` 补 HLS 选项，让「兼容模式」真的能播这类流；
2. GSY 控件 + `MrdsAvPlayerAdapter`（vendoring library 源码，换宿主）→ 拿到成熟控件；
3. mpv：交叉编译 `libmpv.so` + 写 `libmpvnative.so`（按上面的 d.ts），再实现 `MpvEngine implements PlayerEngine`；
4. 设置页加「播放内核：自动 / 系统 AVPlayer / ijk / mpv」，并把 `PlayerCore` 枚举扩一位。

## 六、内联 ↔ 全屏交接的实测结论（2026-12-06）

- 交接键改成 **itemId**（PlayerSession + VideoPlayer.sessionKey），日志可确认两个方向都 	ake hit；
- **进全屏（内联 → 全屏）是无缝的**：日志 handoff pos=6221 → take hit，全屏页直接从 6s 续播，不重新 prepare；
- **回程（全屏 → 内联）目前不可靠**：AVPlayer 在 surfaceId 换面后，position() 一度能读到 132s，但界面回调又回到 0–3s。判断是换面导致播放状态/回调错乱，seek 补不回来；
- 决定：PlayerSession.adoptEnabled = false（暂时关闭引擎接管），回程改用**同步断点**：
  PlayerPage.aboutToDisappear 把 playerLastId / playerLastPos 写进 AppStorage（同步，无落盘竞态），
  详情页 inlineStartMs() 优先用它，其次才是持久化的 Store.resumeOf。
  这样回程位置是对的，代价是重新 prepare 一次（约 0.3–0.8s 黑屏）。
- 后续若要做到真正无缝，需要换成「同一页面内把播放器放大成全屏」（单实例 + 布局动画），而不是跨页面换 surface。
