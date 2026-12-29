# 播放器体系审计与重构计划

参考（本地 HarmonyOS 知识库）：

- `bpta-avplayer-basic-control`：AVPlayer 状态机、prepare/play/pause、surfaceId、release
- `ts-basic-components-xcomponent`：XComponent Surface 生命周期
- `bpta-landscape-and-portrait-development`：窗口旋转策略、USER_ROTATION_LANDSCAPE
- `bpta-short-video-base-adaptivevideo`：短视频沉浸与旋转

## 当前结构（2026-12-13，ijkplayer）

| 层 | 文件 | 职责 |
|---|---|---|
| 控制器 | `player/IjkPlayerController.ets` | ijk 多实例状态机、轮询进度、缓冲百分比、音频焦点、错误重试上限 2 次 |
| 渲染组件 | `view/IjkVideo.ets` | XComponent SURFACE（ijkplayer_napi）、自绘常驻播控条、比例表面 |
| 详情内联 | `pages/DetailPage.ets` | 内联 `IjkVideo` + 全屏入口（控制条钮 → player 页，startMs 续播交接） |
| 全屏页 | `pages/PlayerPage.ets` | 沉浸放映、片源比例旋转、退出钮回详情 |

旧 AVPlayer 链路（`AvPlayerController`/`NativeVideo`/`PlayerControlAutoHide`/`AvSessionPlayerService`）已于 2026-12-13 整体删除；对照细节见 [avplayer-checklist.md](../design-history/avplayer-checklist.md)。

## 已确认问题

1. ~~播控底部栏点击无效~~：`HitTestMode.Block` 的全屏容器拦截，已改 `Transparent`，旋转图标/文字独立 `onClick`。
2. ~~旋转按钮无反应~~：底部栏命中问题，不是方向 API；已验证 `USER_ROTATION_LANDSCAPE` 生效。
3. ~~全屏状态栏未隐藏~~：已补沉浸模式与退出恢复。
4. ~~内联视频全屏返回从头播~~：`VideoPlayer.startMs` + `Store.resumeOf` 续播。
5. 换源竞态（2026-12-12 已修）：`@Monitor('src')` 初次触发与 XComponent `onLoad` 双建源会让 UI 与 prepared 的不是同一控制器，现以 `lastSrc` + surface 就绪守卫收敛为单次建源。
6. 前后台：页面 `onPageShow/onPageHide` → `paused` 联动（见长视频文档《前后台感知》），已无 `videoTabPaused` 全局广播。

## 仍需处理（优先级）

1. **AVPlayer 状态机收口**：统一 `idle/initialized/prepared/playing/paused/completed/error/released`，禁止跨状态调用。
2. **首帧与封面**：首帧回调后移除海报；旋转/重绑后不重复闪封面。
3. **错误重试**：网络错误指数退避，`reset()` 后重新 prepare，限制次数。
4. **音频焦点**：确认 `audioInterrupt` 事件在 AVPlayer 上生效；必要时显式申请 AudioFocus。
5. **后台策略**：视频默认暂停；如需音频后台播放，接 AVSession 与后台任务。
6. **内存**：连续滑动 100 条视频后检查 Surface/AVPlayer 实例数；（视频流页签已移除，此项不再适用。）
7. **手势冲突**：单击显隐、双击 seek、横滑进度、长按倍速的命中顺序统一。
8. **播放器重构**：把 `VideoPlayer` 与 `PlayerPage` 的重复逻辑抽成 `PlayerSurface` + `PlayerController`，共用状态机与播控。

## 验收指标

- 旋转 10 次不黑屏、不重建 AVPlayer、进度不丢；
- 后台 30 秒再回前台，暂停/恢复符合预期；
- 错误 URL 3 次重试后进入错误态，可手动重试；
- 连续滑动 100 条视频，AVPlayer 实例数不增长；
- 全屏/内联切换 20 次无首帧丢失。

## 2026-12-12 收口：按官方示例全量重构（取代上文计划）

播放器已完全按官方示例 AVPlayerArkTSVideo 重构（见 CHANGELOG/DESIGN.md 增补），上文「仍需处理」逐项处置：错误重试 → 示例口径只 reset（不做指数退避重建）；音频焦点 → 只注册 audioInterrupt 日志（不做焦点分流）；后台策略 → onPageHide 暂停、回前台经 paused 参数恢复（无 AVSession/后台任务）；手势冲突 → 手势层整体移除（无单击显隐/双击/长按，竖滑音量亮度亦随示例无此实现一并移除）；重构抽取 → NativeVideo + AvPlayerController 已是示例结构（表面按比例尺寸、单进度条直 seek、倍速循环钮）。验收指标中与已删功能相关的条目（200 条滑动内存、错误 3 次重试）不再适用，其余（旋转不黑屏拉伸、全屏/内联切换）真机已验。
