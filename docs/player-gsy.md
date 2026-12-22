# GSY 控件路线（已放弃）

> **状态（2026-12-12）：已放弃并回滚。** `@ohos/gsyvideoplayer` 依赖、连带的 ijkplayer/mp4parser/video-cache 原生库已从 `oh-package.json5` 与 `oh_modules` 移除（未使用依赖曾让 HAP 膨胀至 129MB）；`MrdsAvPlayerAdapter` 未保留。最终选型为官方 UIVideo 组件（`ui_video`），理由见 DESIGN.md「播放器选型说明」与 [avplayer-checklist.md](avplayer-checklist.md)。以下为实验期记录。

# 播放器接入记录：GSYVideoPlayer（OpenHarmony TPC）

## 结论先行

- **控件层已经拿到成熟实现**：`@ohos/gsyvideoplayer@1.0.4`（Android GSYVideoPlayer 的鸿蒙移植，Apache-2.0），
  自带播放/暂停、进度拖动、单击显隐、双击、横滑进度、竖滑亮度音量、倍速、画面比例、锁定、全屏、封面与缓冲态。
- **页面已经接通**：`pages/GsyPlayerPage.ets` + 路由 `gsyplayer`，构建、装机、进页都正常（页面标题探针可见、GSY 播放键可见）。
- **仍卡住的一步**：GSY 内部的两条起播管线（`AvPlayerControl` / `IjkPlayerControl`）都没能把本站这条
  AES-128 HLS 播起来——画面停在封面 + 播放键，点播放键也不推进；hilog 里拿不到 `gsyVideoPlayer:js` 的日志。
  我们自己的 `AvPlayerEngine`（`media/PlayerEngine.ets`）喂同一条流是能播的，所以问题在 GSY 的起播封装，不在流本身。

## 现状（不影响正式使用）

- 详情页「全屏」仍然走 `player`（我们自己的全屏播放页，已验证可播）；
- `gsyplayer` 路由保留，作为 GSY 控件层的试验页；
- `oh-package.json5` 已加入 `@ohos/gsyvideoplayer`（连带 ijkplayer / mp4parser / video-cache），不影响现有构建。

## 下一步（按优先级）

1. **适配器方案（推荐）**：GSY 的控件与内核通过 `IVideoPlayer` 接口解耦
   （`setUp / play / pause / resumePlay / seekTo / getDuration / getCurrentPosition / stop / isPlaying / release`）。
   写一个 `MrdsAvPlayerAdapter implements IVideoPlayer`，内部包我们已经跑通的 `AvPlayerEngine`，
   再把 GSY 的控件层换成「控件 + 适配器」的组合，就能同时拿到成熟控件和可播解码。
   - 注意：`StandardGSYVideoPlayer` 内部会自己 new `AvVideoPlayer` / `IjkVideoPlayer`，
     所以要么改用一个精简版控件（拷 `StandardGSYVideoPlayer` 的 UI 骨架、把播放器宿主换成适配器），
     要么把 HAR 里的 `AvVideoPlayer` 替换成本地实现（HAR 会被 ohpm 覆盖，需把 library 源码 vendoring 进仓库）。
2. **调试 GSY 原生管线**：确认 `media.createAVPlayer()` 是否返回；`AvPlayerControl.createAVPlayer` 是
   async 构造，若 `setUp()` 在 `avPlayer` 就绪前调用，url 会丢——可以在 `setUp` 里加“就绪后再设 url”的重试。
3. **ijk 内核**：`PlayerType.IJK_PLAYER` 需要 `@ohos/ijkplayer` 的 native 库与软解参数，HLS AES-128 需验证。

## 参考

- TPC 源码：https://gitcode.com/CPF-ApplicationTPC/openharmony_tpc_samples/tree/master/GSYVideoPlayer
- ohpm：`@ohos/gsyvideoplayer` 1.0.4（依赖 `@ohos/ijkplayer`、`@ohos/mp4parser`、`@ohos/video-cache`）
- 备选：`ohos_ijkplayer`（SIG，已归档）、`ccplayer`（轻量框架）、`NodeMediaClient-harmony`（商业低延迟直播）
